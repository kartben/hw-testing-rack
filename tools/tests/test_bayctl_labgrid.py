"""Tests for tools/bayctl_labgrid.py: the environments `bayctl export labgrid` writes, as labgrid loads them.

    python -m unittest discover -s tools/tests -v

Skipped where labgrid is not installed (pip install labgrid).  No rack, no west and no SSH: the commands the
drivers run are recorded, not run.
"""

from __future__ import annotations

import importlib.util
import io
import json
import os
import subprocess
import sys
import tarfile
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


def lab_bays() -> dict[str, bayctl.Bay]:
    tmp = Path(tempfile.mkdtemp())
    lab = tmp / "lab.yaml"
    lab.write_text(json.dumps({"bays": {
        "A1": {"platform": "nucleo_g474re", "console": "aux", "id": "003A00283133510837363734"},
        "A2.1": {"platform": "frdm_mcxn947/mcxn947/cpu0", "runner": "linkserver", "id": "3ZQ1J4ZBMTNKS",
                 "serial": "/dev/serial/by-id/usb-NXP_MCU-LINK-if01"}}}))
    with mock.patch.dict(os.environ, {"BAYCTL_HUB": "none"}):
        return bayctl.load_bays(lab_yaml=lab, live=False)


def environment(doc: dict):
    from labgrid import Environment
    env = Path(tempfile.mkdtemp()) / "env.yaml"
    env.write_text(yaml.safe_dump(doc))
    return Environment(str(env))


@unittest.skipUnless(HAVE_LABGRID, "labgrid is not installed")
class WestFlash(unittest.TestCase):
    def setUp(self):
        from labgrid.util.helper import processwrapper
        doc, _ = bayctl.export_labgrid(lab_bays(), "python3 /rack/tools/bayctl.py", "/ws/.venv/bin/west")
        self.env = environment(doc)
        self.run_ = mock.patch.object(processwrapper, "check_output", return_value=b"").start()
        self.addCleanup(mock.patch.stopall)

    def test_flash(self):
        t = self.env.get_target("bay-a2-1")
        t.get_driver("WestFlashDriver").flash("/build/hello")
        self.assertEqual(self.run_.call_args.args[0], ["python3", "/rack/tools/bayctl.py", "flash", "A2.1",
                                                       "--west", "/ws/.venv/bin/west", "/build/hello"])
        self.assertEqual(type(t.get_driver("ConsoleProtocol", activate=False)).__name__, "SerialDriver")

    def test_bootstrap_and_retry(self):
        flasher = self.env.get_target("bay-a1").get_driver("BootstrapProtocol")
        self.assertEqual(type(flasher).__name__, "WestFlashDriver")
        flasher.attempts = 2
        self.run_.side_effect = [subprocess.CalledProcessError(1, "bayctl"), b""]     # the first try fails
        flasher.load("/build/hello")
        self.assertEqual(self.run_.call_count, 2)
        self.run_.side_effect = subprocess.CalledProcessError(1, "bayctl")
        with self.assertRaises(subprocess.CalledProcessError):         # out of tries
            flasher.flash("/build/hello")

    def test_power(self):
        power = self.env.get_target("bay-a1").get_driver("PowerProtocol")
        power.cycle()
        self.assertEqual(self.run_.call_args.args[0][-3:], ["prepare", "A1", "--power-cycle"])


def fake_build(root: Path, sysbuild: bool = False) -> Path:
    """A build directory as west leaves it, with files `west flash` does not read."""
    build = root / "build"
    dirs = [build / "hello", build / "mcuboot"] if sysbuild else [build]
    for d in dirs:
        (d / "zephyr/CMakeFiles").mkdir(parents=True)
        (d / "CMakeCache.txt").write_text(f"CMAKE_CACHEFILE_DIR:INTERNAL={d}\n")
        (d / "zephyr/runners.yaml").write_text(yaml.safe_dump({"config": {"elf_file": "zephyr.elf",
                                                                          "hex_file": "merged.hex"}}))
        for f in ("zephyr.elf", "zephyr.hex", "merged.hex", ".config", "edt.pickle", "libzephyr.a",
                  "CMakeFiles/obj.o"):
            (d / "zephyr" / f).write_text("x")
    if sysbuild:
        (build / "CMakeCache.txt").write_text(f"CMAKE_CACHEFILE_DIR:INTERNAL={build}\n")
        (build / "domains.yaml").write_text(yaml.safe_dump({
            "default": "hello", "build_dir": str(build),
            "domains": [{"name": n, "build_dir": str(build / n)} for n in ("hello", "mcuboot")]}))
    return build


@unittest.skipUnless(HAVE_LABGRID, "labgrid is not installed")
class RemoteFlash(unittest.TestCase):
    def test_build_files(self):
        import bayctl_labgrid
        with tempfile.TemporaryDirectory() as tmp:
            build = fake_build(Path(tmp))
            names = {f.relative_to(build).as_posix() for f in bayctl_labgrid.build_files(build)}
            self.assertEqual(names, {"CMakeCache.txt", "zephyr/runners.yaml", "zephyr/.config", "zephyr/edt.pickle",
                                     "zephyr/zephyr.elf", "zephyr/zephyr.hex", "zephyr/merged.hex"})
            build = fake_build(Path(tmp) / "sb", sysbuild=True)       # each domain's, and domains.yaml
            names = {f.relative_to(build).as_posix() for f in bayctl_labgrid.build_files(build)}
            self.assertIn("domains.yaml", names)
            self.assertIn("mcuboot/zephyr/zephyr.hex", names)
            self.assertIn("hello/CMakeCache.txt", names)
            self.assertNotIn("hello/zephyr/libzephyr.a", names)

    def test_flash_on_host(self):
        doc, _ = bayctl.export_labgrid(lab_bays(), "/usr/bin/python3 /srv/rack/tools/bayctl.py", remote="zephyrbox")
        flash = {**doc["targets"]["bay-a2-1"]["drivers"]["WestFlashDriver"], "attempts": 2}
        doc["targets"] = {"bay-a2-1": {"resources": {}, "drivers": {"WestFlashDriver": flash}}}   # no coordinator
        sys.path.insert(0, str(TOOLS))                                 # where the clients import it from
        flasher = environment(doc).get_target("bay-a2-1").get_driver("WestFlashDriver")
        runs = []

        def ssh(command, stdin=None):
            runs.append((command, stdin))
            if stdin is not None:
                return ["/tmp/labgrid-flash-ab12"]
            if "flash A2.1" in command and len(runs) == 2:
                raise subprocess.CalledProcessError(1, command)    # the first try fails: again
            return []

        with tempfile.TemporaryDirectory() as tmp, mock.patch.object(type(flasher), "_ssh", side_effect=ssh):
            flasher.flash(str(fake_build(Path(tmp))))
        copy, *flashes, remove = runs
        self.assertIn("tar -xzf - -C", copy[0])                        # the build, as a tar on its stdin
        names = tarfile.open(fileobj=io.BytesIO(copy[1])).getnames()
        self.assertIn("build/zephyr/zephyr.hex", names)
        self.assertNotIn("build/zephyr/libzephyr.a", names)
        self.assertEqual(flashes, 2 * [("/usr/bin/python3 /srv/rack/tools/bayctl.py flash A2.1 "
                                        "/tmp/labgrid-flash-ab12/build --copy", None)])
        self.assertEqual(remove, ("rm -rf /tmp/labgrid-flash-ab12", None))   # the copy removed after

if __name__ == "__main__":
    unittest.main()
