# Changelog

Notable changes to the boxes and to how they are built. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Each box has its own [semantic version](https://semver.org/), in its `box.yml`.

## Unreleased

This replaces the 2023 repositories `linux-vagrant-boxes` and `windows-vagrant-boxes`.

### Added

- `libre-devops/el9` 1.0.0, for Hyper-V and libvirt: packer-images' `rhel-9` golden image, built from AlmaLinux OS 9 packages and hardened to CIS Level 1 Server.
- `libre-devops/ubuntu-24.04` 1.0.0, for Hyper-V and libvirt: packer-images' `ubuntu-24.04` golden image, hardened to CIS Level 1 Server.
- `libre-devops/windows-11` 1.0.0, for Hyper-V: Windows 11 Pro from your own installation media, with every update, WinRM and OpenSSH.
- `libre-devops/windows-server-2025` 1.0.0, for Hyper-V: Windows Server 2025 Standard with the desktop, from Microsoft's evaluation media or your own, with every update, WinRM and OpenSSH.
- Examples that run the Libre DevOps toolbox and ansible container images in a box.
- `just test-libvirt`, which tests a box with Vagrant on libvirt in a container, here and in CI.
- `just release`, which publishes a box to a GitHub release and its catalogue to GitHub Pages. [`docs/publishing.md`](./docs/publishing.md) says which boxes may be published.
- A guide to [building and using the Windows boxes](./docs/windows.md).

### Changed

- The Windows boxes wait up to 10 minutes for a new VM's address. Vagrant's own limit of 2 minutes is too short for Windows Server.

### Fixed

- A new Windows 11 VM no longer stops at "Why did my PC restart?" when the app that runs Windows' setup fails. The box runs setup again.
