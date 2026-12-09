"""Tests for tools/bayctl_mcp.py (`bayctl mcp`): the protocol, and the tools against the firmware's simulated node.

    python -m unittest discover -s tools/tests -v

No rack needed: the node is firmware/bay-node/web/dev_server.py, as in test_bayctl.py; an AUX console is a local
server, a USB console a pseudo-terminal.
"""

from __future__ import annotations

import base64
import io
import json
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time
import unittest
import urllib.request
from pathlib import Path
from unittest import mock

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[1] / "tools"))
sys.path.insert(0, str(HERE))

import bayctl  # noqa: E402
import bayctl_mcp  # noqa: E402
from test_bayctl import BAYCTL, lab_file, start_node  # noqa: E402

_env = mock.patch.dict(os.environ, {"BAYCTL_HUB": "none"})


def setUpModule():
    _env.start()


def tearDownModule():
    _env.stop()


def rpc(rack, method: str, params: dict | None = None, id_: int = 1) -> dict:
    return bayctl_mcp.handle(rack, {"jsonrpc": "2.0", "id": id_, "method": method, "params": params or {}})


def call(rack, name: str, **args) -> dict:
    return rpc(rack, "tools/call", {"name": name, "arguments": args})["result"]


def ok(test: unittest.TestCase, rack, name: str, **args):
    """A tool's JSON answer, the call having succeeded."""
    r = call(rack, name, **args)
    text = next(c["text"] for c in r["content"] if c["type"] == "text")
    test.assertFalse(r["isError"], text)
    return json.loads(text)


def fails(test: unittest.TestCase, rack, name: str, **args) -> str:
    """A tool's error, the call having failed."""
    r = call(rack, name, **args)
    test.assertTrue(r["isError"], r["content"])
    return r["content"][0]["text"]


def node_get(port: int, path: str) -> None:
    urllib.request.urlopen(f"http://127.0.0.1:{port}{path}").read()


# ------------------------------------------------------------------------- the protocol

