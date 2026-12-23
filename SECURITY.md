# Security policy

## Reporting a vulnerability

Report vulnerabilities privately, through [GitHub's private vulnerability reporting](https://github.com/libre-devops/vagrant-boxes/security/advisories/new). Do not open a public issue.

## What to know before you use a box

A Vagrant box has a published user name, password and SSH keys, because that is how Vagrant signs in to one it has never seen. That is by design, and not a vulnerability.

| Box | What limits it |
|---|---|
| Linux | The password works on the console and not over SSH. `vagrant up` replaces the published keys with a new one. |
| Windows | `vagrant up` changes neither the password nor the keys, which work over WinRM and SSH. The firewall lets in the VM's own subnet and the private address ranges only. |

Keep VMs on a private network or a NAT switch, never forward a box's SSH or WinRM port to the internet, and do not use a box as a server image.

## What a build trusts

| Input | How it is pinned and checked |
|---|---|
| packer-images | A commit in `versions.yml`. packer-images pins and checks what goes into the golden image, installer ISO included. |
| Packer | packer-images' pinned version, checked against HashiCorp's signature. |
| Ansible roles and collections | Exact versions in `requirements.yml`, from Ansible Galaxy. |
| Python tools | Hashes in `uv.lock`. |
| Container images | Digests in `versions.yml` and the examples. |
| Packages in the box | The distribution's own signed repositories, at build time. |
| Windows | The ISO you provide, and Windows Update. |

Each box file has a SHA-256 beside it, which the catalogue carries and Vagrant checks when it adds the box.

The Linux build makes an SSH key and a random `sudo` password for each run, and the account they belong to is deleted before the disk is packed.
