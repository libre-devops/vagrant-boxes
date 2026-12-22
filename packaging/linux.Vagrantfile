# ${box} ${version}: the box's own defaults. A project's Vagrantfile can change any of them.
Vagrant.configure("2") do |config|
  config.vm.guest = :linux
  config.vm.boot_timeout = 600

  # The hardened image blocks the kernel modules SMB and NFS shares need. rsync works:
  #   config.vm.synced_folder ".", "/vagrant", type: "rsync"
  config.vm.synced_folder ".", "/vagrant", disabled: true

  config.vm.provider "hyperv" do |hyperv, override|
    # The Default Switch is NAT with DHCP, on every Windows 10 and 11 host.
    override.vm.network "public_network", bridge: "Default Switch"
    hyperv.linked_clone = true
    hyperv.memory = ${memory}
    hyperv.cpus = ${cpus}
    hyperv.enable_virtualization_extensions = false
  end

  config.vm.provider "libvirt" do |libvirt|
    libvirt.memory = ${memory}
    libvirt.cpus = ${cpus}
    libvirt.cpu_mode = "host-passthrough"
    libvirt.machine_type = "q35"
    libvirt.disk_bus = "virtio"
    # The image boots with UEFI only. These are the firmware builds that need no variable store, which
    # each VM would need its own of. Where a distribution has none, see docs/libvirt.md.
    libvirt.loader = [
      "/usr/share/ovmf/OVMF.fd",                 # Debian, Ubuntu
      "/usr/share/edk2/ovmf/OVMF.stateless.fd",  # Fedora
      "/usr/share/edk2/x64/OVMF.4m.fd",          # Arch Linux
      "/usr/share/qemu/ovmf-x86_64-4m.bin",      # openSUSE
    ].find { |path| File.exist?(path) }
  end
end
