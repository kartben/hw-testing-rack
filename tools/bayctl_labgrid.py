"""labgrid drivers for the rack's boards: the environments `bayctl export labgrid` writes import this file.

WestFlashDriver flashes a Zephyr build directory with `bayctl flash <bay> <build dir>`: the board powered and
attached to the host that runs it (again if its USB/IP session ended since), then `west flash` through the
board's own runner and probe, picked as twister picks them.  With a `host` (the environment of a coordinator's
client, `export labgrid --remote`), the build is copied to that host over SSH and flashed there.
"""

from __future__ import annotations

import io
import shlex
import subprocess
import tarfile
from pathlib import Path

import attr
import yaml
from labgrid.driver.common import Driver
from labgrid.factory import target_factory
from labgrid.protocol import BootstrapProtocol
from labgrid.step import step
from labgrid.util.helper import processwrapper
from labgrid.util.ssh import sshmanager

# in each zephyr/ folder, besides the zephyr.* images and the files runners.yaml names
FLASH_FILES = ("runners.yaml", ".config", "edt.pickle")


def build_files(build: Path) -> list[Path]:
    """What `west flash --no-rebuild` reads in a build directory, its sysbuild domains' included: the CMake
    caches, domains.yaml, and in each zephyr/ folder runners.yaml, .config, edt.pickle, the zephyr.* files and
    the files runners.yaml names."""
    build = Path(build)
    dirs, files = [build], [build / "CMakeCache.txt", build / "domains.yaml"]
    if files[1].is_file():
        doc = yaml.safe_load(files[1].read_text(encoding="utf-8")) or {}
        root = Path(doc.get("build_dir") or build)
        for d in doc.get("domains") or []:
            try:
                dirs.append(build / Path(d["build_dir"]).relative_to(root))
            except ValueError:
                raise ValueError(f"{build}: domain {d.get('name')} is built outside it, in {d['build_dir']}")
    for d in dirs:
        files.append(d / "CMakeCache.txt")
        z = d / "zephyr"
        if not (z / "runners.yaml").is_file():
            continue
        config = (yaml.safe_load((z / "runners.yaml").read_text(encoding="utf-8")) or {}).get("config") or {}
        files += [z / v for k, v in config.items() if k.endswith("_file") and isinstance(v, str)]
        files += [f for f in sorted(z.iterdir()) if f.name in FLASH_FILES or f.name.startswith("zephyr.")]
    return [f for f in dict.fromkeys(files) if f.is_file()]


def pack_build(build: Path) -> bytes:
    """build_files() as a .tar.gz, under build/."""
    build, out = Path(build), io.BytesIO()
    with tarfile.open(fileobj=out, mode="w:gz") as tar:
        for f in build_files(build):
            tar.add(f, arcname=f"build/{f.relative_to(build).as_posix()}")
    return out.getvalue()


@attr.s(eq=False)
class WestFlashDriver(Driver, BootstrapProtocol):
    """`<command> <build dir>`: bayctl flash, here or on `host`.

    Args:
        command (str): `bayctl flash <bay>` and its options, as the host that attaches the boards runs it
        host (str): that host's SSH name, when it is not this one: the build is copied there ("": this host)
        image (str): the `images:` key of the build directory flash() takes when given none
        attempts (int): how many tries: an ended USB/IP session fails a flash
    """
    bindings: dict = {}
    command = attr.ib(validator=attr.validators.instance_of(str))
    host = attr.ib(default="", validator=attr.validators.instance_of(str))
    image = attr.ib(default=None, validator=attr.validators.optional(attr.validators.instance_of(str)))
    attempts = attr.ib(default=1, validator=attr.validators.instance_of(int))

    def _tries(self, run) -> None:
        for attempt in range(1, max(self.attempts, 1) + 1):
            try:
                run()
                return
            except subprocess.CalledProcessError as e:
                if attempt >= self.attempts:
                    raise
                self.logger.warning("flash try %d of %d failed (exit %d): again", attempt, self.attempts,
                                    e.returncode)

    def _ssh(self, command: str, stdin: bytes | None = None) -> list[str]:
        """A shell command on `host`, through labgrid's SSH connection to it; its output logged as it comes."""
        prefix = sshmanager.get(self.host).get_prefix()
        proc = subprocess.Popen([*prefix, command], stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                stdin=subprocess.DEVNULL if stdin is None else subprocess.PIPE)
        if stdin is not None:
            proc.stdin.write(stdin)
            proc.stdin.close()
        lines = []
        for raw in proc.stdout:
            lines.append(raw.decode(errors="replace").rstrip())
            self.logger.info("%s", lines[-1])
        if proc.wait():
            raise subprocess.CalledProcessError(proc.returncode, command, "\n".join(lines))
        return lines

    @Driver.check_active
    @step(args=["build_dir"])
    def flash(self, build_dir: str | None = None) -> None:
        if build_dir is None:
            if not self.image:
                raise ValueError("WestFlashDriver: no build directory: flash(build_dir), or `image:` naming one "
                                 "of the environment's images")
            build_dir = self.target.env.config.get_image_path(self.image)
        if not self.host:
            cmd = [*shlex.split(self.command), str(build_dir)]
            self._tries(lambda: processwrapper.check_output(cmd, print_on_silent_log=True))
            return
        remote = self._ssh('d=$(mktemp -d /tmp/labgrid-flash-XXXXXX) && tar -xzf - -C "$d" && echo "$d"',
                           pack_build(Path(build_dir)))[-1]
        try:
            cmd = shlex.join([*shlex.split(self.command), f"{remote}/build", "--copy"])
            self._tries(lambda: self._ssh(cmd))
        finally:
            self._ssh(f"rm -rf {shlex.quote(remote)}")

    @Driver.check_active
    def load(self, filename: str | None = None) -> None:
        """BootstrapProtocol: `filename` is the build directory."""
        self.flash(filename)


if "WestFlashDriver" not in target_factory.drivers:     # each Environment runs this file again
    target_factory.reg_driver(WestFlashDriver)
