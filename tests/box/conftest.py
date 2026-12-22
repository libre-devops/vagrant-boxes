"""The box under test, from its box.yml and versions.yml. scripts/test.sh passes --box and --hosts."""

from pathlib import Path

import pytest
import yaml

ROOT = Path(__file__).resolve().parents[2]


def pytest_addoption(parser):
    parser.addoption("--box", required=True, help="the box's name under boxes/")


@pytest.fixture(scope="session")
def box(request):
    return yaml.safe_load((ROOT / "boxes" / request.config.getoption("--box") / "box.yml").read_text())


@pytest.fixture(scope="session")
def pins():
    return yaml.safe_load((ROOT / "versions.yml").read_text())


@pytest.fixture(scope="module", autouse=True)
def booted(host):
    """cloud-init sets a VM up on its first boot, so nothing is checked before it has finished."""
    result = host.run("cloud-init status --wait --long")
    assert result.rc == 0, result.stdout
