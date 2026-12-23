# CLAUDE.md

Notes for coding agents. The README explains what this repository is, and CONTRIBUTING.md has the rules.

## Hard constraints

- Public repository. Nothing from any employer or customer: names, proxies, certificates, internal hosts.
- No co-author trailers or tool attribution in commits, pull requests or files.
- British English, no em or en dashes, short docs with no working notes in them.
- Never publish a Windows box, set `publish: true` on a box whose name its distribution's trademark policy does not allow, or commit anything from Windows installation media.
- Ansible lives in the `libre_devops` roles, not in playbooks here. Change the role, release it, raise the pin.

## Things already learned the hard way

- **Vagrant's Hyper-V provider accepts an XML VM definition**, so a Hyper-V box can be made on Linux. `VagrantVM.psm1` reads `."#text"`, which PowerShell returns only for an element that has an attribute, so every leaf in `packaging/hyperv-vm.xml` has one. The unit tests check it.
- **An initramfs made under QEMU does not start on Hyper-V** on Red Hat's family. The role adds the drivers and `tests/box` looks for them, since CI cannot start Hyper-V.
- **Ubuntu's hardened password rules refuse a plain password from cloud-init**, which then stops before it installs the SSH key. The Packer seed gives it a hash.
- **Finalise runs `cloud-init clean --seed`**, so the box's own cloud-init data is in `/etc/cloud/cloud.cfg.d`, not in a seed folder.
- **`vagrant box add file.box` gives version 0.** A version needs a catalogue, which `just add` writes.
- **Vagrant's curl opens a WSL path as `file:////wsl.localhost/...`**, four slashes.
- **Vagrant's Hyper-V provider adds the disk after the network card**, whatever `boot` says in the XML, so a new VM spends a minute on network boot first. The Windows role puts the disk first from then on.
- **Windows Server's evaluation has one Sysprep in it.** Test a change to the role's Sysprep step with a fresh build, not in a VM made from the box.
- **Windows PowerShell 5.1 runs the scripts in `scripts/windows`.** Keep them ASCII, and run them through `on_host` in `scripts/host.sh`.
- **`shellcheck` and `just` cannot see Hyper-V failures.** A change to `scripts/windows` or `packaging` needs `just test-hyperv`, and one to `packaging/linux.Vagrantfile` needs `just test-libvirt` too: `just test` starts the disk without Vagrant.
