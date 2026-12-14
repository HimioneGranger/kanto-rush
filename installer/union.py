"""Local transport for a single game. Only an explicit invite opens an internet connection."""

from collections import deque
from contextlib import contextmanager, suppress
import hashlib
from importlib import metadata
from itertools import groupby
import json
import os
from pathlib import Path
import re
import secrets
import select
import socket
import ssl
from statistics import median
import sys
import threading
import time

ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
BROKER = "broker.emqx.io"
DIRECTIONS = {"left": (-1, 0), "right": (1, 0), "up": (0, -1), "down": (0, 1)}


# Reliable control events. Party data is only exchanged for accepted battles.
# Preserve the canonical bytes for the trade and battle handshakes.
TRADE_FIELDS = {
    "invite": 0, "accept": 0, "cancel": 0, "offer": None, "confirm": 64,
    "prepare": 128, "ready": 64, "commit": 64, "abort": 64, "saved": 64,
    "challenge": 3, "join": 3, "team": None, "start": 64, "check": 73, "result": 64,
}


def valid_trade(event):
    if not isinstance(event, dict) or event.keys() != {"op", "id", "data"}:
        return False
    op, ident, data = event["op"], event["id"], event["data"]
    if (not isinstance(op, str) or op not in TRADE_FIELDS or not isinstance(data, str)
            or not isinstance(ident, str) or not re.fullmatch("[0-9a-f]{64}", ident)):
        return False
    if op in ("challenge", "join"):
        return bool(re.fullmatch("[01]{3}", data))
    if op == "check" and data[-1:] not in ("0", "1", "2", "3", "4", "5"):
        return False
    if op in ("offer", "team"):
        limit = 12288 if op == "offer" else 20000
        return data.isprintable() and 1 <= len(data.encode()) <= limit
    return len(data) == TRADE_FIELDS[op] and not re.search("[^0-9a-f]", data)


def valid_inputs(packet):
    """A sliding window of at most 48 two-tick input samples, no game state."""
    return (isinstance(packet, dict) and packet.keys() in ({"id", "first", "keys"}, {"id", "first", "keys", "ack"})
            and type(packet.get("ack", 0)) is int and 0 <= packet.get("ack", 0) <= 2**31
            and isinstance(packet["id"], str) and bool(re.fullmatch("[0-9a-f]{64}", packet["id"]))
            and type(packet["first"]) is int and 1 <= packet["first"] <= 2**31
            and isinstance(packet["keys"], str)
            and bool(re.fullmatch("(?:[0-9a-f]{12}){1,48}", packet["keys"])))


def pack_inputs(packet):
    """Encode runs of identical samples only on the internet hop."""
    keys = packet["keys"]
    samples = (keys[i:i+12] for i in range(0, len(keys), 12))
    runs = "".join(f"{len(list(run)):02x}{sample}" for sample, run in groupby(samples))
    return dict(packet, keys=runs)


def unpack_inputs(packet):
    if not isinstance(packet, dict):
        return
    runs = packet.get("keys")
    if not isinstance(runs, str) or not re.fullmatch("(?:[0-9a-f]{14}){1,48}", runs):
        return
    keys = ""
    for i in range(0, len(runs), 14):
        count = int(runs[i:i+2], 16)
        if not count or len(keys) + count * 12 > 48 * 12:
            return
        keys += runs[i+2:i+14] * count
    result = dict(packet, keys=keys)
    if valid_inputs(result):
        return result


def valid_pose(p):
    if not isinstance(p, dict) or p.keys() != {"x", "y", "tx", "ty", "frames", "face", "serial"}:
        return False
    if not isinstance(p["face"], str) or p["face"] not in DIRECTIONS:
        return False
    if any(type(p[k]) is not int for k in p.keys() - {"face"}):
        return False
    if not 1 <= p["serial"] <= 2**31 - 1:
        return False
    if any(not 0 <= p[k] < 25 for k in ("x", "y", "tx", "ty")):
        return False
    delta = p["tx"] - p["x"], p["ty"] - p["y"]
    if p["frames"] == 0:
        return delta == (0, 0)
    return 1 <= p["frames"] <= 64 and delta == DIRECTIONS[p["face"]]


def new_code():
    return "".join(secrets.choice(ALPHABET) for _ in range(12))


