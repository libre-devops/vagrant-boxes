<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="300">
    </picture>
  </a>
</div>

# Vagrant boxes

Vagrant boxes for Hyper-V and libvirt. The Linux boxes are the CIS-hardened golden images from [packer-images](https://github.com/libre-devops/packer-images) with a thin layer on top that changes only what Vagrant needs, and they run the tools from [container-images](https://github.com/libre-devops/container-images) in podman. The Windows boxes are built from your own installation media.

[![CI](https://github.com/libre-devops/vagrant-boxes/actions/workflows/ci.yml/badge.svg)](https://github.com/libre-devops/vagrant-boxes/actions/workflows/ci.yml)
[![el9](https://github.com/libre-devops/vagrant-boxes/actions/workflows/el9.yml/badge.svg)](https://github.com/libre-devops/vagrant-boxes/actions/workflows/el9.yml)
[![ubuntu-24.04](https://github.com/libre-devops/vagrant-boxes/actions/workflows/ubuntu-24.04.yml/badge.svg)](https://github.com/libre-devops/vagrant-boxes/actions/workflows/ubuntu-24.04.yml)
[![Licence](https://img.shields.io/github/license/libre-devops/vagrant-boxes)](./LICENSE)

---

## Boxes

| Box | Version | Providers | What it is |
|---|---|---|---|
| `libre-devops/el9` | 1.0.0 | `hyperv`, `libvirt` | packer-images' [`rhel-9`](https://github.com/libre-devops/packer-images/tree/main/images/rhel-9): Enterprise Linux 9 built from AlmaLinux OS 9 packages, CIS Level 1 Server, with podman |
| `libre-devops/ubuntu-24.04` | 1.0.0 | `hyperv`, `libvirt` | packer-images' [`ubuntu-24.04`](https://github.com/libre-devops/packer-images/tree/main/images/ubuntu-24.04): Ubuntu 24.04 LTS, CIS Level 1 Server, with podman |
| `libre-devops/windows-11` | 1.0.0 | `hyperv` | Windows 11 Pro with every update, WinRM and OpenSSH. Built locally only: see [`docs/windows.md`](./docs/windows.md) |
| `libre-devops/windows-server-2025` | 1.0.0 | `hyperv` | Windows Server 2025 Standard with the desktop, every update, WinRM and OpenSSH. Built locally only: see [`docs/windows.md`](./docs/windows.md) |

Every box is a generation 2 (UEFI) VM with Secure Boot on Hyper-V, 4 GB of memory and 2 processors. A Vagrantfile can change all of them.

`libre-devops/el9` is [published](https://libre-devops.github.io/vagrant-boxes/), from GitHub releases rather than HashiCorp's registry, which closes on 31 December 2026. You build the others yourself: [`docs/publishing.md`](./docs/publishing.md) says why.

## Contents

- [Quick start](#quick-start)
- [What a box changes](#what-a-box-changes)
- [How a build works](#how-a-build-works)
- [Using the container images](#using-the-container-images)
- [Limits](#limits)
- [Recipes](#recipes)
- [Repository layout](#repository-layout)

## Quick start

Use the published box in a Vagrantfile, on Hyper-V or libvirt:

```ruby
Vagrant.configure("2") do |config|
  config.vm.box = "libre-devops/el9"
  config.vm.box_url = "https://libre-devops.github.io/vagrant-boxes/el9.json"
  config.vm.hostname = "web"
end
```

### Build a box

You need Linux, or WSL 2 on Windows, with [uv](https://docs.astral.sh/uv/), [just](https://github.com/casey/just) and git. A build needs KVM and about 25 GB of disk.

```bash
git clone https://github.com/libre-devops/vagrant-boxes.git && cd vagrant-boxes
just setup            # QEMU, UEFI firmware, KVM access and the pinned Packer, installed by Ansible
just all el9          # build the golden image, make a box of it, start it and check it
```

Then add the box to Vagrant. On Windows, from WSL:

```bash
just add el9
```

On Linux:

```bash
just catalogue el9
vagrant box add output/el9/el9.json --provider libvirt
```

A box you added yourself needs no `config.vm.box_url`.

The Windows boxes have [a guide of their own](./docs/windows.md): what you need, building them, using them and keeping them up to date.

[`docs/hyper-v.md`](./docs/hyper-v.md) covers Hyper-V: permissions, switches, disk space and reaching a VM from WSL. [`docs/libvirt.md`](./docs/libvirt.md) covers libvirt and its UEFI firmware.

## What a box changes

A box is the golden image, hardening included, except for this. The Ansible role [`libre_devops.vagrant_box_linux`](https://github.com/libre-devops/ansible-role-vagrant-box-linux) makes every one of these changes.

| Change | Why Vagrant needs it |
|---|---|
| A `vagrant` user, with Vagrant's well-known keys and `sudo` without a password | Vagrant signs in with them, and replaces the key on the first `vagrant up`. The well-known password works on the console and not over SSH. |
| `/tmp` lets programs run | The shell provisioner runs its script from there. CIS mounts it `noexec`. |
| cloud-init has its own data | Vagrant's providers give it none, so each VM could not make its own identity. |
| Hyper-V's drivers in the initramfs, and its guest services | The VM finds its disk, and tells Hyper-V its address. |
| A 64 GB disk, with 20 GB for `/home`, 16 GB for `/var` and 4 GB for `/var/tmp` | Rootless containers live in `/home`, where the golden image has 2 GB. The disk is dynamic, so a box takes only what is written to it. |
| rsync | For rsync synced folders. |

`/etc/vagrant-box` in each VM records the box, its version and the packer-images commit it was built from.

A box has a published password and published keys. Keep it on a private network, and do not use it as a server image: that is what [packer-images](https://github.com/libre-devops/packer-images) is for.

## How a build works

![A box is built from a packer-images golden image, one Ansible role and Vagrant's metadata](./docs/diagrams/export/vagrant-boxes-build.svg)

| Step | Recipe | What it does |
|---|---|---|
| Golden image | `just build` | Checks packer-images out at the commit in [`versions.yml`](./versions.yml) and builds the image with its own recipe. Skipped when it is already built from that commit. |
| Vagrant layer | `just build` | Starts the golden disk in Packer, updates it, runs `libre_devops.vagrant_box_linux`, and generalises it with packer-images' own playbook. |
| Pack | `just package` | Packs that one disk twice: a VHDX with a VM definition for Hyper-V, and a qcow2 for libvirt, each with its SHA-256. |
| Test | `just test` | Starts the packed box with nothing attached, signs in as Vagrant does, and runs the [Testinfra](https://testinfra.readthedocs.io/) checks in [`tests/box`](./tests/box). |
| Test on libvirt | `just test-libvirt` | Runs `vagrant up` on two VMs from the box, checks each has its own name and identity, restarts one, and destroys both. Vagrant and libvirt run in a container. |
| Test on Hyper-V | `just test-hyperv` | The same on Hyper-V, from WSL. |

Packer starts VMs and Ansible configures them. The roles come from Ansible Galaxy, pinned in [`requirements.yml`](./requirements.yml):

| Role | Used for |
|---|---|
| [`libre_devops.vagrant_box_linux`](https://github.com/libre-devops/ansible-role-vagrant-box-linux) | The Vagrant layer of the Linux boxes |
| [`libre_devops.vagrant_box_windows`](https://github.com/libre-devops/ansible-role-vagrant-box-windows) | Everything inside the Windows boxes |
| [`libre_devops.qemu_host`](https://github.com/libre-devops/ansible-role-qemu-host) | `just setup` |

The pipelines build and test both Linux boxes weekly. A box's version changes when someone changes `box.yml`, so raise it to publish newer packages under a new version.

## Using the container images

Each Linux box has podman, set up for the `vagrant` user, and room for the images. The box test runs the [toolbox](https://github.com/libre-devops/container-images) image in every box.

| Example | What it shows |
|---|---|
| [`examples/toolbox`](./examples/toolbox) | A VM whose shell is the toolbox: Terraform, Azure CLI and PowerShell, the image CI jobs run in. |
| [`examples/ansible`](./examples/ansible) | A VM provisioned with a playbook by the `ansible` image, with no Ansible installed on the VM or on your machine. |

## Limits

- **x86-64 only.**
- **Synced folders use rsync.** The hardened image blocks the kernel modules that SMB and NFS folders need. `/vagrant` is off by default. Turn it on with `config.vm.synced_folder ".", "/vagrant", type: "rsync"`.
- **The firewall lets SSH in and nothing else.** Open a port in your provisioner, as the ansible example does.
- **Hyper-V ignores Vagrant's network settings.** An address comes from the switch: see [`docs/hyper-v.md`](./docs/hyper-v.md).
- **The first boot makes a database of the VM's files** (AIDE, a CIS control), which uses a processor for a few minutes. A restart in that time can take a minute longer, because AIDE does not stop until it is done.

## Recipes

`just` on its own lists them all. CI runs the same ones.

| Recipe | What it does |
|---|---|
| `just boxes` | Lists the boxes. |
| `just setup` | Prepares this machine to build. |
| `just all <box>` | Builds, packs and tests a Linux box. `just build`, `just package` and `just test` do one step. |
| `just test-libvirt <box>` | Tests a packed box with Vagrant on libvirt: see [`docs/libvirt.md`](./docs/libvirt.md). |
| `just add <box>` | From WSL, adds a box to Vagrant on Windows, with its version. |
| `just test-hyperv <box>` | From WSL, tests an added box on Hyper-V. |
| `just catalogue <box> [address]` | Writes the catalogue `vagrant box add` reads: see [`docs/publishing.md`](./docs/publishing.md). |
| `just release <box>` | Has CI build, test and publish a box. |
| `just lint`, `just lint-powershell`, `just unit`, `just validate` | The checks CI runs. |

## Repository layout

| Path | What is in it |
|---|---|
| [`boxes/`](./boxes) | One folder per box, with its `box.yml` |
| [`versions.yml`](./versions.yml) | The packer-images commit and the container images, pinned |
| [`packer/`](./packer), [`ansible/`](./ansible) | The template and playbooks that make a box of a golden image |
| [`packaging/`](./packaging) | The Vagrantfile and Hyper-V definition packed into each box |
| [`scripts/`](./scripts) | What the recipes run |
| [`tests/`](./tests) | Unit tests of the tooling, and the checks of a running box |
| [`examples/`](./examples) | Vagrantfiles to start from |

## Licence

[MIT](./LICENSE). The software in each box has its own licences.
