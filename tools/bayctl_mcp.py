#!/usr/bin/env python3
"""bayctl as an MCP server: the rack's boards as an AI agent's tools, on stdin/stdout.

    python tools/bayctl.py mcp [--lab config/lab.yaml]

For Claude Code, in a local .mcp.json at the repository's root:

    {"mcpServers": {"bayctl": {"command": "python3", "args": ["tools/bayctl.py", "mcp"]}}}

What an agent can do:
  * look: the rack's boards, a bay's status and access, the power hub, a bay's camera, a board's
    console, the targets boards.yaml gives for a board's USB ID, the Zephyr boards west knows;
  * act on one board at a time, once this host holds its lease (the `lease` tool): power, reset,
    boot, prepare (USB/IP: Linux), send to its console, its board target, name and icon, the DATA
    ×4's pin labels and matrix, a capture that resets a board;
  * nothing admin: no firmware update, access rule, kick, row or hub control.  The server drops
    BAYCTL_KEY from its environment, so it cannot sign a request either.

find_zephyr_boards runs `west boards`: BAYCTL_ZEPHYR names the west workspace (default: the one
ZEPHYR_BASE is in, else the current directory), BAYCTL_WEST the west to run (default: west on the
PATH, else `python -m west`).

The protocol is JSON-RPC 2.0, one message a line, done here with the standard library alone.
"""

from __future__ import annotations

import base64
import io
import json
import os
import re
import select
import shlex
import shutil
import socket
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
from argparse import Namespace
from dataclasses import dataclass, field
from pathlib import Path
from typing import Callable

import bayctl
from bayctl import Bay, BayError

PROTOCOLS = ("2024-11-05", "2025-03-26", "2025-06-18")      # the last: what a newer client is offered
SERVER = {"name": "bayctl", "version": "1.0"}
MAX_TEXT = 60_000           # characters of console output, or of a decoded row, returned at most
IMAGE_EDGE = 1568           # a snapshot's longer side at most (scaled down when Pillow is there)
ENTER = {"crlf": b"\r\n", "cr": b"\r", "lf": b"\n", "none": b""}

INSTRUCTIONS = """\
The rack's bays are named by position: A1 is a bay holding one board, B3.2 is port 2 of a bay with a \
DATA ×4 board (B3.1 to B3.4).  Take a board's lease (lease) before acting on it: power, reset, boot, \
prepare, console with send or reset, set_board, and wire when it moves pins; release it when done.  To \
declare a board: suggest_targets, then set_board (find_zephyr_boards when boards.yaml does not know it).  \
No admin tool: firmware updates, access rules, kicks, rows and the hub's controls stay with bayctl's CLI."""


# ------------------------------------------------------------------------- tools

@dataclass
class Tool:
    name: str
    description: str
    schema: dict
    run: Callable[["Rack", dict], object]
    read_only: bool = False
    destructive: bool = False


@dataclass
class Image:
    data: bytes
    mime: str
    about: dict = field(default_factory=dict)


TOOLS: dict[str, Tool] = {}


def tool(description: str, required: tuple[str, ...] = (), read_only: bool = False, destructive: bool = False,
         **props: dict):
    def register(fn):
        schema = {"type": "object", "properties": props, "required": list(required), "additionalProperties": False}
        TOOLS[fn.__name__] = Tool(fn.__name__, description, schema, fn, read_only, destructive)
        return fn
    return register


def _s(desc: str, **kw) -> dict:
    return {"type": "string", "description": desc, **kw}


def _n(desc: str, **kw) -> dict:
    return {"type": "number", "description": desc, **kw}


def _b(desc: str) -> dict:
    return {"type": "boolean", "description": desc}


BOARD = _s("one board: B3.2 (port 2 of bay B3, a DATA ×4 bay) or A1 (a bay holding one board)")
BAY = _s("a bay (B3), or one of its boards (B3.2): its node")


class Rack:
    """What every tool reads the rack through: config/lab.yaml, boards.yaml, the hub and the nodes, asked
    afresh on each call (a board's power, device and lease change between two)."""

    def __init__(self, lab: Path | None, boards: Path = bayctl.BOARDS_YAML, rack: Path = bayctl.RACK_YAML):
        self.lab, self.boards, self.rack = lab, boards, rack
        self.warnings: list[str] = []

    def bays(self, names: list[str] | None = None) -> dict[str, Bay]:
        return bayctl.load_bays(self.lab, self.boards, names=names, warnings=self.warnings)

    def board(self, name: str) -> Bay:
        return bayctl.get_bay(self.bays([name]), name)

    def node(self, name: str) -> Bay:
        return bayctl.node_bay(self.bays([name]), name)

    def families(self) -> dict:
        return bayctl._yaml(self.boards).get("boards", {}) or {}