def room_key(code):
    if not isinstance(code, str) or not re.fullmatch(f"[{ALPHABET}]{{12}}", code):
        raise ValueError("Invalid invite")
    return hashlib.pbkdf2_hmac("sha256", code.encode(), b"kanto-union-v2", 300000)


def encode(key, message):
    from cryptography.hazmat.primitives.ciphers.aead import AESGCM

    nonce = secrets.token_bytes(12)
    body = json.dumps(message, separators=(",", ":"), ensure_ascii=False).encode()
    return nonce + AESGCM(key).encrypt(nonce, body, None)


def decode(key, payload):
    from cryptography.exceptions import InvalidTag
    from cryptography.hazmat.primitives.ciphers.aead import AESGCM

    if not 28 <= len(payload) <= 32768:
        return None
    try:
        data = json.loads(AESGCM(key).decrypt(payload[:12], payload[12:], None))
    except (InvalidTag, ValueError, RecursionError):
        return None
    return data if isinstance(data, dict) else None


def member(seat, identifier, name, gender):
    # Native Wire.playerId accepts exactly eight hex digits. The invitation
    # protocol keeps the full 128-bit challenge for all remote checks.
    trainer = int(identifier[:4], 16)
    avatar = dict(name=name, trainerId=trainer, gender=gender, version="firered",
                  style=f"g3:{trainer % 8}", gen=3)
    return dict(slot=seat + 9, id=identifier[:8], name=name, online=True, status="idle", avatar=avatar)


class RateLimit:
    """Single-consumer token bucket. Permit bursts after short network stalls."""
    def __init__(self, rate, burst):
        self.rate, self.burst = rate, burst
        self.tokens = burst
        self.last = time.monotonic()

    def allow(self):
        now = time.monotonic()
        self.tokens = min(self.burst, self.tokens + max(0, now - self.last) * self.rate)
        self.last = now
        if self.tokens < 1:
            return False
        self.tokens -= 1
        return True


class RouteStats:
    """Recent authenticated message gaps, including packets discarded as late."""
    def __init__(self):
        self.last = 0
        self.window = deque(maxlen=100)
        self.times = deque(maxlen=5)
        self.rtt = -1
        self.loss = 0

    def observe(self, seq):
        if self.last:
            missing = min(self.window.maxlen, seq - self.last - 1)
            self.window.extend([0] * missing)
        self.last = seq
        self.window.append(1)
        self.loss = round(100 * (1 - sum(self.window) / len(self.window)))

    def sample(self, seconds):
        self.times.append(seconds * 1000)
        self.rtt = round(median(self.times))


class BattleRoute:
    """Agree on a path before admission. Consent lasts for this room only."""
    def __init__(self):
        self.local = self.peer = "checking"
        self.deadline = self.lost_at = None

    @property
    def mode(self):
        if self.local == "yes":
            return "relay" if self.peer == "yes" else "waiting"
        if self.local == "ask":
            return "ask"
        if self.local == self.peer == "direct":
            return "direct"
        return "checking"

    def update(self, now, available, ready):
        if self.local in ("ask", "yes"):
            return
        if self.deadline is None:
            self.deadline = now + 14  # STUN gathering plus ICE checks
        if self.peer in ("ask", "yes") or not available:
            self.local = "ask"
        elif self.mode == "direct":
            # Ignore brief ping gaps. Never transmit backup inputs over
            # MQTT while waiting for direct connectivity to recover.
            if ready:
                self.lost_at = None
            elif self.lost_at is None:
                self.lost_at = now
            elif now - self.lost_at >= 1:
                self.local = "ask"
        elif now >= self.deadline:
            self.local = "ask"
        elif ready:
            self.local = "direct"

    def accept(self):
        if self.local == "ask":
            self.local = "yes"


