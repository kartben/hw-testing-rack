"""Options of the rack's labgrid tests: the board, the build to flash, what it prints.

    pytest --lg-env rack-env.yaml tools/labgrid_tests --bay A2.1 --build-dir build/hello --expect "hello 42"

rack-env.yaml: `bayctl export labgrid`'s environment (with --remote: the place acquired first).  --expect: a
line only the new image prints (a CONFIG_BOOT_BANNER_STRING of its own): the old image can print again before
the flash replaces it, and a probe keeps what it printed while the port was closed.
"""

import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))     # tools/: a remote environment's imports


def pytest_addoption(parser):
    rack = parser.getgroup("rack")
    rack.addoption("--bay", help="the board: A1.6, A2.1, ...")
    rack.addoption("--build-dir", help="the Zephyr build directory to flash")
    rack.addoption("--expect", help="a regular expression only the new image prints")


@pytest.fixture(scope="session")
def bay(pytestconfig):
    """The labgrid target of --bay; the other boards of the environment are left alone (labgrid's `env`
    fixture would set up every target: with --remote, every place acquired)."""
    from labgrid.pytestplugin.hooks import LABGRID_ENV_KEY
    env = pytestconfig.stash[LABGRID_ENV_KEY]
    if not env:
        raise pytest.UsageError("--lg-env: the environment `bayctl export labgrid` writes")
    name = pytestconfig.getoption("--bay")
    if not name:
        raise pytest.UsageError("--bay: the board to test (A2.1)")
    target = env.get_target(f"bay-{name.lower().replace('.', '-')}")
    if target is None:
        raise pytest.UsageError(f"--bay {name}: not in {env.config_file}")
    return target


@pytest.fixture(scope="session")
def expect(pytestconfig):
    pattern = pytestconfig.getoption("--expect")
    if not pattern:
        raise pytest.UsageError("--expect: a line only the new image prints (CONFIG_BOOT_BANNER_STRING)")
    return pattern


@pytest.fixture(scope="session")
def build_dir(pytestconfig):
    path = pytestconfig.getoption("--build-dir")
    if not path:
        raise pytest.UsageError("--build-dir: the Zephyr build to flash")
    return path