def holds(bay: Bay) -> None:
    """Go on only if this host holds the board's lease: its port's, or its node's."""
    lease = bayctl.port_doc(bay).get("lease") if bay.slot else None
    if not lease:
        lease = bayctl.api(bay, "/api/access").get("lease")
    if lease and lease.get("yours"):
        return
    if lease:
        raise BayError(f"{bay.id} is reserved by {lease.get('holder')}"
                       + (f" ({lease['note']})" if lease.get("note") else "") + ": leave it alone")
    raise BayError(f"{bay.id}: take its lease first (the lease tool); the tools that act on a board need it")


def _device(dev: dict | None) -> dict | None:
    if not dev:
        return None
    return {k: dev.get(k) for k in ("vid", "pid", "manufacturer", "product", "serial") if dev.get(k) not in (None, "")}


def _compact(d: dict) -> dict:
    return {k: v for k, v in d.items() if v not in (None, "", [], False)}


def _power(bay: Bay, r: dict) -> dict:
    """What a control POST answered, for one board: its port's power, or the node's one DUT's."""
    if bay.slot:
        return {"board": bay.id, "power": r.get("power"), "fault": r.get("fault"), "usb": _device(r.get("usb"))}
    return {"board": bay.id, "power": r.get("dut"), "usb_devices": (r.get("usb") or {}).get("devices")}


# --- looking

@tool("The rack's boards: each one's id, board family, name, Zephyr target, runner, probe, console, node "
      "address and USB device.  With probe, each one's power too (asks every node).",
      read_only=True, probe=_b("also each board's power, from its node (slower)"))
def list_bays(rack: Rack, a: dict):
    bays = rack.bays()
    ports: dict[str, dict] = {}
    out = []
    for b in bays.values():
        d = _compact({"id": b.id, "family": b.board, "nick": (b.reported or {}).get("nick"), "target": b.platform,
                      "runner": b.runner, "probe_id": b.probe_id, "console": b.console, "serial": b.serial,
                      "host": b.host, "role": b.role, "empty": b.vacant, "device": _device(b.device),
                      "other_board_in_slot": b.mismatch})
        d["in_map"] = b.ci
        if a.get("probe"):
            try:
                if b.slot:
                    if b.node not in ports:
                        ports[b.node] = {x.get("port"): x for x in bayctl.node_ports(b)}
                    pw = (ports[b.node].get(b.slot) or {}).get("power") or {}
                else:
                    pw = bayctl.api(b, "/api/status", timeout=3).get("dut", {})
                d["power"] = {"on": bool(pw.get("on")), "ma": pw.get("ma", 0)}
            except BayError:
                d["power"] = "unreachable"
        out.append(d)
    return out


@tool("A bay's node: its full status (GET /api/status) and, for a DATA bay, each port's power, fault, USB "
      "device, USB/IP client and lease.", required=("bay",), read_only=True, bay=BAY)
def bay_status(rack: Rack, a: dict):
    node = rack.node(a["bay"])
    out = {"status": bayctl.api(node, "/api/status")}
    if node.multi:
        out["ports"] = bayctl.node_ports(node)
    return out


@tool("Who may do what on a bay: this host's address and rights, the lease (holder, note, time left) and the "
      "open connections (USB/IP, consoles).", required=("bay",), read_only=True, bay=BAY)
def access_show(rack: Rack, a: dict):
    return bayctl.api(rack.node(a["bay"]), "/api/access")


@tool("The power hub: its rows, the nodes on each (position, address, state) and its power.", read_only=True)
def hub_status(rack: Rack, a: dict):
    return bayctl.api(bayctl.hub_device(rack.lab), "/api/status")


@tool("The power hub's recent events: rows switched, nodes joining or leaving, faults.", read_only=True)
def hub_events(rack: Rack, a: dict):
    return bayctl.api(bayctl.hub_device(rack.lab), "/api/events")


@tool("A picture from a bay's camera, which looks down at its boards: their LEDs, screens, silkscreen.",
      required=("bay",), read_only=True, bay=BAY,
      light=_s("the camera's light for this picture (default on; auto: the bay's setting)", enum=["on", "off", "auto"]))
def camera_snapshot(rack: Rack, a: dict):
    node = rack.node(a["bay"])
    light = a.get("light", "on")
    url = f"http://{node.host}:{node.camera_port}/snapshot.jpg?light={light}"
    try:
        with urllib.request.urlopen(url, timeout=15) as r:
            data = r.read()
    except urllib.error.HTTPError as e:
        why = {503: "no camera answers on this bay", 403: "this host has no camera right on this bay"}
        raise BayError(f"{node.id}: snapshot: {e.code} {why.get(e.code, e.reason)}") from None
    except (urllib.error.URLError, OSError) as e:
        raise BayError(f"{node.id}: cannot reach {url} ({getattr(e, 'reason', e)})") from None
    return Image(_fit(data), "image/jpeg", {"bay": node.id, "light": light, "bytes": len(data)})


