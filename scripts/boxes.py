#!/usr/bin/env python3
"""Helpers for the Libre DevOps Vagrant boxes.

Every box is defined in boxes/<name>/box.yml, and every pinned input in versions.yml. This script is
the only reader of those files, so the justfile, the build and test scripts and CI always agree.

Usage: uv run scripts/boxes.py <command> [arguments]. Run with --help for the commands.
"""

from __future__ import annotations

import argparse
import hashlib
import html
import json
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.request
from dataclasses import dataclass
from pathlib import Path
from string import Template
from xml.sax.saxutils import escape

import yaml
from jinja2 import Environment, FileSystemLoader, StrictUndefined

ROOT = Path(__file__).resolve().parent.parent
BOXES = ROOT / "boxes"
OUTPUT = ROOT / "output"
PACKAGING = ROOT / "packaging"
VERSIONS = ROOT / "versions.yml"
GOLDEN = ROOT / ".cache" / "packer-images"

FIELDS = {"name", "box", "version", "description", "family", "providers", "memory", "cpus", "disk_gb", "publish"}
FAMILY_FIELDS = {"linux": {"image", "volumes"}, "windows": {"edition", "setup_key"}}
PROVIDERS = {"linux": {"hyperv", "libvirt"}, "windows": {"hyperv"}}
SECURE_BOOT = {"linux": "MicrosoftUEFICertificateAuthority", "windows": "MicrosoftWindows"}
SEMVER = re.compile(r"\d+\.\d+\.\d+")
SETUP_KEY = re.compile(r"([A-Z0-9]{5}-){4}[A-Z0-9]{5}")
DIGEST_REFERENCE = re.compile(r"[\w./-]+:[\w.-]+@sha256:[0-9a-f]{64}")
COMMIT = re.compile(r"[0-9a-f]{40}")
# Vagrant boxes name architectures as Go does.
ARCHITECTURE = "amd64"
REPOSITORY = "https://github.com/libre-devops/vagrant-boxes"
# GitHub refuses a release file of this size or larger.
RELEASE_FILE_LIMIT = 2 * 1024**3


class Failure(Exception):
    """A problem to report to the user without a traceback."""


