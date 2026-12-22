# Boxes on Hyper-V

Vagrant runs on Windows and drives Hyper-V. The builds run in WSL 2, and `just add` hands a box from one to the other.

## What you need

| What | Detail |
|---|---|
| Windows | 10 or 11 Pro, Enterprise or Education, with Hyper-V on, or Windows Server. |
| Permission | Membership of the local `Hyper-V Administrators` group, or an elevated prompt. |
| Vagrant | 2.4 or later, on Windows. It includes the Hyper-V provider. |

## Networking

Vagrant cannot configure Hyper-V's networking, so it ignores `private_network` addresses. A VM takes an address by DHCP from the switch it is on.

The boxes use the **Default Switch**, which every Windows 10 and 11 host has. It is NAT with DHCP, its addresses change when Windows restarts, and only the host can reach the VMs. Windows Server has no Default Switch. To use another one:

```ruby
config.vm.network "public_network", bridge: "My switch"
```

`vagrant ssh-config` prints a VM's address. Do not write it into a config file, because it changes.

## Reaching a VM from WSL

`vagrant ssh` works from Windows. From WSL, a VM on the Default Switch is on another network, and Windows does not pass traffic between the two until you allow it. In an elevated PowerShell:

```powershell
Get-NetIPInterface -AddressFamily IPv4 |
    Where-Object InterfaceAlias -match 'WSL|Default Switch' |
    Set-NetIPInterface -Forwarding Enabled
```

Windows forgets the setting when it restarts. The Windows box's build needs it, because Ansible runs in WSL and configures the VM over WinRM. The Linux boxes do not.

## Disk space

| What | Where | Size |
|---|---|---|
| A Linux box, unpacked | `%USERPROFILE%\.vagrant.d\boxes` | about 3 GB |
| The Windows box, unpacked | the same folder | about 20 GB |
| A VM | `.vagrant` beside its Vagrantfile | what it writes: VMs are linked clones of the box |

A linked clone reads the box's own disk, so do not remove a box version while a VM made from it exists. Add a newer version beside it, destroy the old VMs, then run `vagrant box prune`.

## Testing a box

```bash
just add almalinux-9          # from WSL
just test-hyperv almalinux-9
```

The test runs in a folder of its own under `%USERPROFILE%\HyperV\vagrant-boxes`, or under `BOX_BUILD_FOLDER` if you set it to a Windows path. It destroys its VMs at the end, pass or fail.
