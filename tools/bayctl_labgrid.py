"""labgrid drivers for the rack's boards: the environment `bayctl export labgrid` writes imports this file.

WestFlashDriver flashes a Zephyr build directory with `west flash` through the board's own probe, picked as
twister picks it from `bayctl hwmap`'s map.  Its `prepare` command (`bayctl prepare <bay>`) runs first: the
board powered and its USB attached to this host, again if its USB/IP session ended since.
"""

from __future__ import annotations

import shlex
import subprocess

import attr
from labgrid.driver.common import Driver
from labgrid.factory import target_factory
from labgrid.protocol import BootstrapProtocol
from labgrid.step import step
from labgrid.util.helper import processwrapper


@attr.s(eq=False)
class WestFlashDriver(Driver, BootstrapProtocol):
    """`west flash --no-rebuild -d <build dir> <args>`, after `prepare`.

    Args:
        args (list): the runner and probe arguments (bayctl's west_flash_args)
        west (str): the west command; it finds the workspace from the current directory or ZEPHYR_BASE
        prepare (str): a command run before each try ("": none)
        image (str): the `images:` key of the build directory flash() takes when given none
        attempts (int): how many tries: an ended USB/IP session fails a flash
    """
    bindings: dict = {}
    args = attr.ib(factory=list, validator=attr.validators.instance_of(list))
    west = attr.ib(default="west", validator=attr.validators.instance_of(str))
    prepare = attr.ib(default="", validator=attr.validators.instance_of(str))
    image = attr.ib(default=None, validator=attr.validators.optional(attr.validators.instance_of(str)))
    attempts = attr.ib(default=1, validator=attr.validators.instance_of(int))

    def command(self, build_dir: str) -> list[str]:
        return [*shlex.split(self.west), "flash", "--no-rebuild", "-d", str(build_dir), *map(str, self.args)]

    @Driver.check_active
    @step(args=["build_dir"])
    def flash(self, build_dir: str | None = None) -> None:
        if build_dir is None:
            if not self.image:
                raise ValueError("WestFlashDriver: no build directory: flash(build_dir), or `image:` naming one "
                                 "of the environment's images")
            build_dir = self.target.env.config.get_image_path(self.image)
        for attempt in range(1, max(self.attempts, 1) + 1):
            try:
                if self.prepare:
                    processwrapper.check_output(shlex.split(self.prepare), print_on_silent_log=True)
                processwrapper.check_output(self.command(build_dir), print_on_silent_log=True)
                return
            except subprocess.CalledProcessError as e:
                if attempt >= self.attempts:
                    raise
                self.logger.warning("flash try %d of %d failed (exit %d): again", attempt, self.attempts,
                                    e.returncode)

    @Driver.check_active
    def load(self, filename: str | None = None) -> None:
        """BootstrapProtocol: `filename` is the build directory."""
        self.flash(filename)


if "WestFlashDriver" not in target_factory.drivers:     # each Environment runs this file again
    target_factory.reg_driver(WestFlashDriver)
