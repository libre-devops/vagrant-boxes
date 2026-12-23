"""Unit tests of scripts/boxes.py: definitions, rendering, packing and the catalogue. No network, no VM."""

import argparse
import hashlib
import json
import tarfile
import xml.etree.ElementTree as ET
from pathlib import Path

import pytest

import boxes

LINUX = {
    "name": "test-linux",
    "box": "libre-devops/test-linux",
    "version": "1.2.3",
    "description": "A box & a test",
    "family": "linux",
    "image": "rhel-9",
    "providers": ["hyperv", "libvirt"],
    "memory": 4096,
    "cpus": 2,
    "disk_gb": 64,
    "volumes": {"home": "20g"},
    "publish": True,
}
WINDOWS = {key: value for key, value in LINUX.items() if key not in ("image", "volumes")} | {
    "name": "test-windows",
    "box": "libre-devops/test-windows",
    "family": "windows",
    "providers": ["hyperv"],
    "edition": "Windows 11 Pro",
    "setup_key": "AAAAA-BBBBB-CCCCC-DDDDD-EEEEE",
    "publish": False,
}
SERVER = WINDOWS | {"edition": "Windows Server 2025 <Test>", "setup_key": ""}


@pytest.fixture
def linux(tmp_path, monkeypatch):
    monkeypatch.setattr(boxes, "OUTPUT", tmp_path)
    return boxes.Box("test-linux", dict(LINUX))


def windows():
    return boxes.Box("test-windows", dict(WINDOWS))


@pytest.mark.parametrize("name", boxes.box_names())
def test_every_box_is_valid(name):
    assert boxes.Box.load(name).problems() == []


def test_an_unknown_box_names_the_known_ones():
    with pytest.raises(boxes.Failure, match="el9"):
        boxes.Box.load("nope")


@pytest.mark.parametrize(
    ("change", "problem"),
    [
        ({"name": "other"}, "folder's name"),
        ({"box": "someone/test-linux"}, "must be libre-devops/test-linux"),
        ({"version": "1.0"}, "MAJOR.MINOR.PATCH"),
        ({"providers": []}, "providers for linux"),
        ({"providers": ["virtualbox"]}, "providers for linux"),
        ({"family": "macos"}, "family must be"),
        ({"colour": "blue"}, "colour is not a known setting"),
        ({"publish": "yes"}, "publish must be true or false"),
    ],
)
def test_a_wrong_definition_is_refused(change, problem):
    found = boxes.Box("test-linux", LINUX | change).problems()
    assert any(problem in item for item in found), found


def test_a_missing_setting_is_refused():
    spec = {key: value for key, value in LINUX.items() if key != "volumes"}
    assert boxes.Box("test-linux", spec).problems() == ["volumes is missing"]


def test_windows_needs_no_golden_image():
    assert windows().problems() == []


def test_a_windows_box_cannot_be_published():
    found = boxes.Box("test-windows", WINDOWS | {"publish": True}).problems()
    assert any("licence" in item for item in found), found


def test_a_setup_key_that_is_not_one_is_refused():
    found = boxes.Box("test-windows", WINDOWS | {"setup_key": "secret"}).problems()
    assert any("setup_key" in item for item in found), found


@pytest.mark.parametrize("spec", [WINDOWS, SERVER])
def test_windows_is_installed_with_the_boxs_edition_and_no_questions(spec):
    ns = {"u": "urn:schemas-microsoft-com:unattend"}
    server = spec is SERVER
    root = ET.fromstring(boxes.answers(boxes.Box("test-windows", spec), "build-vm").encode())
    assert root.findtext(".//u:MetaData/u:Value", namespaces=ns) == spec["edition"]
    assert root.findtext(".//u:ComputerName", namespaces=ns) == "build-vm"
    # An evaluation edition refuses a key, and only Windows 11 looks for a TPM.
    assert root.findtext(".//u:ProductKey/u:Key", namespaces=ns) == (None if server else spec["setup_key"])
    assert (root.find(".//u:RunSynchronous", ns) is None) is server
    assert (root.find(".//u:AdministratorPassword", ns) is not None) is server


