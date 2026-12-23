# ${box} ${version}: the box's own defaults. A project's Vagrantfile can change any of them.
Vagrant.configure("2") do |config|
  config.vm.guest = :windows
  config.vm.communicator = "winrm"
  config.winrm.username = "vagrant"
  config.winrm.password = "vagrant"
  config.winrm.transport = :plaintext
  config.winrm.basic_auth_only = true

  # The first boot finishes Windows' setup, which takes a few minutes and one restart.
  config.vm.boot_timeout = 1200
  config.winrm.timeout = 1800
  config.winrm.retry_limit = 60
  config.winrm.retry_delay = 10
  config.vm.graceful_halt_timeout = 600
  config.vm.synced_folder ".", "/vagrant", disabled: true

  config.vm.provider "hyperv" do |hyperv, override|
    # The Default Switch is NAT with DHCP, on every Windows 10 and 11 host.
    override.vm.network "public_network", bridge: "Default Switch"
    # Vagrant adds the disk after the network card, so a new VM first spends a minute trying to boot
    # from the network, and has no address until Windows is well into its setup.
    hyperv.ip_address_timeout = 600
    hyperv.linked_clone = true
    hyperv.memory = ${memory}
    hyperv.cpus = ${cpus}
    hyperv.enable_virtualization_extensions = false
  end
end
