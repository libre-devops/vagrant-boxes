# Inputs. `just build` renders the first group from box.yml, versions.yml and the golden image's own
# build record, so nothing here is box-specific. Override the hardware settings with
# PKR_VAR_<name>.

variable "box_name" {
  type        = string
  description = "The box's folder under boxes/, such as almalinux-9."
}

variable "golden_image" {
  type        = string
  description = "The golden image's finished qcow2, from packer-images."
}

variable "golden_image_checksum" {
  type        = string
  description = "Its checksum, as sha256:<hex>, from the golden image's build."
}

variable "golden_ansible_dir" {
  type        = string
  description = "packer-images' playbooks, at the pinned commit: the box reuses its base and generalise steps."
}

variable "disk_size" {
  type        = string
  description = "The box's virtual disk size. The box step grows the volumes into it."
}

variable "box_vars_file" {
  type        = string
  description = "The box's settings for ansible/box.yml, rendered from box.yml."
}

variable "output_directory" {
  type        = string
  description = "Where to write the disk, its checksum and the build manifest."
}

variable "ssh_public_key" {
  type        = string
  description = "Public half of the key generated for this build only."
}

variable "ssh_private_key_file" {
  type        = string
  description = "Private half of the key generated for this build only."
}

variable "build_username" {
  type        = string
  default     = "packer"
  description = "The build account. The generalise step deletes it."
}

variable "cpu_model" {
  type        = string
  default     = "host"
  description = "host with kvm. AlmaLinux 9 needs x86-64-v2; use max with tcg."
}

variable "cpus" {
  type    = number
  default = 2
}

variable "memory" {
  type        = number
  default     = 4096
  description = "MiB."
}

variable "accelerator" {
  type        = string
  default     = "kvm"
  description = "kvm, or tcg where there is no /dev/kvm (very slow)."
}

variable "headless" {
  type    = bool
  default = true
}

variable "efi_firmware_code" {
  type        = string
  default     = "/usr/share/OVMF/OVMF_CODE_4M.fd"
  description = "UEFI firmware, from the ovmf package on Debian and Ubuntu."
}

variable "efi_firmware_vars" {
  type    = string
  default = "/usr/share/OVMF/OVMF_VARS_4M.fd"
}