@pytest.mark.parametrize(("make", "template"), [("linux", "MicrosoftUEFICertificateAuthority"), ("windows", "MicrosoftWindows")])
def test_the_hyperv_vm_is_what_vagrant_reads(make, template, tmp_path):
    """The elements Vagrant 2.4's New-VagrantVMXML reads, each with the attribute it needs."""
    box = boxes.Box("test-linux", dict(LINUX)) if make == "linux" else windows()
    boxes.write_metadata(box, "hyperv", tmp_path)
    root = ET.parse(tmp_path / "Virtual Machines" / f"{box.name}.xml").getroot()

    def text(path):
        element = root.find(path)
        assert element is not None, path
        assert element.attrib, f"{path} needs an attribute, or PowerShell reads it as a string"
        return element.text

    assert text("properties/subtype") == "1"
    assert text("properties/name") == box.name
    assert text("settings/processors/count") == "2"
    assert text("settings/memory/bank/size") == "4096"
    assert text("settings/memory/bank/dynamic_memory_enabled") == "False"
    assert text("boot/device0") == "HardDrive"
    assert text("secure_boot_enabled") == "True"
    assert text("secure_boot_template") == template
    # A SCSI controller is one whose parent has a channel GUID; the disk hangs off controller 0.
    assert text("scsi/ChannelInstanceGuid")
    assert text("scsi/controller0/drive0/type") == "VHD"
    assert text("scsi/controller0/drive0/pathname") == f"{box.name}.vhdx"
    assert (tmp_path / "Virtual Hard Disks").is_dir()


def test_libvirt_metadata_gives_the_disk_size(tmp_path):
    boxes.write_metadata(boxes.Box("test-linux", dict(LINUX)), "libvirt", tmp_path)
    assert json.loads((tmp_path / "metadata.json").read_text()) == {
        "provider": "libvirt",
        "architecture": "amd64",
        "format": "qcow2",
        "virtual_size": 64,
    }
    assert not (tmp_path / "Virtual Machines").exists()


def test_the_vagrantfile_has_every_value_filled_in(tmp_path):
    for box in (boxes.Box("test-linux", dict(LINUX)), windows()):
        boxes.write_metadata(box, "hyperv", tmp_path)
        text = (tmp_path / "Vagrantfile").read_text()
        assert "${" not in text
        assert "hyperv.memory = 4096" in text


def test_packing_the_same_contents_gives_the_same_box(tmp_path):
    folder = tmp_path / "box"
    folder.mkdir()
    (folder / "b.txt").write_text("b")
    (folder / "a.txt").write_text("a")
    boxes.pack(folder, tmp_path / "one.box")
    (folder / "a.txt").touch()
    boxes.pack(folder, tmp_path / "two.box")
    assert boxes.sha256(tmp_path / "one.box") == boxes.sha256(tmp_path / "two.box")
    with tarfile.open(tmp_path / "one.box") as archive:
        assert archive.getnames() == ["a.txt", "b.txt"]


def pack_empty(box):
    for provider in box.providers:
        file = box.box_file(provider)
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_bytes(provider.encode())
        file.with_suffix(".box.sha256").write_text(f"{hashlib.sha256(provider.encode()).hexdigest()}  {file.name}\n")


def test_the_catalogue_lists_each_provider(linux):
    pack_empty(linux)
    result = boxes.catalogue(linux, "https://example.com/boxes/")
    assert result["name"] == "libre-devops/test-linux"
    (version,) = result["versions"]
    assert version["version"] == "1.2.3"
    assert [provider["name"] for provider in version["providers"]] == ["hyperv", "libvirt"]
    hyperv = version["providers"][0]
    assert hyperv["url"] == "https://example.com/boxes/test-linux-1.2.3-hyperv-amd64.box"
    assert hyperv["checksum"] == hashlib.sha256(b"hyperv").hexdigest()
    assert hyperv["default_architecture"] is True


def test_the_catalogue_needs_packed_boxes(linux):
    with pytest.raises(boxes.Failure, match="is not packed"):
        boxes.catalogue(linux, "https://example.com")


def catalogue_of(version, name="test-linux", description="A box"):
    return {"name": f"libre-devops/{name}", "description": description, "versions": [{"version": version, "providers": []}]}


def test_every_release_is_in_the_catalogue_newest_first():
    merged = boxes.merge([catalogue_of("1.9.0"), catalogue_of("1.10.0", description="Newer"), catalogue_of("1.0.0", "other")])
    assert merged.keys() == {"libre-devops/test-linux", "libre-devops/other"}
    box = merged["libre-devops/test-linux"]
    assert [version["version"] for version in box["versions"]] == ["1.10.0", "1.9.0"]
    assert box["description"] == "Newer"
    assert "description" not in box["versions"][0]


