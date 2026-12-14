"""The fast path handles input only. No broker or external STUN server in these tests."""
import importlib.util
import time
import unittest

from installer.union import Presence, decode, encode, valid_inputs
from installer.union_direct import Direct, parse_offer


def pair():
    host, guest = [Presence(bytes(range(32)), seat, "test") for seat in (1, 2)]
    host.target, guest.target = guest.id, host.id
    return Direct(host, None), Direct(guest, None)


class DirectTests(unittest.TestCase):
    def test_input_window_direction_session_and_duplicate(self):
        a, b = pair()
        packet = dict(id="f"*64, first=2, ack=40, keys="7f"*288)
        data = a.packet(packet)
        self.assertLess(len(data), 1200)
        self.assertIsNone(decode(a.rx, data))
        self.assertIsNone(decode(pair()[1].rx, data))
        for bad in (b"", data[:-1], data+b"x", data, data):
            b.accept(bad)
        self.assertEqual(list(b.inbox), [packet])
        for bad in (dict(packet, ack=-1), dict(packet, ack=True), dict(packet, hp=1)):
            self.assertFalse(valid_inputs(bad))
            b.accept(a.packet(bad))
        self.assertEqual(len(b.inbox), 1)

    def test_reply_limit_and_invalid_inputs_do_not_advance_sequence(self):
        from installer.union import RateLimit
        from unittest.mock import patch
        with patch("installer.union.time.monotonic", return_value=5) as clock:
            a, b = pair()
            b.replies = RateLimit(1, 1)
            b.messages = RateLimit(4, 3)
            self.assertIsNone(b.accept(encode(b.rx, {"n": 55, "inputs": {}})))
            self.assertEqual(b.received, 0)
            self.assertTrue(b.accept(a.packet()))
            self.assertIsNone(b.accept(a.packet()))
            ping = a.packet()
            self.assertIsNone(b.accept(ping))
            self.assertEqual(b.received, 2)
            clock.return_value += 1
            self.assertTrue(b.accept(ping))

    def test_recent_sequence_loss_ignores_duplicates_and_corruption(self):
        a, b = pair()
        b.accept(a.packet())
        skipped = a.packet()
        last = a.packet()
        b.accept(last[:-1])
        self.assertEqual(b.stats.loss, 0)
        b.accept(last)
        b.accept(last)
        b.accept(skipped)
        self.assertEqual(b.stats.loss, 33)
        for _ in range(100):
            b.accept(a.packet())
        self.assertEqual(b.stats.loss, 0)

    def test_only_fresh_bidirectional_ack_enables_direct(self):
        a, b = pair()
        response = b.accept(a.packet())
        self.assertFalse(a.ready or b.ready)
        a.accept(response)
        self.assertTrue(a.ready)
        self.assertFalse(b.ready)
        a.ready_until = 0
        a.accept(response)
        self.assertFalse(a.ready)
        late = b.accept(a.packet())
        a.pings[a.sent] = time.monotonic()-1
        a.accept(late)
        self.assertFalse(a.ready)
        b.accept(encode(b.rx, {"n": 100, "trade": {"op": "commit"}}))
        self.assertFalse(b.inbox)

    @unittest.skipUnless(importlib.util.find_spec("aioice"), "optional ICE dependency")
    def test_ice_offer(self):
        row = ["192.168.1.5", 42000, "host", 1234]
        offer = dict(user="abcd", password="a"*22, addresses=[row])
        self.assertEqual(parse_offer(offer)[2][0].port, 42000)
        for bad in [[], [row]*17, [row[:3]], [["example.org", *row[1:]]],
                    [["127.0.0.1", *row[1:]]], [[row[0], 1, *row[2:]]]]:
            self.assertIsNone(parse_offer(dict(offer, addresses=bad)))
