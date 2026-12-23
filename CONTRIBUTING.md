# Contributing

Issues and pull requests are welcome. Open an issue first for anything large, such as a new box or provider, so we can agree the approach before you write it.

## Set up

You need [uv](https://docs.astral.sh/uv/), [just](https://github.com/casey/just) and git. Then:

```bash
just setup             # QEMU, UEFI firmware, KVM access and the pinned tools
just lint              # yamllint, ansible-lint (production profile), shellcheck, ruff, packer fmt, zizmor
just lint-powershell   # PSScriptAnalyzer, in the Libre DevOps powershell image
just unit              # unit tests of the tooling (scripts/boxes.py)
just validate          # box definitions, pins, README rows, packer validate
just all almalinux-9   # build, pack, start and check a box
```

## Rules

- **A box is the golden image plus what Vagrant needs.** Hardening, tools and packages belong in [packer-images](https://github.com/libre-devops/packer-images). A new difference needs a Vagrant feature that does not work without it, and a row in the README's "What a box changes" table.
- **Ansible configures, Packer builds.** Everything that changes a guest is in a `libre_devops` role on Ansible Galaxy. The playbooks here only call the roles, and PowerShell only drives Hyper-V.
- **Pin third-party content, never copy it in.**
- **Every CI step is a just recipe**, so a local run and a pipeline do the same thing.
- **Retry whatever reaches the network.**
- **Generic values only.** Nothing from any organisation's environment.
- Docs and comments are in British English, with no em or en dashes.

## Work on a role

Link your checkout of the role, and the playbooks use it in place of the release in `requirements.yml`:

```bash
mkdir -p .ansible/dev
ln -s ~/src/ansible-role-vagrant-box-linux .ansible/dev/libre_devops.vagrant_box_linux
```

Release the role, then raise its version in `requirements.yml`. Remove the link to test with the release.

## Release a box version

1. Raise `version` in the box's `box.yml`: a patch for newer packages, a minor for something added, a major for a change that can break a Vagrantfile.
2. Change its row in the README, and add an entry to the changelog. `just validate` checks both.
3. Build and test it, on Hyper-V too: `just add <box>` and `just test-hyperv <box>`, and on libvirt: `just test-libvirt <box>`.
4. Merge it, then publish it with `just release <box>`, if [its licence and trademarks allow](./docs/publishing.md#which-boxes-are-published).

## Add a Linux box

1. The golden image must exist in packer-images with a `qemu` target.
2. Copy a folder in `boxes/`, and set its `box.yml`.
3. Copy a workflow in `.github/workflows/`, and add the README row and changelog entry.

## Commits

Write commit subjects in the imperative, wrapped at 72 characters.