def _fit(jpeg: bytes) -> bytes:
    """The picture with its longer side at most IMAGE_EDGE, when Pillow is there to scale it."""
    try:
        from PIL import Image as Pil
        im = Pil.open(io.BytesIO(jpeg))
        if max(im.size) <= IMAGE_EDGE:
            return jpeg
        im.thumbnail((IMAGE_EDGE, IMAGE_EDGE))
        buf = io.BytesIO()
        im.convert("RGB").save(buf, "JPEG", quality=85)
        return buf.getvalue()
    except Exception:           # no Pillow, or a picture it cannot read: as the camera made it
        return jpeg


@tool("The Zephyr targets mechanical/boards/boards.yaml gives for the USB device in a board's slot, as the node's "
      "page suggests them, with the slot's current target, name and icon.  Several when the VID:PID is the probe's "
      "(an ST-LINK is on a dozen Nucleos): tell them apart by the product string or the camera, or ask.",
      required=("bay",), read_only=True, bay=BOARD)
def suggest_targets(rack: Rack, a: dict):
    b = rack.board(a["bay"])
    if b.reported is None:
        raise BayError(f"{b.id}: its node did not answer")
    dev = b.device
    if not dev:
        raise BayError(f"{b.id}: no USB device in the slot now: power it on (power), then ask again")
    found = bayctl.target_suggestions(dev, rack.families())
    out = {"bay": b.id, "device": _device(dev),
           "current": _compact({k: b.reported.get(k) for k in ("board", "runner", "probe_id", "console", "map",
                                                               "nick", "icon")}),
           "suggestions": found}
    if not found:
        out["note"] = "boards.yaml has no target for this USB ID: find_zephyr_boards finds one by name"
    elif len(found) > 1:
        out["note"] = "several targets share this USB ID: it is the probe's, not the board's"
    return out


@tool("Zephyr boards whose name matches a regular expression, from `west boards` in a Zephyr workspace: every "
      "board Zephyr has, not only the rack's.  A board with one qualifier is named alone (nucleo_g474re); with "
      "several, name/qualifier (nrf5340dk/nrf5340/cpuapp).", required=("pattern",), read_only=True,
      pattern=_s("a regular expression on board names: nucleo_g4, ^xiao_"))
def find_zephyr_boards(rack: Rack, a: dict):
    if os.environ.get("BAYCTL_WEST"):
        west = shlex.split(os.environ["BAYCTL_WEST"])
    else:
        west = [shutil.which("west")] if shutil.which("west") else [sys.executable, "-m", "west"]
    base = os.environ.get("ZEPHYR_BASE")
    cwd = os.environ.get("BAYCTL_ZEPHYR") or (str(Path(base).parent) if base else None)
    try:
        r = subprocess.run([*west, "boards", "-n", a["pattern"], "-f", "{name}|{qualifiers}|{vendor}"], cwd=cwd,
                           capture_output=True, text=True, encoding="utf-8", timeout=120)
    except (OSError, subprocess.SubprocessError) as e:
        raise BayError(f"west boards: {e}") from None
    if r.returncode:
        raise BayError(f"west boards: {(r.stderr or r.stdout).strip()[-500:]} (BAYCTL_ZEPHYR names the west "
                       f"workspace, BAYCTL_WEST the west to run)")
    boards = []
    for line in r.stdout.splitlines():
        name, _, rest = line.strip().partition("|")
        quals, _, vendor = rest.partition("|")
        if name:
            boards.append(_compact({"name": name, "qualifiers": [q for q in quals.split(",") if q],
                                    "vendor": vendor}))
    out = {"count": len(boards), "boards": boards[:100]}
    if len(boards) > 100:
        out["note"] = "the first 100: narrow the pattern"
    return out


# --- reserving

@tool("Reserve a board for this host (or renew the reservation): while it lasts, its node answers only this host "
      "for control, console and USB/IP.  The tools that act on a board need it.", required=("bay",), bay=BOARD,
      duration=_s("how long: 15m, 2h, 600 (seconds); default 1h"), note=_s("shown on the node's page"))
def lease(rack: Rack, a: dict):
    b = rack.board(a["bay"])
    d = bayctl.lease(b, bayctl.duration(a.get("duration", "1h")), a.get("note") or "bayctl mcp")
    return {"bay": b.id, "holder": d.get("you"), "remaining_s": bayctl.lease_left(b, d)}