class Protocol(unittest.TestCase):
    """JSON-RPC as MCP clients speak it: no rack needed."""

    def setUp(self):
        self.rack = bayctl_mcp.Rack(lab_file({}))

    def test_initialize(self):
        r = rpc(self.rack, "initialize", {"protocolVersion": "2025-03-26", "capabilities": {}})["result"]
        self.assertEqual((r["protocolVersion"], r["serverInfo"]["name"]), ("2025-03-26", "bayctl"))
        self.assertEqual(r["capabilities"], {"tools": {"listChanged": False}})
        self.assertIn("lease", r["instructions"])
        newer = rpc(self.rack, "initialize", {"protocolVersion": "2099-01-01"})["result"]
        self.assertEqual(newer["protocolVersion"], bayctl_mcp.PROTOCOLS[-1])     # what this server speaks

    def test_tools(self):
        tools = {t["name"]: t for t in rpc(self.rack, "tools/list")["result"]["tools"]}
        self.assertEqual(set(tools), {
            "list_bays", "bay_status", "access_show", "hub_status", "hub_events", "camera_snapshot",
            "suggest_targets", "find_zephyr_boards", "lease", "release", "power", "reset", "boot", "prepare",
            "console", "set_board", "label", "wire", "capture"})            # nothing admin: no update, access, row
        for name, t in tools.items():
            s = t["inputSchema"]
            self.assertEqual(s["type"], "object", name)
            self.assertLessEqual(set(s["required"]), set(s["properties"]), name)
            self.assertTrue(t["description"], name)
        self.assertTrue(tools["list_bays"]["annotations"]["readOnlyHint"])
        self.assertTrue(tools["power"]["annotations"]["destructiveHint"])
        self.assertFalse(tools["set_board"]["annotations"]["readOnlyHint"])

    def test_messages(self):
        self.assertIsNone(bayctl_mcp.handle(self.rack, {"jsonrpc": "2.0", "method": "notifications/initialized"}))
        self.assertEqual(rpc(self.rack, "ping")["result"], {})
        self.assertEqual(rpc(self.rack, "resources/list")["error"]["code"], -32601)
        self.assertEqual(rpc(self.rack, "tools/call", {"name": "update", "arguments": {}})["error"]["code"], -32602)
        self.assertIn("missing: bay", fails(self, self.rack, "power", action="on"))
        self.assertIn("no such argument: force", fails(self, self.rack, "release", bay="A1", force=True))
        batch = bayctl_mcp.handle(self.rack, [{"jsonrpc": "2.0", "id": 7, "method": "ping"},
                                              {"jsonrpc": "2.0", "method": "notifications/cancelled"}])
        self.assertEqual(batch, [{"jsonrpc": "2.0", "id": 7, "result": {}}])

    def test_serve_drops_the_admin_key(self):
        """No signed request, whatever a tool might try: BAYCTL_KEY is gone from the server's environment."""
        out = io.StringIO()
        msgs = "\n".join([json.dumps({"jsonrpc": "2.0", "id": 1, "method": "ping"}), "{not json", ""])
        with mock.patch.dict(os.environ, {"BAYCTL_KEY": "0" * 64}):
            bayctl_mcp.serve(lab_file({}), stdin=io.StringIO(msgs), stdout=out)
            self.assertNotIn("BAYCTL_KEY", os.environ)
        replies = [json.loads(x) for x in out.getvalue().splitlines()]
        self.assertEqual(replies[0], {"jsonrpc": "2.0", "id": 1, "result": {}})
        self.assertEqual(replies[1]["error"]["code"], -32700)

    def test_stdio(self):
        """`bayctl mcp` itself: one JSON message a line on stdout, nothing else there."""
        msgs = [{"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2025-06-18"}},
                {"jsonrpc": "2.0", "method": "notifications/initialized"},
                {"jsonrpc": "2.0", "id": 2, "method": "tools/call", "params": {"name": "list_bays", "arguments": {}}}]
        lab = lab_file({"bays": {"A1": {"host": "127.0.0.1", "http_port": 9, "platform": "nucleo_g474re"}}})
        r = subprocess.run([sys.executable, str(BAYCTL), "--lab", str(lab), "mcp"], timeout=60, capture_output=True,
                           text=True, input="".join(json.dumps(m) + "\n" for m in msgs))
        self.assertEqual(r.returncode, 0, r.stderr)
        replies = [json.loads(x) for x in r.stdout.splitlines()]
        self.assertEqual([x["id"] for x in replies], [1, 2])
        bays = json.loads(replies[1]["result"]["content"][0]["text"])
        self.assertEqual((bays[0]["id"], bays[0]["target"]), ("A1", "nucleo_g474re"))
        self.assertIn("warning", replies[1]["result"]["content"][-1]["text"])      # its node did not answer


