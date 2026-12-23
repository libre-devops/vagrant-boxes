# Libre DevOps Vagrant boxes. Run `just` to list the recipes.
#
# CI runs these same recipes, so a local run shows what CI will do. You need uv
# (https://docs.astral.sh/uv/), just and git; `just setup` installs the rest with Ansible.

set shell := ["bash", "-euo", "pipefail", "-c"]

boxes := "uv run --quiet --no-sync scripts/boxes.py"

# packer-images at the pinned commit, with the Packer it pins.
golden := justfile_directory() / ".cache/packer-images"
export PATH := justfile_directory() / ".venv/bin:" + golden / ".tools/bin:" + env_var("PATH")

# List the recipes.
default:
    @just --list

# List the boxes.
boxes:
    @{{ boxes }} list

# Install the Python tools.
python:
    uv sync --locked --quiet

# Install the Python tools, the Ansible roles and collections, and packer-images at the pinned commit.
deps: python
    scripts/galaxy.sh
    {{ boxes }} source

# Install the pinned Packer and gitleaks, each download checked, and packer-images' roles and collections.
tools: deps
    cd '{{ golden }}' && env -u VIRTUAL_ENV just tools && env -u VIRTUAL_ENV just deps

# Prepare this machine to build boxes: QEMU, UEFI firmware and KVM access with libre_devops.qemu_host, then the pinned tools. Asks for your sudo password, except in CI: just setup
setup *args: deps && tools
    ANSIBLE_CONFIG=ansible.cfg uv run --no-sync ansible-playbook ansible/setup.yml {{ if env_var_or_default("CI", "") == "" { "--ask-become-pass" } else { "" } }} {{ args }}

# Lint YAML, playbooks, shell scripts, Python, Packer formatting and workflows.
lint: deps
    uv run --no-sync yamllint .
    uv run --no-sync ansible-lint
    shellcheck -S warning scripts/*.sh tests/libvirt/*.sh
    uv run --no-sync ruff check scripts tests
    uv run --no-sync ruff format --check scripts tests
    packer fmt -check -diff packer
    uv run --no-sync zizmor --offline .github/workflows

# Lint the PowerShell with PSScriptAnalyzer, in the Libre DevOps powershell container image. Needs podman or docker.
lint-powershell:
    scripts/lint-powershell.sh

# Unit test the tooling (scripts/boxes.py): no network and no VM.
unit:
    uv run --no-sync pytest -q tests/unit

# Check every box definition, pin, README row and changelog entry, then `packer validate`.
validate: deps
    {{ boxes }} validate
    scripts/validate.sh

# Build a box: just build almalinux-9. A Windows box builds on this machine's Hyper-V, from WSL: WINDOWS_ISO='C:\path\Win11.iso' just build windows-11
build box: deps
    if [[ $({{ boxes }} get '{{ box }}' family) == windows ]]; then scripts/build-windows.sh '{{ box }}'; else scripts/build.sh '{{ box }}'; fi

# Pack a built Linux box for each provider, each with its SHA-256: just package almalinux-9
package box:
    {{ boxes }} package '{{ box }}'

# Start a packed Linux box under QEMU, sign in as Vagrant does and check it: just test almalinux-9
test box: deps
    scripts/test.sh '{{ box }}'

# Build, pack and test a Linux box.
all box: (build box) (package box) (test box)

# Write a box's catalogue, which `vagrant box add` takes. Give the address the box files will be served from, or nothing for this machine: just catalogue almalinux-9
catalogue box base_url="":
    {{ boxes }} catalogue '{{ box }}' --base-url '{{ base_url }}'

# Bring a packed Linux box up with Vagrant on libvirt, in a container that has both, check it and destroy it: just test-libvirt almalinux-9
test-libvirt box: deps
    scripts/test-libvirt.sh '{{ box }}'

# From WSL, add a box to Vagrant on Windows, with its version: just add almalinux-9
add box: deps
    scripts/add.sh '{{ box }}'

# From WSL, bring a box up on Hyper-V with Vagrant, check it and destroy it: just test-hyperv almalinux-9
test-hyperv box: deps
    scripts/test-hyperv.sh '{{ box }}'

# Publish a box from main: CI builds and tests it again, makes its GitHub release and updates the catalogues: just release almalinux-9
release box:
    {{ boxes }} release-tag '{{ box }}'
    gh workflow run release.yml --repo libre-devops/vagrant-boxes --ref main -f 'box={{ box }}'

# Check that a box may be published and that its version is not released yet.
release-check box:
    tag=$({{ boxes }} release-tag '{{ box }}'); if gh release view "$tag" >/dev/null 2>&1; then echo "$tag is already released: raise the version in box.yml" >&2; exit 1; fi; echo "$tag can be released"

# Make the GitHub release of a packed and tested box. CI runs this.
publish box:
    scripts/publish.sh '{{ box }}'

# Write the catalogues of every released box into output/site, for GitHub Pages. CI runs this.
site:
    scripts/site.sh

# Check that a published box can be downloaded: just check-site almalinux-9 https://libre-devops.github.io/vagrant-boxes
check-site box address:
    scripts/retry.sh 10 15 {{ boxes }} check-site '{{ box }}' '{{ address }}'

drawio_export := "docker.io/rlespinasse/drawio-export:v4.60.0@sha256:2c133c2bbb42ba97fb3c8aca83fd62be3927fef8c7caeba2673d4092b7f6c578"

# Export each page of docs/diagrams as an SVG that GitHub shows and draw.io still edits. Needs podman.
diagrams:
    podman run --rm -v "{{ justfile_directory() }}/docs/diagrams:/data:Z" -w /data {{ drawio_export }} --format svg --output export --embed-diagram --embed-svg-images --embed-svg-fonts false --border 10 .

# Scan the full git history for secrets, with the gitleaks packer-images pins.
secrets: tools
    gitleaks git --redact --verbose .

# Delete build output, or one box's: just clean almalinux-9
clean box="":
    rm -rf -- 'output/{{ box }}'
