locals {
  repo_root = abspath("${path.root}/..")

  # Settings every Ansible provisioner shares. The connection goes straight to the VM with the build
  # key (use_proxy = false), so no Packer SSH proxy and no sshpass.
  ansible_env_vars = [
    "ANSIBLE_CONFIG=${local.repo_root}/ansible.cfg",
    "ANSIBLE_FORCE_COLOR=1",
  ]
  ansible_extra_arguments = [
    "--extra-vars", "ansible_become_password=${local.build_password}",
    "--extra-vars", "image_target=qemu",
    "--extra-vars", "@${var.box_vars_file}",
  ]
}

# A random password for the build account, made fresh for every build. It is only ever used for
# sudo, never for SSH, and dies with the account.
local "build_password" {
  expression = uuidv4()
  sensitive  = true
}

# cloud-init sets the hash as it is. Ubuntu's hardened password rules would refuse the password
# itself, which has no upper case.
local "build_password_hash" {
  expression = bcrypt(local.build_password)
  sensitive  = true
}