class Targets(unittest.TestCase):
    """What a board may be declared as: boards.yaml's suggestions, the body of a PUT, `west boards`."""

    families = bayctl._yaml(bayctl.BOARDS_YAML).get("boards", {})

    def test_suggestions_from_boards_yaml(self):
        stlink = [t["board"] for t in bayctl.target_suggestions({"vid": "0483", "pid": "374b"}, self.families)]
        self.assertIn("nucleo_g474re", stlink)
        self.assertGreater(len(stlink), 1)                          # the probe's VID:PID, on many Nucleos
        esp = [t["board"] for t in bayctl.target_suggestions({"vid": "303a", "pid": "1001"}, self.families)]
        self.assertIn("xiao_esp32c6/esp32c6/hpcore", esp)
        self.assertEqual(bayctl.target_suggestions({"vid": "1209", "pid": "c0de"}, self.families), [])
        self.assertEqual(bayctl.target_suggestions(None, self.families), [])

    def test_suggestions_per_target(self):
        """`targets:` gives a target its own ids and runner (the page's rule, board_targets.py)."""
        families = {"xiao": {"name": "Seeed XIAO", "zephyr": {
            "platform": "xiao_ble", "choices": ["xiao_esp32c3"], "runner": "uf2", "usb": ["2886:*"],
            "targets": {"xiao_esp32c3": {"runner": "esp32", "usb": ["303a:1001"]}}}}}
        self.assertEqual(bayctl.target_suggestions({"vid": "303a", "pid": "1001"}, families),
                         [{"board": "xiao_esp32c3", "runner": "esp32", "family": "xiao", "name": "Seeed XIAO"}])
        self.assertEqual([t["board"] for t in bayctl.target_suggestions({"vid": "2886", "pid": "8045"}, families)],
                         ["xiao_ble"])

    def test_target_body(self):
        self.assertEqual(bayctl.target_body(board="nucleo_g474re", runner=None, map=False, icon=""),
                         {"board": "nucleo_g474re", "map": False, "icon": ""})
        for bad, why in ((dict(console="uart"), "console"), (dict(nick="a" * 16), "15 bytes"),
                         (dict(icon="acme"), "icon"), (dict(map="yes"), "map")):
            with self.assertRaisesRegex(bayctl.BayError, why):
                bayctl.target_body(**bad)

    def test_find_zephyr_boards(self):
        fake = Path(tempfile.mkdtemp()) / "west.py"
        fake.write_text("import sys\n"
                        "assert sys.argv[1:4] == ['boards', '-n', '^nrf53'], sys.argv\n"
                        "print('nrf5340dk|nrf5340/cpuapp,nrf5340/cpunet|nordic')\n"
                        "print('nrf5340bsim|nrf5340/bsim_nrf5340/cpuapp|')\n")
        rack = bayctl_mcp.Rack(lab_file({}))
        with mock.patch.dict(os.environ, {"BAYCTL_WEST": f"{sys.executable} {fake}"}):
            r = ok(self, rack, "find_zephyr_boards", pattern="^nrf53")
            self.assertEqual(r["boards"], [
                {"name": "nrf5340dk", "qualifiers": ["nrf5340/cpuapp", "nrf5340/cpunet"], "vendor": "nordic"},
                {"name": "nrf5340bsim", "qualifiers": ["nrf5340/bsim_nrf5340/cpuapp"]}])
            self.assertIn("BAYCTL_ZEPHYR", fails(self, rack, "find_zephyr_boards", pattern="^stm32"))


# ------------------------------------------------------------------------- the tools on a DATA ×4 bay