class RelayPacer:
    """A single outgoing slot for inputs, checks, acks and probes together."""
    def __init__(self):
        self.due = self.earliest = self.regular = 0
        self.urgent = False
        self.recent = deque(maxlen=9)

    def request(self, changed=False):
        self.due = 0
        self.urgent |= changed

    def ready(self, now):
        # Invitations and team handshakes immediately before a fight also
        # consume broker capacity. Bound bursts across that transition.
        if len(self.recent) == self.recent.maxlen and now - self.recent[0] < 1.1:
            return False
        return now >= max(self.due, self.earliest if self.urgent else self.regular)

    def published(self, now, battle):
        self.recent.append(now)
        self.due = now + .5
        self.urgent = False
        if battle:
            # Reuse at most 80 ms of slack for a changed control. Even a
            # continuously moving stick cannot outrun the shared 8 Hz budget.
            self.earliest = max(now - .080, self.earliest) + .125
            self.regular = now + .125
        else:
            self.earliest = self.regular = now


class Presence:
    """Bind one guest to a fresh host challenge before either clerk admits a player."""

    def __init__(self, key, seat, fingerprint, pending=None, *, allow_direct=False):
        self.key, self.seat, self.fingerprint = key, seat, fingerprint
        self.id = secrets.token_hex(16)
        self.room = hashlib.sha256(key).hexdigest()
        self.instance = int(self.room[:7], 16)
        self.pending = pending
        self.peer_pending = None
        self.target = self.me = self.peer = None
        self.pose = self.remote = None
        self.inputs = self.remote_inputs = None
        self.direct = None
        self.allow_direct = allow_direct is True
        self.peer_allows_direct = False
        self.messages = RateLimit(24, 40)
        self.controls = RateLimit(6, 12)
        self.route = BattleRoute()
        self.echo_at = 0
        self.matched = self.left = False
        self.seq = self.received = 0
        self.stats = RouteStats()
        self.next_probe = 0
        self.probes = {}
        self.echo = None
        self.last_seen = time.monotonic()
        self.outbox = deque()
        self.inbox = deque()
        self.sent_event = self.got_event = 0
        self.send_now = False

    @property
    def can_connect_direct(self):
        return self.matched and self.allow_direct and self.peer_allows_direct

    # Only acknowledge new reliable events in order, never a retransmission.
    def queue(self, event):
        if not self.matched or not valid_trade(event) or len(self.outbox) >= 16:
            raise ValueError("Invalid trade event")
        self.sent_event += 1
        self.outbox.append((self.sent_event, event))

    def exchange(self, message):
        ack = message.get("ack")
        if self.outbox and type(ack) is int and ack == self.outbox[0][0]:
            self.outbox.popleft()
            self.send_now = bool(self.outbox)
        n = message.get("event")
        if type(n) is int and n == self.got_event + 1 and valid_trade(message.get("trade")):
            if len(self.inbox) >= 16 or not self.controls.allow():
                raise ValueError("Too many control messages")
            self.inbox.append(message["trade"])
            self.got_event = n
            self.send_now = True

    def join(self, msg):
        profile, avatar = msg["profile"], msg["avatar"]
        if (msg["kind"] != "union" or profile["rulesetId"] != "kanto_presence"
                or profile["fingerprint"] != self.fingerprint or avatar["version"] != "firered"):
            raise ValueError("Unexpected plaza join")
        name = re.sub("[^a-zA-Z0-9 .!?'-]", "", avatar["name"])[:7].strip() or "TRAINER"
        self.me = member(self.seat, self.id, name, avatar["gender"])

    def heartbeat(self, leaving=False):
        self.seq += 1
        data = dict(seat=self.seat, id=self.id, seq=self.seq, fp=self.fingerprint,
                    target=self.target, leaving=leaving, path=self.route.local, p2p=self.allow_direct)
        now = time.monotonic()
        if self.matched and not leaving and now >= self.next_probe:
            self.next_probe = now + 1
            self.probes[self.seq] = now
            if len(self.probes) > 8:
                del self.probes[next(iter(self.probes))]
            data["probe"] = True
        if self.echo is not None:
            data["echo"], self.echo = self.echo, None
            data["echo_wait"] = min(125, round((now - self.echo_at)*1000))
        if self.pending:
            data["pending"] = self.pending
        if self.me and self.pose and not (self.inputs and self.peer):
            data.update(name=self.me["name"], gender=self.me["avatar"]["gender"], pose=self.pose)
        if self.inputs and self.route.mode == "relay" and not leaving:
            data["inputs"] = pack_inputs(self.inputs)
        if self.can_connect_direct and self.direct and self.direct.offer and not leaving and self.route.mode == "checking":
            data["ice"] = self.direct.offer
        data["ack"] = self.got_event
        if self.outbox and not leaving:
            data["event"], data["trade"] = self.outbox[0]
        return encode(self.key, data)

    def receive(self, payload):
        if not self.messages.allow():
            return
        m = decode(self.key, payload)
        other = 3 - self.seat
        if not m or type(m.get("seat")) is not int or m["seat"] != other:
            return
        ident, seq = m.get("id"), m.get("seq")
        if (not isinstance(ident, str) or not re.fullmatch("[0-9a-f]{32}", ident)
                or ident == self.id or (self.target and ident != self.target)
                or type(seq) is not int or not self.received < seq < 2**53):
            return
        # Guests answer a host beacon. The host only accepts replies naming
        # this session, then addresses all further packets to that guest.
        if m.get("target") != self.id:
            if self.seat == 2 and not self.target and m.get("target") is None:
                self.target = ident
            return
        if m.get("fp") != self.fingerprint:
            raise ValueError("Different game fingerprints")
        if "pose" in m:
            pose, name, gender = m["pose"], m.get("name"), m.get("gender")
            if (not valid_pose(pose) or not isinstance(name, str)
                    or not re.fullmatch("[a-zA-Z0-9 .!?'-]{1,7}", name)
                    or type(gender) is not int or gender not in (0, 1)):
                return
            if self.remote and (pose["serial"] < self.remote["serial"]
                                or pose["serial"] == self.remote["serial"] and pose != self.remote):
                return
            peer = member(other, ident, name, gender)
            if self.peer and self.peer != peer:
                return
            self.peer, self.remote = peer, pose
        if not self.matched:
            # Latch the choice on the first addressed authenticated message.
            self.peer_allows_direct = m.get("p2p") is True
            pending = m.get("pending")
            if isinstance(pending, str) and re.fullmatch("[0-9a-f]{64}", pending):
                self.peer_pending = pending
        if m.get("path") in ("checking", "direct", "ask", "yes"):
            self.route.peer = m["path"]
        if self.can_connect_direct and self.direct and not self.direct.remote and "ice" in m:
            from installer.union_direct import parse_offer
            self.direct.remote = parse_offer(m["ice"])
        if self.peer or self.pending or self.peer_pending:
            self.exchange(m)
            inputs = self.route.mode == "relay" and unpack_inputs(m.get("inputs"))
            if inputs:
                self.remote_inputs = inputs
        self.target, self.matched, self.received = ident, True, seq
        self.last_seen = time.monotonic()
        self.stats.observe(seq)
        if type(m.get("echo")) is int:
            then = self.probes.pop(m["echo"], None)
            if then is not None:
                wait = m.get("echo_wait")
                delay = wait / 1000 if type(wait) is int and 0 <= wait <= 125 else 0
                self.stats.sample(max(0, self.last_seen - then - delay))
        if m.get("probe") is True:
            self.echo, self.echo_at, self.send_now = seq, self.last_seen, True
        self.left = m.get("leaving") is True

    def plaza(self):
        members = [self.me] + ([self.peer] if self.peer else [])
        return dict(type="plaza_state", kind="union", instance=self.instance,
                    you=self.me["slot"], cap=40, rev=len(members), members=members)


