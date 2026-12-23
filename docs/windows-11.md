# The Windows 11 box

Windows cannot be redistributed, so this box is never published and has no pipeline. You build it on your own Hyper-V host, from your own installation media.

## Build it

1. Download the Windows 11 disk image (ISO) for x64 devices from [Microsoft](https://www.microsoft.com/software-download/windows11).
2. Let WSL reach VMs on the Default Switch: see [Reaching a VM from WSL](./hyper-v.md#reaching-a-vm-from-wsl).
3. From WSL:

```bash
WINDOWS_ISO='C:\path\to\Win11.iso' just build windows-11
just add windows-11
just test-hyperv windows-11
```

It needs 8 GB of memory and about 60 GB of free disk while it builds, and takes one to two hours, most of it Windows Update.

| Step | What happens |
|---|---|
| Install | [`New-BoxVm.ps1`](../scripts/windows/New-BoxVm.ps1) makes a VM and installs Windows with [`autounattend.xml`](../boxes/windows-11/files/autounattend.xml). Its last act is to turn WinRM on. |
| Configure | Ansible runs [`libre_devops.vagrant_box_windows`](https://github.com/libre-devops/ansible-role-vagrant-box-windows) from WSL: updates, OpenSSH, the answers for each VM's first boot, clean-up, then Sysprep. |
| Pack | [`Save-BoxVm.ps1`](../scripts/windows/Save-BoxVm.ps1) compacts the disk and packs the box. |

The build VM, its disk and the copy of the answer file are removed at the end, pass or fail. `KEEP=1` leaves them, to look at after a failure.

## What is in it

| What | Detail |
|---|---|
| Edition | Windows 11 Pro, not activated. The build uses Microsoft's published setup key, which chooses the edition and activates nothing. |
| Account | `vagrant`, password `vagrant`, a local administrator. |
| Remoting | WinRM, which Vagrant uses, and OpenSSH with PowerShell as its shell and Vagrant's well-known keys. Both take connections from the VM's own subnet and the private address ranges. |
| Identity | Each VM gets its own name and SID on its first boot. `config.vm.hostname` works. |
| Defender | On, with the platform and definitions from the build. Not onboarded to Defender for Endpoint, so a VM can be. |
| Windows Update | On. |

The first `vagrant up` finishes Windows' setup, so it takes several minutes. Vagrant can connect once Windows has signed `vagrant` in for the first and only time by itself.

The box has no virtual TPM. Features that need one, such as BitLocker with a TPM protector or Windows Hello for Business, do not work in it.

## Licensing

You need a Windows licence for the VMs you run. Check that yours covers virtual machines, and do not share the box file outside it.
