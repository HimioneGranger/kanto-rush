"""Run an automated Union Room regression or a pair of persistent test trainers."""

import argparse
import os
from concurrent.futures import ThreadPoolExecutor
from contextlib import ExitStack
from pathlib import Path
import secrets
import shutil
from statistics import median
import tempfile

from installer.receipt import COMPONENTS, ENGINE, RECEIPT
from installer.transaction import publish, recover
from installer.union import BROKER, private_bridge
from play import ROOT, locked, love_executable, profile_root, run_love, stage_tree

NAMES = {1: "RIVER", 2: "SKY"}


def install_trainer(stack, source, seat, keep):
    """Keep interactive saves isolated. Refresh only managed game components."""
    if keep:
        folder = source.parent / ("kanto-rush-union-" + NAMES[seat].lower())
        stack.enter_context(locked(folder))
        marker = folder / ".private-test-trainer"
        if not marker.exists():
            if any(p.name != ".kanto-rush.lock" for p in folder.iterdir()):
                raise ValueError(f"Refusing to use an existing profile as a test trainer: {folder}")
            marker.touch()
        recover(folder)
        receipt = folder / RECEIPT
        if receipt.exists() and receipt.read_bytes() == (source / RECEIPT).read_bytes():
            return folder
    stage = Path(stack.enter_context(tempfile.TemporaryDirectory(
        prefix="kanto-rush-union-", dir=source.parent)))
    for part in COMPONENTS:
        stage_tree(source / part, stage / part)
    if not keep:
        return stage
    shutil.copyfile(source / RECEIPT, stage / RECEIPT)
    publish(stage, folder)
    return folder


def run_seat(seat, broker, folder, executable, output, interactive, exchange, single, phase):
    timings = None if interactive else {"send": {}, "draw": {}}
    with private_bridge(broker, timings) as env:
        if not env:
            raise RuntimeError("Run Setup online to install Union Room dependencies")
        # Background mode places the macOS window offscreen and mutes audio.
        if os.environ.get("KANTO_UNION_RELAY_ONLY") == "1":
            env["KANTO_UNION_RELAY_ONLY"] = "1"
        if not interactive:
            env["POKEPORT_BACKGROUND"] = "1"
        run_love(executable, folder / ENGINE, folder.name, "story",
                 timeout=None if interactive else 160,
                 POKEPORT_DRIVER_PACED="1", KANTO_SEAT=str(seat),
                 KANTO_TRADE_PHASE=phase, KANTO_TEST_EXCHANGE=str(exchange), KANTO_SINGLE="1" if single else "0",
                 POKEPORT_DRIVER=str(ROOT / "tests/union_room.lua"), **env)
    if phase == "reload" and not (folder / "trade-verified").is_file():
        raise RuntimeError("No cold Continue verification")
    if phase == "decline" and not (exchange / f"{NAMES[seat]}.declined").is_file():
        raise RuntimeError("Missing relay refusal check")
    if interactive or phase != "trade":
        return
    if seat == 1:
        shutil.copyfile(folder / "trade.png", output / "trade.png")
        if (folder / "relay.png").exists():
            shutil.copyfile(folder / "relay.png", output / "relay.png")
    if seat == 2:
        for filename in ("desk.png", "entry.png", "privacy.png"):
            shutil.copyfile(folder / filename, output / filename)
    rules = "rules.png" if seat == 1 else "request.png"
    shutil.copyfile(folder / rules, output / rules)
    shutil.copyfile(folder / "kit.png", output / f"{NAMES[seat]}-kit.png")
    shutil.copyfile(folder / "battle.png", output / f"{NAMES[seat]}-battle.png")
    shutil.copyfile(folder / "plaza.png", output / f"{NAMES[seat]}.png")
    shutil.copyfile(folder / "motion.log", output / f"{NAMES[seat]}.log")
    return timings