def send(conn, **msg):
    conn.sendall(json.dumps(msg, ensure_ascii=False).encode() + b"\n")


def relay(conn, state, code, broker, timings):
    import paho.mqtt.client as mqtt

    client = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2)
    ctx = ssl.create_default_context()
    if sys.platform == "darwin" and not ssl.get_default_verify_paths().cafile:
        ctx.load_verify_locations("/etc/ssl/cert.pem")
    client.tls_set_context(ctx)
    topic = f"kanto-rush/union/v8/{state.room}"
    def received(_, __, msg):
        before = state.received
        state.receive(msg.payload)
        if timings is not None and state.received > before:
            timings.setdefault("accepted", {})[state.received] = state.last_seen

    client.on_message = received
    client.connect_timeout = 6
    client.connect(broker, 8883, keepalive=30)
    outgoing = f"{topic}/{state.seat}"
    try:
        status, _ = client.subscribe(f"{topic}/{3-state.seat}")
        if status != mqtt.MQTT_ERR_SUCCESS:
            raise ConnectionError("Subscription failed")
        conn.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        upstream = client.socket()
        upstream.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        conn.settimeout(0.5)
        buf = b""
        revision = delivered = 0
        pacer = RelayPacer()
        announced = admitted = False
        direct = None
        attempted = False
        recovering = False
        last_route = None
        next_report = next_refresh = 0
        while True:
            # Wake for either direction. Never wait on an idle game socket
            # while the broker has inputs ready, or vice versa.
            timeout = .002 if direct and direct.ready and state.inputs else .01
            ready, _, _ = select.select([conn, upstream], [], [], 0 if upstream.pending() else timeout)
            if client.loop(timeout=0) != mqtt.MQTT_ERR_SUCCESS:
                break
            now = time.monotonic()
            if state.left or now - state.last_seen > (10 if state.matched else
                                                     600 if state.seat == 1 else 35):
                send(conn, type="kanto_status", state="left" if state.matched else "expired")
                return
            if not announced and client.is_connected():
                send(conn, type="kanto_status", state="waiting", code=code)
                announced = True
            if state.matched and not admitted:
                recovering = bool(state.pending or state.peer_pending)
            if state.can_connect_direct and not recovering and not attempted and state.route.peer not in ("ask", "yes"):
                attempted = True
                try:
                    import aioice
                    from installer.union_direct import Direct
                    direct = state.direct = Direct(state)
                    direct.start()
                except ImportError:
                    pass
            if state.matched and not recovering:
                state.route.update(now, direct is not None, bool(direct and direct.ready))
                if direct and state.route.local == "ask":
                    direct.closed.set()
                    state.direct = direct = None
            mode = state.route.mode
            fast = mode == "direct"
            if state.matched and not recovering and (mode != last_route or now >= next_report):
                if mode != last_route:
                    pacer.request()
                last_route = mode
                next_report = now + 1
                stats = direct.stats if fast else state.stats
                send(conn, type="kanto_route", mode=mode, direct=fast, rtt=stats.rtt,
                     loss=stats.loss, relayOnly=not state.can_connect_direct)
            if state.matched and not admitted and (recovering or mode in ("direct", "relay")):
                send(conn, type="kanto_status", state="matched", seed=secrets.token_hex(32),
                     pending=state.peer_pending or "")
                admitted = True
                pacer.request()
            if conn in ready:
                data = conn.recv(8192)
                if not data:
                    return
                buf += data
            if len(buf) > 65536:
                raise ValueError("Oversized engine message")
            while b"\n" in buf:
                line, buf = buf.split(b"\n", 1)
                msg = json.loads(line)
                kind = msg["type"]
                if kind == "lobby_hello":
                    send(conn, type="lobby_welcome", session=secrets.token_hex(16),
                         you=dict(id=state.id[:8], name=msg["name"]), heartbeatMs=5000)
                elif kind == "ping":
                    send(conn, type="pong", t=msg.get("t"))
                elif kind == "kanto_relay" and state.matched:
                    if msg.get("accept") is not True:
                        return
                    state.route.accept()
                    pacer.request()
                elif kind == "plaza_join" and admitted:
                    state.join(msg)
                elif kind == "kanto_motion" and state.me:
                    if not valid_pose(msg.get("pose")):
                        raise ValueError("Invalid local step")
                    state.pose = msg["pose"]
                    if timings is not None:
                        timings["send"][state.pose["serial"]] = time.monotonic()
                    pacer.request()
                elif kind == "kanto_inputs" and state.me:
                    packet = msg.get("inputs")
                    if packet is not None and not valid_inputs(packet):
                        raise ValueError("Invalid local battle inputs")
                    previous = state.inputs
                    state.inputs = packet
                    if packet and fast:
                        next_refresh = 0
                    elif mode == "relay":
                        changed = bool(packet and previous and packet["keys"][-12:] != previous["keys"][-12:])
                        pacer.request(changed)
                elif kind == "kanto_trade" and admitted:
                    state.queue(msg.get("trade"))
                    pacer.request()
                elif kind == "plaza_leave":
                    return
            if fast and state.inputs and now >= next_refresh:
                # Even when both simulations hit their lead limit, a lost
                # last window must not deadlock a recovering direct link.
                direct.submit(state.inputs)
                next_refresh = now + .125
            if state.send_now:
                pacer.request()
                state.send_now = False
            while state.inbox:
                send(conn, type="kanto_trade", trade=state.inbox.popleft())
            if announced and (state.seat == 1 or state.target) and pacer.ready(now):
                if client.publish(outgoing, state.heartbeat()).rc != 0:
                    raise ConnectionError("Could not publish presence")
                pacer.published(now, bool(state.inputs and mode == "relay"))
                if timings is not None and state.inputs and mode == "relay":
                    timings.setdefault("battle_sent", []).append((state.seq, now))
            if state.me:
                snapshot = state.plaza()
                if snapshot["rev"] != revision:
                    send(conn, **snapshot)
                    revision = snapshot["rev"]
                if fast and direct.inbox:
                    while direct.inbox:
                        state.remote_inputs = direct.inbox.popleft()
                if state.remote_inputs:
                    send(conn, type="kanto_inputs", inputs=state.remote_inputs)
                    state.remote_inputs = None
                if state.remote and state.remote["serial"] != delivered:
                    send(conn, type="kanto_motion", pose=state.remote)
                    delivered = state.remote["serial"]
                    if timings is not None:
                        timings["draw"].setdefault(state.remote["serial"], time.monotonic())
    finally:
        if state.direct:
            state.direct.closed.set()
        if state.matched and not state.left:
            with suppress(OSError, RuntimeError):
                client.publish(outgoing, state.heartbeat(leaving=True))
        client.disconnect()


