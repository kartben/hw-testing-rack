"""Tests for tools/bayctl_labgrid.py: the environment `bayctl export labgrid` writes, as labgrid loads it.

    python -m unittest discover -s tools/tests -v

Skipped where labgrid is not installed (pip install labgrid).  No rack and no west: the commands the
drivers run are recorded, not run.
"""

from __future__ import annotations

import importlib.util
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

HERE = Path(__file__).resolve().parent
TOOLS = HERE.parent
sys.path.insert(0, str(TOOLS))

import yaml  # noqa: E402

import bayctl  # noqa: E402

HAVE_LABGRID = importlib.util.find_spec("labgrid") is not None


@unittest.skipUnless(HAVE_LABGRID, "labgrid is not installed")
class WestFlash(unittest.TestCase):
    def setUp(self):
        from labgrid import Environment
        from labgrid.util.helper import processwrapper

        tmp = Path(tempfile.mkdtemp())
        lab = tmp / "lab.yaml"
        lab.write_text(json.dumps({"bays": {
            "A1": {"platform": "nucleo_g474re", "console": "aux", "id": "003A00283133510837363734"},
            "A2.1": {"platform": "frdm_mcxn947/mcxn947/cpu0", "runner": "linkserver", "id": "3ZQ1J4ZBMTNKS",
                     "serial": "/dev/serial/by-id/usb-NXP_MCU-LINK-if01"}}}))
        with mock.patch.dict(os.environ, {"BAYCTL_HUB": "none"}):
            bays = bayctl.load_bays(lab_yaml=lab, live=False)
        doc, _ = bayctl.export_labgrid(bays, "python3", str(TOOLS / "bayctl.py"), lab, west="/ws/.venv/bin/west")
        env = tmp / "env.yaml"
        env.write_text(yaml.safe_dump(doc))
        self.env = Environment(str(env))
        self.run_ = mock.patch.object(processwrapper, "check_output", return_value=b"").start()
        self.addCleanup(mock.patch.stopall)

    def test_flash(self):
        t = self.env.get_target("bay-a2-1")
        t.get_driver("WestFlashDriver").flash("/build/hello")
        prepare, west = (c.args[0] for c in self.run_.call_args_list)
        self.assertEqual(prepare[-2:], ["prepare", "A2.1"])            # powered and attached first
        self.assertEqual(west, ["/ws/.venv/bin/west", "flash", "--no-rebuild", "-d", "/build/hello",
                                "--runner", "linkserver", "--probe=3ZQ1J4ZBMTNKS"])
        self.assertEqual(type(t.get_driver("ConsoleProtocol", activate=False)).__name__, "SerialDriver")

    def test_bootstrap_and_retry(self):
        t = self.env.get_target("bay-a1")
        flasher = t.get_driver("BootstrapProtocol")
        self.assertEqual(type(flasher).__name__, "WestFlashDriver")
        flasher.attempts = 2
        self.run_.side_effect = [b"", subprocess.CalledProcessError(1, "west"), b"", b""]   # the first west fails
        flasher.load("/build/hello")
        wests = [c.args[0] for c in self.run_.call_args_list if c.args[0][1:2] == ["flash"]]
        self.assertEqual(len(wests), 2)
        self.assertEqual(wests[0][-4:], ["--runner", "stm32cubeprogrammer", "--dev-id", "003A00283133510837363734"])
        self.run_.side_effect = subprocess.CalledProcessError(1, "west")
        with self.assertRaises(subprocess.CalledProcessError):         # out of tries
            flasher.flash("/build/hello")

    def test_power(self):
        power = self.env.get_target("bay-a1").get_driver("PowerProtocol")
        power.cycle()
        self.assertEqual(self.run_.call_args.args[0][-3:], ["prepare", "A1", "--power-cycle"])


if __name__ == "__main__":
    unittest.main()