def check_views(output, timings):
    """Compare the destination and facing in each native avatar with its sender.

    A newer snapshot may replace one that arrived in the same frame. Compare
    every displayed update and require convergence on the last one.
    """
    logs = {}
    for name in NAMES.values():
        events = {"send": {}, "draw": {}}
        for line in (output / f"{name}.log").read_text().splitlines():
            kind, serial, _, x, y, face = line.split()
            events[kind][int(serial)] = (x, y, face)
        logs[name] = events
    for seat, sender in NAMES.items():
        viewer = NAMES[3-seat]
        transmissions = timings[seat].get("battle_sent", [])
        if transmissions:
            accepted = timings[3-seat].get("accepted", {})
            transit = sorted((accepted[n]-at)*1000 for n, at in transmissions if n in accepted)
            if not transit:
                raise ValueError("No relay battle messages received")
            print(f"{viewer} received {len(transit)}/{len(transmissions)} {sender} relay battle "
                  f"messages, median {median(transit):.0f} ms, p95 {transit[int(.95*len(transit))]:.0f} ms")
        sent, drawn = logs[sender]["send"], logs[viewer]["draw"]
        if not drawn or not sent or max(drawn) != max(sent):
            raise ValueError(f"{viewer} missed {sender}'s final position")
        if any(sent.get(n) != dest for n, dest in drawn.items()):
            raise ValueError(f"{viewer} displayed an incorrect position or direction")
        # Both bridges run on this computer. Never compare clocks across hosts.
        delays = [timings[3-seat]["draw"][n] - timings[seat]["send"][n] for n in drawn if n > 1]
        print(f"{viewer} matched {len(drawn)}/{len(sent)} {sender} updates, "
              f"median bridge transit {median(delays)*1000:.0f} ms")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    single = parser.add_mutually_exclusive_group()
    single.add_argument("--guest", action="store_true", help="Start at the desk and enter an invite manually")
    single.add_argument("--host", action="store_true", help="Host as RIVER in a separate persistent profile")
    parser.add_argument("--broker", default=BROKER, help="TLS MQTT host on port 8883")
    parser.add_argument("--relay-only", action="store_true", help="Skip direct address exchange and ICE")
    parser.add_argument("--jitter", action="store_true", help="Inject late and skipped battle packets in the automatic test")
    parser.add_argument("--interactive", action="store_true", help="Walk freely after entering the plaza")
    single.add_argument("--interrupt", action="store_true", help="Drop the commit, reconnect and recover")
    single.add_argument("--drop-direct", action="store_true", help="Drop the direct route in the first countdown and opt in to relay")
    single.add_argument("--decline", action="store_true", help="One trainer accepts relay and the other cancels at the desk")
    single.add_argument("--abort", action="store_true", help="Disconnect before the host swaps, then recover")
    args = parser.parse_args()
    if args.drop_direct and (args.interactive or args.relay_only or os.environ.get("KANTO_UNION_RELAY_ONLY") == "1"):
        parser.error("--drop-direct needs automated direct play")
    if args.decline and (args.interactive or args.jitter):
        parser.error("--decline requires the automated desk test")
    if args.relay_only:
        os.environ["KANTO_UNION_RELAY_ONLY"]="1"
    if args.jitter and (args.interactive or args.interrupt or args.abort or args.host or args.guest):
        parser.error("--jitter requires the automatic two-game test")
    if args.interactive and (args.interrupt or args.abort):
        parser.error("The recovery check drives both games automatically")
    seats = [1] if args.host else [2] if args.guest else list(NAMES)
    interactive = args.interactive or args.host or args.guest
    executable = love_executable()
    source = profile_root() / "kanto-rush-dev"
    if not (source / RECEIPT).is_file():
        parser.error("Run Setup with --identity kanto-rush-dev first")
    output = ROOT / "build/union-room" / secrets.token_hex(6)
    output.mkdir(parents=True, exist_ok=True)
    phases = ["trade", "reload"]
    if interactive:
        phases = ["play"]
    elif args.decline:
        phases = ["decline"]
    elif args.interrupt or args.abort:
        phases = ["abort" if args.abort else "interrupt", "recover", "reload"]
    with ExitStack() as stack:
        exchange = Path(stack.enter_context(tempfile.TemporaryDirectory()))
        if args.jitter:
            (exchange / "jitter").touch()
        if args.drop_direct:
            from unittest.mock import patch
            from installer.union_direct import Direct
            (exchange / "drop-direct").touch()
            submit = Direct.submit

            def drop(path, inputs):
                if path.controlling and inputs["first"] > 15:
                    path.closed.set()
                else:
                    submit(path, inputs)

            stack.enter_context(patch.object(Direct, "submit", drop))
        installs = {}
        with locked(source):
            for seat in seats:
                installs[seat] = install_trainer(stack, source, seat, interactive)
        with ThreadPoolExecutor(len(seats)) as pool:
            for phase in phases:
                if phase == "abort":
                    (exchange / "abort").touch()
                (exchange / "invite").unlink(missing_ok=True)
                runs = [pool.submit(run_seat, seat, args.broker, folder, executable, output,
                                    interactive, exchange, len(seats) == 1, phase)
                        for seat, folder in installs.items()]
                timings = {seat: run.result() for seat, run in zip(seats, runs)}
                if not interactive and phase == "trade":
                    check_views(output, timings)
    if not interactive:
        print("PASS Union Room", phases, output)


if __name__ == "__main__":
    main()