def handle(conn, token, broker, timings):
    with conn:
        try:
            # Limit total time as well as bytes. Leave the next lobby hello
            # unread even when it arrives in the same TCP segment.
            deadline = time.monotonic() + 4
            line = bytearray()
            while len(line) < 1024:
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    return
                conn.settimeout(remaining)
                byte = conn.recv(1)
                if not byte:
                    return
                if byte == b"\n":
                    break
                line.extend(byte)
            else:
                return
            request = json.loads(line)
            if request["type"] != "kanto_open" or not secrets.compare_digest(request["token"], token):
                return
            seat = request["seat"]
            if type(seat) is not int or seat not in (1, 2):
                return
            code = new_code() if seat == 1 else request["code"]
            direct = request.get("p2p") is True and os.environ.get("KANTO_UNION_RELAY_ONLY") != "1"
            state = Presence(room_key(code), seat, request["fp"], request.get("pending"),
                             allow_direct=direct)
            relay(conn, state, code, broker, timings)
        except (OSError, ImportError, RuntimeError, KeyError, TypeError, ValueError, RecursionError) as exc:
            error = "version" if str(exc) == "Different game fingerprints" else "failed"
            with suppress(OSError):
                send(conn, type="kanto_status", state=error)


@contextmanager
def private_bridge(broker=BROKER, timings=None):
    """Start only a loopback listener with Play. Keep offline story play available."""
    try:
        # An unsuccessful optional upgrade may leave a stale wheel in .venv.
        requirements = Path(__file__).with_name("online-requirements.txt")
        for line in requirements.read_text(encoding="utf-8").splitlines():
            name, version = line.split("==")
            if metadata.version(name) != version:
                raise ImportError("Rerun Setup for current online dependencies")
        import paho.mqtt.client
        from cryptography.hazmat.primitives.ciphers.aead import AESGCM
        listener = socket.create_server(("127.0.0.1", 0), backlog=4)
        listener.settimeout(.5)
    except (ImportError, OSError):
        yield {}
        return
    token = secrets.token_hex(32)

    slots = threading.BoundedSemaphore(4)
    connections = RateLimit(2, 6)

    def serve(conn):
        try:
            handle(conn, token, broker, timings)
        finally:
            slots.release()

    def listen():
        while True:
            try:
                conn, _ = listener.accept()
            except TimeoutError:
                continue
            except OSError:
                return
            if not connections.allow() or not slots.acquire(blocking=False):
                conn.close()
                continue
            threading.Thread(target=serve, args=(conn,), daemon=True).start()

    with listener:
        threading.Thread(target=listen, daemon=True).start()
        yield dict(KANTO_UNION_ADDR=f"127.0.0.1:{listener.getsockname()[1]}", KANTO_UNION_TOKEN=token)
