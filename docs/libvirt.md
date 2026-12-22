# libvirt

The Linux boxes run on libvirt with Vagrant's [vagrant-libvirt](https://github.com/vagrant-libvirt/vagrant-libvirt) provider. A VM gets 4 GB of memory and 2 CPUs unless your Vagrantfile says otherwise.

## Firmware

The boxes boot with UEFI only. Install your distribution's UEFI firmware, and the box finds it:

| Distribution | Package | File |
|---|---|---|
| Debian, Ubuntu | `ovmf` | `/usr/share/ovmf/OVMF.fd` |
| Fedora | `edk2-ovmf` | `/usr/share/edk2/ovmf/OVMF.stateless.fd` |
| Arch Linux | `edk2-ovmf` | `/usr/share/edk2/x64/OVMF.4m.fd` |
| openSUSE | `qemu-ovmf-x86_64` | `/usr/share/qemu/ovmf-x86_64-4m.bin` |

RHEL 9 and its rebuilds have only firmware that needs a variable store. Give each VM a store of its own:

```ruby
config.vm.provider "libvirt" do |libvirt|
  libvirt.loader = "/usr/share/edk2/ovmf/OVMF_CODE.fd"
  libvirt.nvram = "/var/lib/libvirt/qemu/nvram/web_VARS.fd"
end
```

libvirt makes the file when the VM first starts. `vagrant destroy` leaves it behind, so delete it yourself.

If Vagrant waits for the machine's address until it gives up, look at the VM's console: `Booting from Hard Disk...` means it started without UEFI firmware.

## Testing a box

```bash
just test-libvirt almalinux-9
```

The test starts two VMs with Vagrant and libvirt in a container, so it needs podman and KVM, and installs nothing on your machine. It also runs in CI.