@tool("End this host's reservation of a board.", required=("bay",), bay=BOARD)
def release(rack: Rack, a: dict):
    b = rack.board(a["bay"])
    bayctl.release(b)
    return {"bay": b.id, "released": True}


# --- acting on one board (its lease first)

@tool("Switch a board's power: on, off, cycle (off, then on after ms), or cancel a queued power on.  On a DATA bay, "
      "a power on the bay's budget has no room for fails; when_available queues it instead, and wait_s also waits "
      "that long for it (then cancels it and fails).", required=("bay", "action"), destructive=True, bay=BOARD,
      action=_s("what to do", enum=["on", "off", "cycle", "cancel"]),
      ms=_n("cycle: how long it stays off, in milliseconds (default 1000)"),
      when_available=_b("on: queue it until the bay's budget has room (DATA bays)"),
      wait_s=_n("on: queue it and wait up to this many seconds for it (DATA bays)"))
def power(rack: Rack, a: dict):
    b = rack.board(a["bay"])
    holds(b)
    action, wait = a["action"], a.get("wait_s")
    queue = bool(a.get("when_available")) or wait is not None
    if queue and action != "on":
        raise BayError("when_available and wait_s go with on")
    if (queue or action == "cancel") and not b.slot:
        raise BayError(f"{b.id}: a queued power on is a DATA bay port's (within the bay's power budget)")
    if action == "cancel":
        return {"bay": b.id, "cancelled": bayctl.cancel_queued(b)}
    body: dict = {"action": action}
    if action == "cycle":
        body["ms"] = int(a.get("ms", 1000))
    if queue:
        body["when"] = "available"
    r = bayctl.control(b, "power", body)
    queued = queue and bool((r.get("power") or {}).get("queued"))
    if queued and wait is not None:
        bayctl.wait_powered([b], float(wait), say=lambda _: None)
        return _power(b, bayctl.port_doc(b))
    return {**_power(b, r), **({"queued": True} if queued else {})}


@tool("Pulse a board's RESET line.", required=("bay",), destructive=True, bay=BOARD,
      ms=_n("how long RESET is held, in milliseconds (default 100)"))
def reset(rack: Rack, a: dict):
    b = rack.board(a["bay"])
    holds(b)
    return _power(b, bayctl.control(b, "reset", {"ms": int(a.get("ms", 100))}))


@tool("Put a board in its ROM bootloader: BOOT held while RESET is pulsed, or while its port's power is cycled.",
      required=("bay",), destructive=True, bay=BOARD,
      power_cycle=_b("cycle the port's power instead of pulsing RESET (DATA bay ports; a logic analyzer's BOOTSEL)"))
def boot(rack: Rack, a: dict):
    b = rack.board(a["bay"])
    holds(b)
    if a.get("power_cycle") and not b.slot:
        raise BayError(f"{b.id}: power_cycle is a DATA bay port's; a bay's one board boots through its AUX RESET")
    return _power(b, bayctl.control(b, "boot", {"power_cycle": True} if a.get("power_cycle") else {}))


@tool("What a flash needs: the node in USB/IP mode, the board on (or power-cycled), its USB device attached to "
      "this host.  Returns its console's path and what `west flash` takes (runner, probe id).  Linux only (usbip).",
      required=("bay",), destructive=True, bay=BOARD,
      power_cycle=_b("power-cycle the board first"), timeout=_n("seconds to wait for its USB device (default 30)"))
def prepare(rack: Rack, a: dict):
    b = rack.board(a["bay"])
    holds(b)
    if not sys.platform.startswith("linux"):
        raise BayError("prepare attaches the board over USB/IP, which needs Linux: run this server on the CI host")
    serial = bayctl.prepare(b, bool(a.get("power_cycle")), float(a.get("timeout", 30)))
    return _compact({"bay": b.id, "target": b.platform, "runner": b.runner, "probe_id": bayctl.flash_id(b),
                     "console": serial})


@tool("A board's console: read what it prints for some seconds, or until a regular expression matches.  send "
      "writes a line first (a shell command); reset pulses RESET once the console is open, to catch the boot.  "
      "The console is the board's own: its node's AUX UART (a one-board bay with console aux) or its USB serial "
      "port, once attached to this host (prepare).  A console takes one client: it fails while another holds it.",
      required=("bay",), bay=BOARD,
      send=_s("a line to send first (needs the board's lease)"),
      enter=_s("what ends the line sent (default crlf)", enum=list(ENTER)),
      reset=_b("pulse RESET once the console is open (needs the board's lease)"),
      seconds=_n("how long to read at most (default 5, at most 120)"),
      until=_s("stop as soon as the output matches this regular expression: 'uart:~\\$ $', 'PROJECT EXECUTION'"),
      via=_s("which console (default: the board target's)", enum=["aux", "usb"]))