def test_a_version_released_twice_is_refused():
    with pytest.raises(boxes.Failure, match="same version in two releases"):
        boxes.merge([catalogue_of("1.0.0"), catalogue_of("1.0.0")])


def write_site(folder, *catalogues):
    paths = []
    for number, one in enumerate(catalogues):
        paths.append(folder / f"in-{number}.json")
        paths[-1].write_text(json.dumps(one))
    boxes.command_site(argparse.Namespace(folder=folder / "site", catalogues=paths))
    return folder / "site"


def test_the_site_has_a_catalogue_for_each_box_and_a_page(tmp_path):
    site = write_site(tmp_path, catalogue_of("1.0.0", description="Fast & small"))
    assert json.loads((site / "test-linux.json").read_text())["versions"][0]["version"] == "1.0.0"
    page = (site / "index.html").read_text()
    assert "libre-devops/test-linux</a> 1.0.0: Fast &amp; small" in page
    assert "${" not in page


def test_the_site_can_be_empty(tmp_path):
    assert "None yet." in (write_site(tmp_path) / "index.html").read_text()


def test_only_a_box_marked_for_it_is_released(linux, monkeypatch, capsys):
    monkeypatch.setattr(boxes.Box, "load", classmethod(lambda cls, name: linux))
    boxes.command_release_tag(argparse.Namespace(box="test-linux"))
    assert capsys.readouterr().out == "test-linux-1.2.3\n"
    linux.spec["publish"] = False
    with pytest.raises(boxes.Failure, match="is not published"):
        boxes.command_release_tag(argparse.Namespace(box="test-linux"))


def golden(box, tmp_path, monkeypatch, commit):
    monkeypatch.setattr(boxes, "GOLDEN", tmp_path)
    box.golden_output.mkdir(parents=True)
    (box.golden_output / "rhel-9.qcow2").write_bytes(b"")
    (box.golden_output / "image.json").write_text(json.dumps({"source_commit": commit}))
    monkeypatch.setattr(boxes.Box, "load", classmethod(lambda cls, name: box))
    boxes.command_golden(argparse.Namespace(box="test-linux"))


def test_a_golden_image_from_the_pinned_commit_is_used(linux, tmp_path, monkeypatch, capsys):
    golden(linux, tmp_path, monkeypatch, boxes.golden_commit())
    assert capsys.readouterr().out.strip().endswith("rhel-9.qcow2")


@pytest.mark.parametrize("suffix", ["", "-dirty"])
def test_a_golden_image_from_anything_else_is_not(linux, tmp_path, monkeypatch, suffix):
    commit = boxes.golden_commit() + suffix if suffix else "0" * 40
    with pytest.raises(boxes.Failure, match="another commit"):
        golden(linux, tmp_path, monkeypatch, commit)


def test_the_golden_checksum_is_the_disks_not_the_firmwares(linux, tmp_path, monkeypatch):
    monkeypatch.setattr(boxes, "GOLDEN", tmp_path)
    linux.golden_output.mkdir(parents=True)
    (linux.golden_output / "image.sha256").write_text(f"{'a' * 64}\tefivars.fd\n{'b' * 64}\trhel-9.qcow2\n")
    assert boxes.golden_checksum(linux) == f"sha256:{'b' * 64}"


def test_each_role_is_given_what_the_box_is(linux):
    given = boxes.role_variables(linux)
    assert given["vagrant_box_linux_volumes"] == {"home": "20g"}
    assert given["vagrant_box_linux_record"] == {
        "BOX": "libre-devops/test-linux",
        "VERSION": "1.2.3",
        "PACKER_IMAGES_COMMIT": boxes.golden_commit(),
    }
    assert boxes.role_variables(windows()) == {"vagrant_box_windows_record": {"BOX": "libre-devops/test-windows", "VERSION": "1.2.3"}}


def test_a_hostname_has_no_dots():
    assert boxes.role_variables(boxes.Box("ubuntu-24.04", LINUX | {"name": "ubuntu-24.04"}))["vagrant_box_linux_hostname"] == "ubuntu-24-04"


def test_no_shell_script_is_left_unexecutable():
    scripts = [path for path in (Path(boxes.ROOT) / "scripts").glob("*.sh") if path.name != "host.sh"]
    assert scripts and all(path.stat().st_mode & 0o111 for path in scripts)
