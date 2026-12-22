build {
  name    = "vagrant"
  sources = ["source.qemu.box"]

  # packer-images' base step: wait for first boot and patch, since the golden image may be days old.
  provisioner "ansible" {
    playbook_file    = "${var.golden_ansible_dir}/base.yml"
    user             = var.build_username
    use_proxy        = false
    ansible_env_vars = local.ansible_env_vars
    extra_arguments  = local.ansible_extra_arguments
  }

  # The Vagrant layer: everything a box changes in the golden image.
  provisioner "ansible" {
    playbook_file    = "${local.repo_root}/ansible/box.yml"
    user             = var.build_username
    use_proxy        = false
    ansible_env_vars = local.ansible_env_vars
    extra_arguments  = local.ansible_extra_arguments
  }

  # packer-images' generalise step, so every VM made from the box starts as a first boot.
  provisioner "ansible" {
    playbook_file    = "${var.golden_ansible_dir}/generalise.yml"
    user             = var.build_username
    use_proxy        = false
    ansible_env_vars = local.ansible_env_vars
    extra_arguments  = local.ansible_extra_arguments
  }

  post-processor "manifest" {
    output     = "${var.output_directory}/packer-manifest.json"
    strip_path = true
  }

  post-processor "checksum" {
    checksum_types = ["sha256"]
    output         = "${var.output_directory}/disk.{{.ChecksumType}}"
  }
}