def console(rack: Rack, a: dict):
    b = rack.board(a["bay"])
    if a.get("send") is not None or a.get("reset"):
        holds(b)
    until = re.compile(a["until"], re.MULTILINE) if a.get("until") else None
    seconds = min(float(a.get("seconds", 5)), 120.0)
    via = a.get("via") or ("aux" if b.console == "aux" else "usb" if b.console.startswith("usb") else None)
    if via is None:
        raise BayError(f"{b.id}: its target says console none: name one (via aux or usb)")
    if via == "aux":
        if b.slot:
            raise BayError(f"{b.id}: a DATA bay's board has no AUX UART: its console is its own USB (via usb)")
        ch, where = _Sock(b.host, b.aux_port), f"{b.host}:{b.aux_port} (AUX UART)"
    else:
        path = b.serial
        if not path:
            raise BayError(f"{b.id}: {bayctl._no_console(b)}")
        if not Path(path).exists():
            raise BayError(f"{b.id}: {path} is not here: attach the board to this host first (prepare)")
        ch, where = _Tty(path, b.baud), path
    t0 = time.monotonic()
    try:
        if a.get("reset"):
            bayctl.control(b, "reset", {"ms": 100})
        if a.get("send") is not None:
            ch.send(a["send"].encode() + ENTER[a.get("enter", "crlf")])
        raw, matched, closed = _read(ch, t0 + seconds, until)
    finally:
        ch.close()
    out = {"bay": b.id, "console": where, "output": _clip(_text(raw)), "seconds": round(time.monotonic() - t0, 2)}
    if until:
        out["matched"] = matched
    if closed:
        out["closed"] = "the console closed (the board re-enumerated, or the node gave it to someone else)"
    return out


ANSI = re.compile(r"\x1b(\[[0-9;?]*[ -/]*[@-~]|[@-Z\\-_])")


def _text(raw: bytes) -> str:
    """Console bytes as text: colours and cursor moves dropped, line ends as \\n."""
    return ANSI.sub("", raw.decode("utf-8", "replace")).replace("\r\n", "\n").replace("\r", "\n")


def _clip(text: str) -> str:
    if len(text) <= MAX_TEXT:
        return text
    half = MAX_TEXT // 2
    return f"{text[:half]}\n[... {len(text) - MAX_TEXT} characters left out ...]\n{text[-half:]}"


def _read(ch, deadline: float, until: re.Pattern | None) -> tuple[bytes, bool, bool]:
    """Bytes until the deadline, a match or the end: (bytes, matched, closed)."""
    buf = b""
    while (left := deadline - time.monotonic()) > 0:
        data = ch.recv(min(left, 0.5))
        if data is None:
            return buf, False, True
        if data:
            buf += data
            if until and until.search(_text(buf)):
                return buf, True, False
    return buf, False, False


class _Sock:
    """A node's raw AUX port (TCP 4000)."""

    def __init__(self, host: str, port: int):
        try:
            self.s = socket.create_connection((host, port), timeout=5)
        except OSError as e:
            raise BayError(f"{host}:{port}: no console ({e}): no console right, or the node is off") from None

    def recv(self, timeout: float) -> bytes | None:
        self.s.settimeout(timeout)
        try:
            data = self.s.recv(4096)
        except TimeoutError:
            return b""
        except OSError:
            return None
        return data or None

    def send(self, data: bytes) -> None:
        self.s.sendall(data)

    def close(self) -> None:
        self.s.close()


