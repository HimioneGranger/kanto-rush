"""Optional direct path for battle inputs. Signalling stays in the private room."""
import asyncio
from collections import deque
import hashlib
import hmac
import ipaddress
import re
import threading
import time


def parse_offer(offer):
    """Only accept a bounded set of numeric, unicast UDP candidates."""
    from aioice import Candidate

    if not isinstance(offer, dict):
        return
    for field, minimum in (("user", 4), ("password", 22)):
        value = offer.get(field)
        if not isinstance(value, str) or not re.fullmatch(r"[a-zA-Z0-9+/]{%d,64}" % minimum, value):
            return
    rows = offer.get("addresses")
    if not isinstance(rows, list) or not 1 <= len(rows) <= 16:
        return
    candidates = []
    for row in rows:
        if not isinstance(row, list) or len(row) != 4:
            return
        host, port, kind, priority = row
        if (not isinstance(host, str) or len(host) > 45 or "%" in host
                or type(port) is not int or not 1024 <= port <= 65535
                or type(priority) is not int or not 1 <= priority < 2**31
                or kind not in ("host", "srflx")):
            return
        try:
            ip = ipaddress.ip_address(host)
        except ValueError:
            return
        if (ip.is_multicast or ip.is_unspecified or ip.is_loopback or ip.is_link_local
                or ip.is_reserved or getattr(ip, "ipv4_mapped", None)):
            return
        candidates.append(Candidate(str(len(candidates)+1), 1, "udp", priority,
                                    str(ip), port, kind))
    return offer["user"], offer["password"], candidates


class Direct:
    """ICE runs independently so a blocked STUN request never stalls the room."""
    def __init__(self, state, stun=("stun.l.google.com", 19302)):
        self.stun = stun
        self.controlling = state.seat == 1
        self.offer = self.remote = None
        self.inbox = deque(maxlen=32)
        self.outbox = deque(maxlen=1)
        self.closed = threading.Event()
        self.ready_until = 0
        from installer.union import RateLimit, RouteStats
        self.messages = RateLimit(160, 192)
        self.replies = RateLimit(16, 24)
        self.stats = RouteStats()
        self.received = 0
        self.sent = 0
        self.pings = {}
        self.wake = None

        def key(sender, receiver):
            context = ("battle-udp-v1/" + sender + "/" + receiver).encode()
            return hmac.digest(state.key, context, hashlib.sha256)

        self.tx = key(state.id, state.target)
        self.rx = key(state.target, state.id)

    def start(self):
        threading.Thread(target=asyncio.run, args=(self.run(),), daemon=True).start()

    @property
    def ready(self):
        return time.monotonic() < self.ready_until

    def submit(self, inputs):
        self.outbox.append(inputs)
        if self.wake:
            loop, event = self.wake
            try:
                loop.call_soon_threadsafe(event.set)
            except RuntimeError:
                self.ready_until = 0

    def packet(self, inputs=None, echo=None):
        from installer.union import encode
        self.sent += 1
        msg = {"n": self.sent}
        if echo is not None:
            msg["echo"] = echo
        elif inputs is not None:
            msg["inputs"] = inputs
        else:
            self.pings[self.sent] = time.monotonic()
            if len(self.pings) > 8:
                del self.pings[next(iter(self.pings))]
        return encode(self.tx, msg)

    def accept(self, data):
        from installer.union import decode, valid_inputs
        if len(data) > 1200 or not self.messages.allow():
            return
        msg = decode(self.rx, data)
        if not msg or type(msg.get("n")) is not int or not self.received < msg["n"] < 2**53:
            return
        if msg.keys() not in ({"n"}, {"n", "echo"}, {"n", "inputs"}):
            return
        if "inputs" in msg and not valid_inputs(msg["inputs"]):
            return
        if "echo" in msg and type(msg["echo"]) is not int:
            return
        self.received = msg["n"]
        self.stats.observe(self.received)
        if "inputs" in msg:
            self.inbox.append(msg["inputs"])
        elif "echo" in msg:
            then = self.pings.pop(msg["echo"], None)
            now = time.monotonic()
            if then is not None and now - then < .35:
                self.stats.sample(now - then)
                self.ready_until = now + .4
        elif self.replies.allow():
            return self.packet(echo=self.received)

    async def session(self, ice):
        await ice.gather_candidates()
        addresses = []
        for c in ice.local_candidates:
            row = [c.host, c.port, c.type, c.priority]
            offer = dict(user=ice.local_username, password=ice.local_password, addresses=[row])
            if parse_offer(offer) and row not in addresses:
                addresses.append(row)
        if not addresses:
            return
        self.offer = dict(user=ice.local_username, password=ice.local_password, addresses=addresses[:16])
        while not self.remote:
            await asyncio.sleep(.05)
        ice.remote_username, ice.remote_password, candidates = self.remote
        for candidate in candidates:
            await ice.add_remote_candidate(candidate)
        await ice.add_remote_candidate(None)
        await asyncio.wait_for(ice.connect(), timeout=8)

        async def receive():
            while True:
                response = self.accept(await ice.recv())
                if response:
                    await ice.send(response)

        event = asyncio.Event()
        self.wake = asyncio.get_running_loop(), event
        reader = asyncio.create_task(receive())
        reader.add_done_callback(lambda _: event.set())
        try:
            next_ping = 0
            while not reader.done():
                now = time.monotonic()
                if now >= next_ping:
                    await ice.send(self.packet())
                    next_ping = now + .12
                if self.outbox:
                    await ice.send(self.packet(self.outbox.popleft()))
                try:
                    await asyncio.wait_for(event.wait(), max(.001, next_ping-time.monotonic()))
                except asyncio.TimeoutError:
                    pass
                event.clear()
            await reader
        finally:
            self.wake = None
            reader.cancel()
            await asyncio.gather(reader, return_exceptions=True)

    async def run(self):
        import aioice
        ice = aioice.Connection(ice_controlling=self.controlling, stun_server=self.stun)
        job = asyncio.create_task(self.session(ice))
        try:
            while not self.closed.is_set() and not job.done():
                await asyncio.sleep(.1)
            if job.done():
                await job
        except (ValueError, OSError, ConnectionError, asyncio.TimeoutError):
            pass  # The authenticated room relay remains available.
        finally:
            job.cancel()
            await asyncio.gather(job, return_exceptions=True)
            self.ready_until = 0
            self.offer = None
            await ice.close()