class MultiNode(unittest.TestCase):
    """A DATA ×4 bay, B3.1 to B3.4, on the simulated node (dev_server.py --ports 4, its camera on the next port)."""

    @classmethod
    def setUpClass(cls):
        cls.proc, cls.port = start_node("--ports", "4")
        cls.lab = lab_file({"bays": {"B3": {"host": "127.0.0.1", "http_port": cls.port, "camera_port": cls.port + 1}}})
        cls.rack = bayctl_mcp.Rack(cls.lab)
        node = bayctl.node_bay(bayctl.load_bays(lab_yaml=cls.lab), "B3")
        deadline = time.monotonic() + 10
        while not all(p["usb"] for p in bayctl.node_ports(node)):         # they enumerate one after the other
            if time.monotonic() > deadline:
                cls.proc.kill()
                raise RuntimeError("the boards never enumerated")
            time.sleep(0.1)

    @classmethod
    def tearDownClass(cls):
        cls.proc.terminate()
        cls.proc.wait(5)

    def leased(self, bay: str) -> None:
        ok(self, self.rack, "lease", bay=bay, duration="10m", note="test")
        self.addCleanup(call, self.rack, "release", bay=bay)

    def test_acting_needs_the_lease(self):
        self.assertIn("take its lease first", fails(self, self.rack, "power", bay="B3.1", action="cycle"))
        self.assertIn("take its lease first", fails(self, self.rack, "reset", bay="B3.1"))
        lease = ok(self, self.rack, "lease", bay="B3.1", duration="10m")
        self.assertEqual((lease["bay"], lease["holder"]), ("B3.1", "127.0.0.1"))
        self.assertTrue(0 < lease["remaining_s"] <= 600)
        try:
            self.assertTrue(ok(self, self.rack, "power", bay="B3.1", action="cycle", ms=20)["power"]["on"])
            self.assertEqual(ok(self, self.rack, "reset", bay="B3.1", ms=20)["board"], "B3.1")
            self.assertIn("go with on", fails(self, self.rack, "power", bay="B3.1", action="off", wait_s=5))
            self.assertIn("several boards", fails(self, self.rack, "power", bay="B3", action="off"))   # one board
        finally:
            ok(self, self.rack, "release", bay="B3.1")
        self.assertIn("take its lease first", fails(self, self.rack, "power", bay="B3.1", action="off"))

    def test_someone_elses_lease(self):
        node_get(self.port, "/dev/peer?ip=192.168.1.77")
        try:
            bayctl.lease(self.rack.board("B3.4"), 600, "their job")
        finally:
            node_get(self.port, "/dev/peer")
        try:
            self.assertIn("423", fails(self, self.rack, "lease", bay="B3.4"))
            why = fails(self, self.rack, "power", bay="B3.4", action="off")
            self.assertIn("reserved by 192.168.1.77 (their job)", why)
        finally:
            node_get(self.port, "/dev/peer?ip=192.168.1.77")
            bayctl.release(self.rack.board("B3.4"))
            node_get(self.port, "/dev/peer")

    def test_declare_a_board(self):
        node_get(self.port, "/dev/usb?preset=xiao&port=3")
        self.addCleanup(node_get, self.port, "/dev/usb?preset=pico&port=3")
        s = ok(self, self.rack, "suggest_targets", bay="B3.3")
        self.assertEqual(s["device"]["vid"], "303a")
        self.assertIn("xiao_esp32c6/esp32c6/hpcore", [t["board"] for t in s["suggestions"]])
        self.assertIn("several targets", s["note"])
        self.assertIn("icon", fails(self, self.rack, "set_board", bay="B3.3", icon="acme"))     # before the network
        self.assertIn("nothing to set", fails(self, self.rack, "set_board", bay="B3.3"))
        self.assertIn("take its lease first", fails(self, self.rack, "set_board", bay="B3.3", nick="C6"))
        self.leased("B3.3")
        doc = ok(self, self.rack, "set_board", bay="B3.3", target="xiao_esp32c6/esp32c6/hpcore", runner="esp32",
                 nick="XIAO C6", icon="espressif", in_map=False)
        self.addCleanup(call, self.rack, "set_board", bay="B3.3", target="", nick="", icon="", in_map=True)
        self.assertEqual((doc["board"], doc["runner"], doc["nick"], doc["icon"], doc["map"]),
                         ("xiao_esp32c6/esp32c6/hpcore", "esp32", "XIAO C6", "espressif", False))
        self.assertEqual(doc["pinned"]["vid"], "303a")                  # saved for the device in the slot now
        b33 = next(b for b in ok(self, self.rack, "list_bays") if b["id"] == "B3.3")
        self.assertEqual((b33["target"], b33["nick"], b33["family"], b33["in_map"]),
                         ("xiao_esp32c6/esp32c6/hpcore", "XIAO C6", "xiao", False))
        self.assertEqual(ok(self, self.rack, "suggest_targets", bay="B3.3")["current"]["nick"], "XIAO C6")

    def test_target_cli(self):
        """`bayctl target`: the same PUT from the command line, and the suggestions when a slot has no target."""
        def cli(*args):
            r = subprocess.run([sys.executable, str(BAYCTL), "--lab", str(self.lab), "target", *args],
                               capture_output=True, text=True, timeout=30)
            self.assertEqual(r.returncode, 0, r.stderr)
            return r.stdout
        self.assertIn("maybe frdm_mcxn947/mcxn947/cpu0", cli("B3.1"))       # an MCU-Link: boards.yaml's NXP boards
        out = cli("B3.1", "frdm_mcxn947/mcxn947/cpu0", "--probe-id", "3ZQ1J4ZBMTNKS", "--no-map")
        self.addCleanup(cli, "B3.1", "", "--probe-id", "", "--map")
        self.assertIn("B3.1: frdm_mcxn947/mcxn947/cpu0", out)
        self.assertIn("probe 3ZQ1J4ZBMTNKS", out)
        self.assertIn("[not in the map]", out)

    def test_look(self):
        st = ok(self, self.rack, "bay_status", bay="B3.2")
        self.assertEqual([p["slot"] for p in st["ports"]], ["B3.1", "B3.2", "B3.3", "B3.4"])
        self.assertEqual(ok(self, self.rack, "access_show", bay="B3")["you"], "127.0.0.1")
        probed = ok(self, self.rack, "list_bays", probe=True)
        self.assertEqual([b["id"] for b in probed], ["B3.1", "B3.2", "B3.3", "B3.4"])
        self.assertIn("on", probed[0]["power"])

    def test_camera(self):
        r = call(self.rack, "camera_snapshot", bay="B3.2", light="off")
        self.assertFalse(r["isError"], r["content"])
        image, about = r["content"]
        self.assertEqual((image["type"], image["mimeType"]), ("image", "image/jpeg"))
        self.assertEqual(base64.b64decode(image["data"])[:2], b"\xff\xd8")
        self.assertEqual(json.loads(about["text"])["bay"], "B3")         # the bay's camera, for any of its boards

    def test_wire_needs_the_leases_of_the_pins_moved(self):
        self.leased("B3.2")
        self.assertIn("B3.3: take its lease first",
                      fails(self, self.rack, "wire", bay="B3", buses={"A": ["2:P1", "3:P2"]}))
        self.leased("B3.3")
        w = ok(self, self.rack, "wire", bay="B3", buses={"A": ["2:P1", "3:P2"]}, names={"A": "UART"})
        self.addCleanup(call, self.rack, "wire", bay="B3", open_all=True)
        self.assertEqual(w["buses"]["A"], {"carries": "UART", "pins": ["B3.2:P1", "B3.3:P2"]})
        ok(self, self.rack, "label", bay="B3", pins={"2:P1": "TX"})
        self.addCleanup(call, self.rack, "label", bay="B3", pins={"2:P1": ""})
        self.assertEqual(ok(self, self.rack, "wire", bay="B3")["buses"]["A"]["pins"], ["B3.2:P1 (TX)", "B3.3:P2"])

    @unittest.skipUnless(shutil.which("node"), "capture runs on Node 22")
    def test_capture(self):
        deadline = time.monotonic() + 15
        while not bayctl.api(self.rack.node("B3"), "/api/analyzer")["present"]:
            self.assertLess(time.monotonic(), deadline, "no analyzer on the simulated node")
            time.sleep(0.2)
        r = ok(self, self.rack, "capture", bay="B3", channels=["A"], duration="5ms",
               decoders=["uart:rx=A,baud=115200"])
        self.assertEqual((r["rate"], r["samples"]), (10_000_000, 50_000))
        self.assertEqual(bytes(r["rows"][0]["values"]), b"Hello from B3.2\r\n")
        self.assertTrue(Path(r["files"]["decoded"]).exists())
        self.assertIn("take its lease first", fails(self, self.rack, "capture", bay="B3", reset_bay="B3.2"))