class _Tty:
    """A serial port on this host (an attached board's /dev/serial/by-id/...), raw, at the board's speed."""

    def __init__(self, path: str, baud: int):
        import termios
        speed = getattr(termios, f"B{baud}", None)
        if speed is None:
            raise BayError(f"{baud} Bd: not a speed this system's serial ports take")
        self.fd = os.open(path, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
        try:
            iflag, oflag, cflag, lflag, _, _, cc = termios.tcgetattr(self.fd)
            iflag &= ~(termios.IGNBRK | termios.BRKINT | termios.PARMRK | termios.ISTRIP | termios.INLCR
                       | termios.IGNCR | termios.ICRNL | termios.IXON)
            oflag &= ~termios.OPOST
            lflag &= ~(termios.ECHO | termios.ECHONL | termios.ICANON | termios.ISIG | termios.IEXTEN)
            cflag = (cflag & ~(termios.CSIZE | termios.PARENB)) | termios.CS8 | termios.CREAD | termios.CLOCAL
            cc[termios.VMIN], cc[termios.VTIME] = 0, 0
            termios.tcsetattr(self.fd, termios.TCSANOW, [iflag, oflag, cflag, lflag, speed, speed, cc])
        except Exception:
            os.close(self.fd)
            raise

    def recv(self, timeout: float) -> bytes | None:
        if not select.select([self.fd], [], [], timeout)[0]:
            return b""
        try:
            return os.read(self.fd, 4096) or None
        except BlockingIOError:
            return b""
        except OSError:
            return None                 # the device went away: the board re-enumerated

    def send(self, data: bytes) -> None:
        while data:
            select.select([], [self.fd], [], 2)
            data = data[os.write(self.fd, data):]

    def close(self) -> None:
        os.close(self.fd)


@tool("Declare a board on its node: its Zephyr target, west runner, probe id, console, whether twister's hardware "
      "map takes it, its name and icon on the bay page.  Only the fields given change (\"\" clears one).  Saved for "
      "the USB device in the slot now, so the board must be plugged in and on.", required=("bay",), bay=BOARD,
      target=_s("its Zephyr board target: nucleo_g474re, xiao_esp32c6/esp32c6/hpcore (\"\" clears it)"),
      runner=_s("its west runner: openocd, jlink, stm32cubeprogrammer, esp32, ..."),
      probe_id=_s("west flash --dev-id (\"\": the device's USB serial number)"),
      console=_s("usb (its USB's first serial port), usb:NN (interface NN), aux (one-board bays) or none"),
      in_map=_b("in twister's hardware map (bayctl hwmap)"),
      nick=_s("its name on the bay page, up to 20 characters (27 bytes of UTF-8)"),
      icon=_s("its maker's icon on the bay page (\"\": none)", enum=[*bayctl.BOARD_ICONS, ""]))
def set_board(rack: Rack, a: dict):
    b = rack.board(a["bay"])
    body = bayctl.target_body(board=a.get("target"), runner=a.get("runner"), probe_id=a.get("probe_id"),
                             console=a.get("console"), map=a.get("in_map"), nick=a.get("nick"), icon=a.get("icon"))
    if not body:
        raise BayError("nothing to set: give target, runner, probe_id, console, in_map, nick or icon")
    holds(b)
    return bayctl.set_board(b, body)


@tool("Name what is plugged on a DATA ×4 bay's header pins (P1-P8, VREF, BOOT, RESET of each port), as the bay page "
      "shows them; \"\" clears a name.", required=("bay", "pins"), bay=BAY,
      pins={"type": "object", "additionalProperties": {"type": "string"},
            "description": "pin -> name: {\"2:P1\": \"D9\", \"2:BOOT\": \"BOOT0\", \"3:P2\": \"\"}"})
def label(rack: Rack, a: dict):
    dev = rack.node(a["bay"])
    doc = bayctl.api(dev, "/api/wires", bayctl.labels_body([f"{k}={v}" for k, v in a["pins"].items()]))
    return {"bay": dev.id, "labels": doc.get("labels") or []}


@tool("A DATA ×4 bay's pin matrix: which port pins are on the buses A-H (which the logic analyzer reads, and which "
      "join boards' pins).  Without buses, names or open_all it shows the matrix.  buses replaces every assignment "
      "(pins not listed come off); moving pins needs the lease of every board whose pins move.",
      required=("bay",), bay=BAY,
      buses={"type": "object", "additionalProperties": {"type": "array", "items": {"type": "string"}},
             "description": "bus -> its pins: {\"A\": [\"2:P1\", \"3:P2\"], \"B\": [\"2:P2\"]}"},
      names={"type": "object", "additionalProperties": {"type": "string"},
             "description": "bus -> what it carries: {\"A\": \"UART TX\"}"},
      open_all=_b("every pin off the buses"))
def wire(rack: Rack, a: dict):
    bays = rack.bays([a["bay"]])
    dev = bayctl.node_bay(bays, a["bay"])
    doc = bayctl.api(dev, "/api/wires")
    assign = [f"{bus}={','.join(pins)}" for bus, pins in (a.get("buses") or {}).items()]
    names = [f"{bus}={name}" for bus, name in (a.get("names") or {}).items()]
    body = bayctl.wires_body(assign, names, doc, bool(a.get("open_all")))
    if "pins" in body:
        for port in sorted({p["port"] for p in body["pins"]} | {p["port"] for p in doc.get("pins") or []}):
            board = bays.get(f"{dev.id}.{port}")
            if board is None:
                raise BayError(f"{dev.id}: no port {port}")
            holds(board)
    if body:
        doc = bayctl.api(dev, "/api/wires", body)
    return _wires(dev.id, doc)


def _wires(bay_id: str, d: dict) -> dict:
    labels = {(x["port"], x["pin"]): x["name"] for x in d.get("labels") or []}
    carried = bayctl.wire_names(d)
    buses = {}
    for i, bus in enumerate(bayctl.BUSES):
        pins = []
        for p in d.get("pins") or []:
            if p["bus"] == bus:
                name = labels.get((p["port"], f"P{p['pin']}"))
                pins.append(f"{bay_id}.{p['port']}:P{p['pin']}" + (f" ({name})" if name else "")
                            + ("" if p.get("closed", True) else " [held open]"))
        if pins or (i < len(carried) and carried[i]):
            buses[bus] = _compact({"carries": carried[i] if i < len(carried) else "", "pins": pins})
    out = {"bay": bay_id, "matrix": bool(d.get("matrix")), "buses": buses}
    held = [f"{bay_id}.{p['port']}" for p in d.get("ports") or [] if p.get("held")]
    if held:
        out["held_open"] = held
    if d.get("changed"):
        out["switches_moved"] = d["changed"]
    if d.get("error"):
        out["error"] = d["error"]
    return out


@tool("One capture with a DATA ×4 bay's logic analyzer, decoded by the bay page's own decoders (UART, I2C, SPI, "
      "CAN, 1-Wire, WS2812, PWM, SWD): what each decoder read, as text and values.  The files are saved for the bay "
      "page to open.  Needs Node 22 or later.", required=("bay",), bay=BAY,
      channels={"type": "array", "items": {"type": "string"},
                "description": "buses A-H, mark, CH1-CH24 (default A-H; what the trigger and decoders read is added)"},
      decoders={"type": "array", "items": {"type": "string"},
                "description": "uart:rx=A,baud=115200  i2c:sda=C,scl=D  spi:cs=E,sck=F,mosi=G,miso=H  can:rx=A,"
                               "baud=500000  onewire:dq=A  ws2812:din=A  pwm:in=A  swd:swclk=A,swdio=B"},
      rate=_s("samples per second: 10M (default), 500k"),
      duration=_s("100us, 20ms, 1s, or all (default: as much as the buffer holds)"),
      pre=_n("percent of the capture before the trigger (default 20)"),
      trigger=_s("<channel>[:fall|:rise] (default: the first channel, falling)"),
      reset_bay=_s("trigger as this board leaves reset, which it is made to do: B3.2 (needs its lease)"),
      timeout=_n("seconds to wait for the trigger (default 10)"))
def capture(rack: Rack, a: dict):
    bays = rack.bays([a["bay"]])
    dev = bayctl.node_bay(bays, a["bay"])
    if a.get("reset_bay"):
        holds(bayctl.get_bay(bays, a["reset_bay"]))
    try:
        carried = bayctl.wire_names(bayctl.api(dev, "/api/wires"))
    except BayError:
        carried = []
    stamp = time.strftime("%Y%m%d-%H%M%S")
    folder = Path(tempfile.gettempdir()) / "bayctl-captures"
    folder.mkdir(parents=True, exist_ok=True)
    timeout = float(a.get("timeout", 10))
    ns = Namespace(ch=",".join(a["channels"]) if a.get("channels") else None, decode=list(a.get("decoders") or []),
                   reset=a.get("reset_bay"), trigger=a.get("trigger"), pre=float(a.get("pre", 20)),
                   rate=a.get("rate", "10M"), duration=a.get("duration", "all"), timeout=timeout,
                   output=str(folder / f"{dev.id.lower()}-{stamp}"))
    spec = bayctl.capture_spec(ns, dev, carried, stamp)
    node = shutil.which("node")
    if not node:
        raise BayError("capture runs the bay page's decoders on Node: install Node 22 or later")
    r = subprocess.run([node, str(bayctl.ANALYZER_CAPTURE)], input=json.dumps(spec), capture_output=True, text=True,
                       encoding="utf-8", timeout=timeout + 120)
    if r.returncode == 3:
        raise BayError(f"{dev.id}: no trigger within {timeout:g} s")
    if r.returncode:
        raise BayError(f"{dev.id}: capture: {(r.stderr or r.stdout).strip()[-800:]}")
    out = spec["out"]
    dec = json.loads(Path(f"{out}.decoded.json").read_text(encoding="utf-8"))
    rows = []
    for row in dec.get("rows") or []:
        items = row.get("items") or []
        joiner = "" if str(row.get("label", "")).startswith("UART") else " "
        rows.append(_compact({"label": row.get("label"), "lane": row.get("lane"), "count": len(items),
                              "text": _clip(joiner.join(str(it.get("text", "")) for it in items)),
                              "values": (row.get("values") or [])[:4096], "stats": row.get("stats")}))
    rate, samples = dec.get("rate") or spec["rate"], dec.get("samples") or 0
    result = {"bay": dev.id, "rate": rate, "samples": samples, "seconds": samples / rate if rate else None,
              "rows": rows, "files": {"capture": f"{out}.capture.json", "decoded": f"{out}.decoded.json"}}
    warnings = [x for x in r.stderr.splitlines() if x.strip()]
    if warnings:
        result["warnings"] = warnings
    return result


# ------------------------------------------------------------------------- the protocol

class RpcError(Exception):
    def __init__(self, code: int, message: str):
        super().__init__(message)
        self.code = code


def describe(t: Tool) -> dict:
    return {"name": t.name, "description": t.description, "inputSchema": t.schema,
            "annotations": {"readOnlyHint": t.read_only, "destructiveHint": t.destructive, "openWorldHint": False}}


def call(rack: Rack, params: dict) -> dict:
    t = TOOLS.get(params.get("name"))
    if t is None:
        raise RpcError(-32602, f"no tool {params.get('name')!r}")
    args = params.get("arguments") or {}
    missing = [k for k in t.schema["required"] if k not in args]
    extra = sorted(set(args) - set(t.schema["properties"]))
    rack.warnings.clear()
    try:
        if missing or extra:
            raise BayError("; ".join(([f"missing: {', '.join(missing)}"] if missing else [])
                                     + ([f"no such argument: {', '.join(extra)}"] if extra else [])))
        result = t.run(rack, args)
    except BayError as e:
        return {"content": [{"type": "text", "text": str(e)}], "isError": True}
    except Exception as e:      # a tool's failure is the agent's to read, not the end of the server
        return {"content": [{"type": "text", "text": f"{type(e).__name__}: {e}"}], "isError": True}
    content = []
    if isinstance(result, Image):
        content.append({"type": "image", "data": base64.b64encode(result.data).decode(), "mimeType": result.mime})
        result = result.about
    content.append({"type": "text", "text": json.dumps(result, ensure_ascii=False, indent=1)})
    if rack.warnings:
        content.append({"type": "text", "text": "\n".join(f"warning: {w}" for w in rack.warnings)})
    return {"content": content, "isError": False}


def handle(rack: Rack, msg) -> dict | list | None:
    """One message's answer; None for a notification (or a client's answer: this server asks nothing)."""
    if isinstance(msg, list):
        return [r for m in msg if (r := handle(rack, m)) is not None] or None
    if not isinstance(msg, dict) or "method" not in msg:
        return None
    if "id" not in msg:
        return None             # notifications/initialized, notifications/cancelled: nothing to answer
    mid, method, params = msg["id"], msg["method"], msg.get("params") or {}
    try:
        if method == "initialize":
            asked = params.get("protocolVersion")
            result = {"protocolVersion": asked if asked in PROTOCOLS else PROTOCOLS[-1],
                      "capabilities": {"tools": {"listChanged": False}}, "serverInfo": SERVER,
                      "instructions": INSTRUCTIONS}
        elif method == "ping":
            result = {}
        elif method == "tools/list":
            result = {"tools": [describe(t) for t in TOOLS.values()]}
        elif method == "tools/call":
            result = call(rack, params)
        else:
            raise RpcError(-32601, f"no method {method!r}")
    except RpcError as e:
        return {"jsonrpc": "2.0", "id": mid, "error": {"code": e.code, "message": str(e)}}
    return {"jsonrpc": "2.0", "id": mid, "result": result}


def serve(lab: Path | None, boards: Path = bayctl.BOARDS_YAML, rack: Path = bayctl.RACK_YAML,
          stdin=None, stdout=None) -> int:
    """Answer MCP messages from stdin until it closes."""
    os.environ.pop("BAYCTL_KEY", None)          # no admin request, whatever a tool might try
    inp, out = stdin or sys.stdin, stdout or sys.stdout
    saved, sys.stdout = sys.stdout, sys.stderr  # bayctl's own prints must not get into the protocol's stream
    state = Rack(lab, boards, rack)
    try:
        while line := inp.readline():
            if not line.strip():
                continue
            try:
                reply = handle(state, json.loads(line))
            except json.JSONDecodeError as e:
                reply = {"jsonrpc": "2.0", "id": None, "error": {"code": -32700, "message": f"not JSON: {e}"}}
            if reply is not None:
                out.write(json.dumps(reply) + "\n")
                out.flush()
    finally:
        sys.stdout = saved
    return 0


if __name__ == "__main__":
    sys.exit(bayctl.main([*sys.argv[1:], "mcp"]))          # python tools/bayctl_mcp.py [--lab FILE]