def load_yaml(path: Path) -> dict:
    try:
        data = yaml.safe_load(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        raise Failure(f"{path.relative_to(ROOT)} does not exist") from None
    if not isinstance(data, dict):
        raise Failure(f"{path.relative_to(ROOT)} is not a YAML mapping")
    return data


def run(*command: str | Path, cwd: Path | None = None) -> str:
    result = subprocess.run([str(part) for part in command], cwd=cwd, capture_output=True, text=True, check=False)
    if result.returncode != 0:
        raise Failure(f"{command[0]} failed ({result.returncode}): {result.stderr.strip() or result.stdout.strip()}")
    return result.stdout


def sha256(path: Path) -> str:
    with path.open("rb") as handle:
        return hashlib.file_digest(handle, "sha256").hexdigest()


# Boxes


@dataclass
class Box:
    name: str
    spec: dict

    @classmethod
    def load(cls, name: str) -> Box:
        if not (BOXES / name / "box.yml").is_file():
            raise Failure(f"no box called {name!r} (known: {', '.join(box_names()) or 'none'})")
        return cls(name, load_yaml(BOXES / name / "box.yml"))

    def __getattr__(self, key: str) -> object:
        try:
            return self.spec[key]
        except KeyError:
            raise AttributeError(key) from None

    @property
    def output(self) -> Path:
        return OUTPUT / self.name

    @property
    def disk(self) -> Path:
        return self.output / "disk" / f"{self.name}.qcow2"

    @property
    def golden_output(self) -> Path:
        """Where packer-images leaves the golden image this box is a layer on."""
        return GOLDEN / "output" / str(self.spec["image"]) / "qemu"

    @property
    def release_tag(self) -> str:
        return f"{self.name}-{self.spec['version']}"

    def box_file(self, provider: str) -> Path:
        return self.output / f"{self.name}-{self.spec['version']}-{provider}-{ARCHITECTURE}.box"

    def problems(self) -> list[str]:
        """What is wrong with the definition, if anything."""
        found = []
        family = self.spec.get("family")
        if family not in PROVIDERS:
            return [f"family must be one of {', '.join(PROVIDERS)}"]
        wanted = FIELDS | FAMILY_FIELDS[family]
        found += [f"{key} is missing" for key in sorted(wanted - self.spec.keys())]
        found += [f"{key} is not a known setting" for key in sorted(self.spec.keys() - wanted)]
        if found:
            return found
        if self.spec["name"] != self.name:
            found.append(f"name is {self.spec['name']!r}, not its folder's name")
        if self.spec["box"] != f"libre-devops/{self.name}":
            found.append(f"box must be libre-devops/{self.name}")
        if not SEMVER.fullmatch(str(self.spec["version"])):
            found.append("version must be MAJOR.MINOR.PATCH")
        unknown = set(self.spec["providers"]) - PROVIDERS[family]
        if unknown or not self.spec["providers"]:
            found.append(f"providers for {family} must be from {', '.join(sorted(PROVIDERS[family]))}")
        if not isinstance(self.spec["publish"], bool):
            found.append("publish must be true or false")
        elif self.spec["publish"] and family == "windows":
            found.append("a Windows box cannot be published: its licence does not allow it")
        if family == "windows" and self.spec["setup_key"] and not SETUP_KEY.fullmatch(str(self.spec["setup_key"])):
            found.append("setup_key must be five groups of five, or empty")
        return found


def box_names() -> list[str]:
    return sorted(path.parent.name for path in BOXES.glob("*/box.yml"))


def versions() -> dict:
    return load_yaml(VERSIONS)


def golden_commit() -> str:
    return str(versions()["packer_images"]["commit"])


# Commands


def command_list(args: argparse.Namespace) -> None:
    for name in box_names():
        box = Box.load(name)
        if args.family and box.family != args.family:
            continue
        print(name if args.names else f"{box.box:28} {box.version:8} {', '.join(box.providers):18} {box.description}")


def command_get(args: argparse.Namespace) -> None:
    value = getattr(Box.load(args.box), args.field, None)
    if value is None:
        raise Failure(f"{args.box} has no {args.field}")
    print(value)


def command_validate(_: argparse.Namespace) -> None:
    problems = []
    pins = versions()
    if not COMMIT.fullmatch(str(pins["packer_images"]["commit"])):
        problems.append("versions.yml: packer_images.commit must be a full commit")
    for name, reference in pins["container_images"].items():
        if not DIGEST_REFERENCE.fullmatch(str(reference)):
            problems.append(f"versions.yml: container_images.{name} must be pinned as name:tag@sha256:<digest>")
    readme = (ROOT / "README.md").read_text(encoding="utf-8")
    changelog = (ROOT / "CHANGELOG.md").read_text(encoding="utf-8")
    for name in box_names():
        box = Box.load(name)
        found = box.problems()
        problems += [f"boxes/{name}/box.yml: {problem}" for problem in found]
        if found:
            continue
        if box.family == "linux" and GOLDEN.is_dir() and not (GOLDEN / "images" / str(box.image) / "qemu.pkr.hcl").is_file():
            problems.append(f"boxes/{name}/box.yml: packer-images has no qemu image called {box.image}")
        if f"| `{box.box}` | {box.version} |" not in readme:
            problems.append(f"README.md: the Boxes table has no row for {box.box} {box.version}")
        if f"`{box.box}` {box.version}" not in changelog:
            problems.append(f"CHANGELOG.md: no entry names `{box.box}` {box.version}")
    if problems:
        raise Failure("\n".join(problems))
    print(f"{len(box_names())} boxes are valid")


def command_source(_: argparse.Namespace) -> None:
    """Checks packer-images out at the pinned commit."""
    pin = versions()["packer_images"]
    commit = golden_commit()
    if not (GOLDEN / ".git").is_dir():
        GOLDEN.mkdir(parents=True, exist_ok=True)
        run("git", "init", "--quiet", cwd=GOLDEN)
        run("git", "remote", "add", "origin", pin["repo"], cwd=GOLDEN)
    head = subprocess.run(["git", "rev-parse", "HEAD"], cwd=GOLDEN, capture_output=True, text=True, check=False).stdout.strip()
    if head != commit:
        run("git", "fetch", "--quiet", "--depth", "1", "origin", commit, cwd=GOLDEN)
        run("git", "checkout", "--quiet", "--detach", commit, cwd=GOLDEN)
    if run("git", "status", "--porcelain", cwd=GOLDEN).strip():
        raise Failure(f"{GOLDEN.relative_to(ROOT)} has local changes; a box must be built from the pinned commit as it is")
    print(f"packer-images is at {commit}", file=sys.stderr)


def command_golden(args: argparse.Namespace) -> None:
    """Succeeds if the golden image of a box is built, whole, from the pinned commit."""
    box = Box.load(args.box)
    record = box.golden_output / "image.json"
    disk = box.golden_output / f"{box.image}.qcow2"
    if not record.is_file() or not disk.is_file():
        raise Failure(f"{box.image} is not built")
    if json.loads(record.read_text(encoding="utf-8")).get("source_commit") != golden_commit():
        raise Failure(f"{box.image} was built from another commit of packer-images")
    print(disk)


def golden_checksum(box: Box) -> str:
    for line in (box.golden_output / "image.sha256").read_text(encoding="utf-8").splitlines():
        digest, _, name = line.partition("\t") if "\t" in line else line.partition(" ")
        if name.strip().endswith(".qcow2"):
            return f"sha256:{digest.strip()}"
    raise Failure(f"{box.image}'s image.sha256 names no qcow2")


def role_variables(box: Box) -> dict:
    """What libre_devops.vagrant_box_linux or libre_devops.vagrant_box_windows is given."""
    role_record = {"BOX": box.box, "VERSION": box.version}
    if box.family == "windows":
        return {"vagrant_box_windows_record": role_record}
    return {
        "vagrant_box_linux_hostname": box.name.replace(".", "-"),
        "vagrant_box_linux_volumes": box.volumes,
        "vagrant_box_linux_record": role_record | {"PACKER_IMAGES_COMMIT": golden_commit()},
    }


def command_render(args: argparse.Namespace) -> None:
    """Writes box-vars.json for the playbooks and, with --ssh-key, build.pkrvars.json for Packer."""
    box = Box.load(args.box)
    workdir = Path(args.workdir)
    box_vars = workdir / "box-vars.json"
    box_vars.write_text(json.dumps(role_variables(box), indent=2), encoding="utf-8")
    if not args.ssh_key:
        return
    key = Path(args.ssh_key)
    variables = {
        "box_name": box.name,
        "golden_image": str(box.golden_output / f"{box.image}.qcow2"),
        "golden_image_checksum": golden_checksum(box),
        "golden_ansible_dir": str(GOLDEN / "ansible"),
        "disk_size": f"{box.disk_gb}G",
        "box_vars_file": str(box_vars),
        "output_directory": str(box.disk.parent),
        "ssh_private_key_file": str(key),
        "ssh_public_key": key.with_suffix(".pub").read_text(encoding="utf-8").strip(),
    }
    (workdir / "build.pkrvars.json").write_text(json.dumps(variables, indent=2), encoding="utf-8")


def fill(template: Path, box: Box, **extra: object) -> str:
    """A packaging template with the box's values in it, escaped for XML in an XML one."""
    values = {key: box.spec[key] for key in ("box", "name", "version", "memory", "cpus")} | extra
    if template.suffix == ".xml":
        values = {key: escape(str(value)) for key, value in values.items()}
    return Template(template.read_text(encoding="utf-8")).substitute(values)


def answers(box: Box, computer_name: str) -> str:
    """The answer file that installs Windows on the build VM."""
    environment = Environment(loader=FileSystemLoader(PACKAGING), undefined=StrictUndefined, trim_blocks=True, keep_trailing_newline=True, autoescape=True)
    return environment.get_template("autounattend.xml.j2").render(
        computer_name=computer_name,
        edition=box.edition,
        setup_key=box.setup_key,
        server=str(box.edition).startswith("Windows Server"),
    )


def command_answers(args: argparse.Namespace) -> None:
    box = Box.load(args.box)
    if box.family != "windows":
        raise Failure(f"{box.name} is not a Windows box")
    Path(args.file).write_text(answers(box, args.computer_name), encoding="utf-8")


def record(box: Box) -> dict:
    """info.json, which `vagrant box list --box-info` shows."""
    info = {
        "name": box.box,
        "version": box.version,
        "description": box.description,
        "homepage": REPOSITORY,
    }
    if box.family == "linux":
        info["packer-images"] = golden_commit()
        info["image"] = box.image
    return info


def write_metadata(box: Box, provider: str, folder: Path) -> None:
    """Everything in a box except its disk."""
    folder.mkdir(parents=True, exist_ok=True)
    metadata: dict = {"provider": provider, "architecture": ARCHITECTURE}
    if provider == "libvirt":
        metadata |= {"format": "qcow2", "virtual_size": box.disk_gb}
    (folder / "metadata.json").write_text(json.dumps(metadata) + "\n", encoding="utf-8")
    (folder / "info.json").write_text(json.dumps(record(box), indent=2) + "\n", encoding="utf-8")
    (folder / "Vagrantfile").write_text(fill(PACKAGING / f"{box.family}.Vagrantfile", box), encoding="utf-8")
    if provider == "hyperv":
        machines = folder / "Virtual Machines"
        machines.mkdir(exist_ok=True)
        (folder / "Virtual Hard Disks").mkdir(exist_ok=True)
        xml = fill(
            PACKAGING / "hyperv-vm.xml",
            box,
            disk=f"{box.name}.vhdx",
            notes=f"{box.box} {box.version}, {REPOSITORY}",
            secure_boot_template=SECURE_BOOT[box.family],
        )
        (machines / f"{box.name}.xml").write_text(xml, encoding="utf-8")


def pack(folder: Path, target: Path) -> None:
    """Packs a box. Owners, order and times are fixed, so the same contents give the same file."""
    compressor = "pigz" if shutil.which("pigz") else "gzip"
    entries = sorted(path.name for path in folder.iterdir())
    partial = target.with_suffix(".partial")
    run(
        "tar", "--create", f"--use-compress-program={compressor} --no-name", "--file", partial, "--directory", folder,
        "--sort=name", "--owner=0", "--group=0", "--numeric-owner", "--mtime=@0", "--mode=u=rwX,go=rX", *entries,
    )  # fmt: skip
    partial.replace(target)


def command_package(args: argparse.Namespace) -> None:
    """Packs the built disk as a box for each provider, with a SHA-256 beside each."""
    box = Box.load(args.box)
    if box.family != "linux":
        raise Failure(f"{box.name} is packed on its Hyper-V host")
    if not box.disk.is_file():
        raise Failure(f"{box.disk.relative_to(ROOT)} does not exist: run just build {box.name} first")
    for old in box.output.glob("*.box*"):
        old.unlink()
    for provider in box.providers:
        with tempfile.TemporaryDirectory(dir=box.output) as staging:
            folder = Path(staging)
            write_metadata(box, provider, folder)
            if provider == "hyperv":
                disk = folder / "Virtual Hard Disks" / f"{box.name}.vhdx"
                # The smallest block, so the file holds little besides what the image does.
                run("qemu-img", "convert", "-O", "vhdx", "-o", "subformat=dynamic,block_size=1048576", box.disk, disk)
                run("qemu-img", "compare", "-f", "qcow2", "-F", "vhdx", box.disk, disk)
            else:
                shutil.copy2(box.disk, folder / "box.img")
            target = box.box_file(provider)
            pack(folder, target)
        digest = sha256(target)
        target.with_suffix(".box.sha256").write_text(f"{digest}  {target.name}\n", encoding="utf-8")
        size = target.stat().st_size
        print(f"{target.relative_to(ROOT)}: {size / 1e9:.2f} GB")
        if box.publish and size >= RELEASE_FILE_LIMIT:
            raise Failure(f"{target.name} is too large for a GitHub release, which takes files under 2 GiB")


def catalogue(box: Box, base_url: str) -> dict:
    """The JSON Vagrant reads to add a box with its name and version, and to find newer ones."""
    providers = []
    for provider in box.providers:
        file = box.box_file(provider)
        checksum = file.with_suffix(".box.sha256")
        if not checksum.is_file():
            raise Failure(f"{file.name} is not packed: run just package {box.name} first")
        providers.append(
            {
                "name": provider,
                "url": f"{base_url.rstrip('/')}/{file.name}",
                "checksum_type": "sha256",
                "checksum": checksum.read_text(encoding="utf-8").split()[0],
                "architecture": ARCHITECTURE,
                "default_architecture": True,
            }
        )
    return {"name": box.box, "description": box.description, "versions": [{"version": box.version, "providers": providers}]}


def command_catalogue(args: argparse.Namespace) -> None:
    box = Box.load(args.box)
    base_url = args.base_url or box.output.as_uri()
    target = box.output / f"{box.name}.json"
    target.write_text(json.dumps(catalogue(box, base_url), indent=2) + "\n", encoding="utf-8")
    print(target.relative_to(ROOT))


def command_release_tag(args: argparse.Namespace) -> None:
    """Prints the tag a box is released under, if it may be published."""
    box = Box.load(args.box)
    if not box.publish:
        raise Failure(f"{box.box} is not published: docs/publishing.md says why")
    print(box.release_tag)


def merge(catalogues: list[dict]) -> dict[str, dict]:
    """One catalogue for each box, with every released version, the newest first."""
    merged: dict[str, dict] = {}
    for one in catalogues:
        entry = merged.setdefault(one["name"], {"name": one["name"], "description": "", "versions": []})
        entry["versions"] += [version | {"description": one["description"]} for version in one["versions"]]
    for name, entry in merged.items():
        entry["versions"].sort(key=lambda version: [int(part) for part in version["version"].split(".")], reverse=True)
        released = [version["version"] for version in entry["versions"]]
        if len(set(released)) != len(released):
            raise Failure(f"{name} has the same version in two releases: {', '.join(released)}")
        entry["description"] = entry["versions"][0]["description"]
        for version in entry["versions"]:
            del version["description"]
    return merged


def command_site(args: argparse.Namespace) -> None:
    """Writes what GitHub Pages serves: a catalogue for each released box, and a page that lists them."""
    folder = Path(args.folder)
    folder.mkdir(parents=True, exist_ok=True)
    merged = merge([json.loads(Path(path).read_text(encoding="utf-8")) for path in args.catalogues])
    rows = []
    for name, entry in sorted(merged.items()):
        file = f"{name.split('/')[1]}.json"
        (folder / file).write_text(json.dumps(entry, indent=2) + "\n", encoding="utf-8")
        newest = entry["versions"][0]["version"]
        rows.append(f'<li><a href="{html.escape(file)}">{html.escape(name)}</a> {newest}: {html.escape(entry["description"])}</li>')
    page = Template((PACKAGING / "site.html").read_text(encoding="utf-8"))
    boxes = "\n      ".join(rows) or "<li>None yet.</li>"
    (folder / "index.html").write_text(page.substitute(boxes=boxes, repository=REPOSITORY), encoding="utf-8")
    print(f"{folder}: {len(merged)} boxes")


def command_check_site(args: argparse.Namespace) -> None:
    """Reads a box's catalogue as Vagrant does, and checks its version is there and its files can be downloaded."""
    box = Box.load(args.box)
    address = f"{args.address.rstrip('/')}/{box.name}.json"
    try:
        with urllib.request.urlopen(address, timeout=30) as response:
            # Vagrant takes anything that is not JSON for a box file.
            if "application/json" not in response.headers.get("Content-Type", ""):
                raise Failure(f"{address} is not served as application/json")
            versions_there = {version["version"]: version for version in json.load(response)["versions"]}
        if box.version not in versions_there:
            raise Failure(f"{address} does not have {box.version} yet")
        for provider in versions_there[box.version]["providers"]:
            with urllib.request.urlopen(urllib.request.Request(provider["url"], method="HEAD"), timeout=30) as response:
                print(f"{provider['url']}: {int(response.headers['Content-Length']) / 1e9:.2f} GB")
    except OSError as error:
        raise Failure(f"{address}: {error}") from None


def command_metadata(args: argparse.Namespace) -> None:
    write_metadata(Box.load(args.box), args.provider, Path(args.folder))


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(required=True, metavar="command")

    def add(name: str, function, text: str, box: bool = True) -> argparse.ArgumentParser:
        command = commands.add_parser(name, help=text, description=text)
        command.set_defaults(function=function)
        if box:
            command.add_argument("box")
        return command

    listing = add("list", command_list, "List the boxes.", box=False)
    listing.add_argument("--names", action="store_true", help="names only")
    listing.add_argument("--family", choices=sorted(PROVIDERS))
    add("get", command_get, "Print one setting of a box.").add_argument("field")
    add("validate", command_validate, "Check every box definition, pin, README row and changelog entry.", box=False)
    add("source", command_source, "Check packer-images out at the pinned commit.", box=False)
    add("golden", command_golden, "Print the golden image's disk, or fail if it needs building.")
    render = add("render", command_render, "Write the variables Packer and the playbooks read.")
    render.add_argument("--workdir", required=True)
    render.add_argument("--ssh-key")
    answer = add("answers", command_answers, "Write the answer file that installs a Windows box's build VM.")
    answer.add_argument("file")
    answer.add_argument("--computer-name", required=True)
    add("package", command_package, "Pack the built disk as a box for each provider.")
    metadata = add("metadata", command_metadata, "Write everything in a box except its disk.")
    metadata.add_argument("--provider", required=True)
    metadata.add_argument("--folder", required=True)
    add("catalogue", command_catalogue, "Write the box's catalogue.").add_argument("--base-url", help="where the box files will be; this machine by default")
    add("release-tag", command_release_tag, "Print the tag a box is released under, if it may be published.")
    site = add("site", command_site, "Write the catalogues of every released box, for GitHub Pages.", box=False)
    site.add_argument("--folder", required=True)
    site.add_argument("catalogues", nargs="*", help="each release's catalogue")
    add("check-site", command_check_site, "Check a published box's catalogue and files.").add_argument("address")

    args = parser.parse_args()
    try:
        args.function(args)
    except Failure as failure:
        print(f"boxes.py: {failure}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