# ------------------------------------------------------------------------- consoles

class Console(unittest.TestCase):
    """A one-board bay's console: its AUX UART (a local server standing in for the node's port 4000), or a USB
    serial port on this host (a pseudo-terminal)."""

    @classmethod
    def setUpClass(cls):
        cls.proc, cls.port = start_node()
        cls.srv = socket.socket()
        cls.srv.bind(("127.0.0.1", 0))
        cls.srv.listen(4)
        threading.Thread(target=cls.serve, daemon=True).start()
        cls.lab = lab_file({"bays": {"A1": {"host": "127.0.0.1", "http_port": cls.port,
                                            "aux_port": cls.srv.getsockname()[1], "console": "aux"}}})
        cls.rack = bayctl_mcp.Rack(cls.lab)

    @classmethod
    def serve(cls):
        """A board on the AUX UART: a coloured banner on connect, then its shell echoes lines in capitals."""
        while True:
            try:
                conn, _ = cls.srv.accept()
            except OSError:
                return
            with conn:
                conn.sendall(b"\x1b[1;32m*** Booting Zephyr OS ***\x1b[0m\r\nuart:~$ ")
                try:
                    while data := conn.recv(1024):
                        conn.sendall(data.upper() + b"uart:~$ ")
                except OSError:
                    pass

    @classmethod
    def tearDownClass(cls):
        cls.srv.close()
        cls.proc.terminate()
        cls.proc.wait(5)

    def test_read(self):
        r = ok(self, self.rack, "console", bay="A1", seconds=5, until=r"uart:~\$ $")
        self.assertTrue(r["matched"])
        self.assertEqual(r["output"], "*** Booting Zephyr OS ***\nuart:~$ ")         # colours dropped
        self.assertLess(r["seconds"], 5)

    def test_send(self):
        self.assertIn("take its lease first", fails(self, self.rack, "console", bay="A1", send="kernel version"))
        ok(self, self.rack, "lease", bay="A1", duration="5m")
        self.addCleanup(call, self.rack, "release", bay="A1")
        r = ok(self, self.rack, "console", bay="A1", send="kernel version", until="KERNEL VERSION")
        self.assertTrue(r["matched"])
        self.assertIn("KERNEL VERSION", r["output"])
        self.assertFalse(ok(self, self.rack, "console", bay="A1", seconds=0.5, until="never", reset=True)["matched"])
        with mock.patch.object(bayctl_mcp.sys, "platform", "darwin"):
            self.assertIn("needs Linux", fails(self, self.rack, "prepare", bay="A1"))

    def test_suggestions_for_a_probe(self):
        s = ok(self, self.rack, "suggest_targets", bay="A1")              # the simulated DUT: an ST-LINK V2-1
        self.assertIn("nucleo_g474re", [t["board"] for t in s["suggestions"]])
        self.assertIn("several targets", s["note"])

    @unittest.skipUnless(hasattr(os, "openpty"), "a pseudo-terminal stands in for the board's USB serial port")
    def test_usb_serial(self):
        master, slave = os.openpty()
        self.addCleanup(os.close, master)
        self.addCleanup(os.close, slave)
        lab = lab_file({"bays": {"A1": {"host": "127.0.0.1", "http_port": self.port, "console": "usb",
                                        "serial": os.ttyname(slave)}}})
        rack = bayctl_mcp.Rack(lab)
        threading.Timer(0.3, os.write, (master, b"\x1b[33mhello\x1b[0m from the board\r\n")).start()
        r = ok(self, rack, "console", bay="A1", seconds=5, until="board")
        self.assertEqual((r["console"], r["output"], r["matched"]), (os.ttyname(slave), "hello from the board\n", True))
        gone = bayctl_mcp.Rack(lab_file({"bays": {"A1": {"host": "127.0.0.1", "http_port": self.port,
                                                         "console": "usb", "serial": "/dev/serial/by-id/nothing"}}}))
        self.assertIn("attach the board to this host first", fails(self, gone, "console", bay="A1"))


if __name__ == "__main__":
    unittest.main()
