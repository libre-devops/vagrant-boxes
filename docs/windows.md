# The Windows boxes

You build these boxes yourself, from Windows installation media, on a Windows machine with Hyper-V. Microsoft's licence does not let anyone hand out a copy of Windows, so there is no download and no pipeline for them.

| Box | Edition | Installation media |
|---|---|---|
| `windows-11` | Windows 11 Pro | [Windows 11](https://www.microsoft.com/software-download/windows11), the x64 disk image (ISO) |
| `windows-server-2025` | Windows Server 2025 Standard with the desktop | [Windows Server 2025 evaluation](https://www.microsoft.com/evalcenter/download-windows-server-2025), the 64-bit ISO, or [your licensed one](#windows-server-evaluation-and-licensed-media) |

One command does the build: it installs Windows on a new VM, installs every update, prepares it for Vagrant, runs Sysprep and packs the box. The commands below build `windows-11`. For the server, use its name instead.

- [What you need](#what-you-need)
- [Build it](#build-it)
- [Use it](#use-it)
- [What is in it](#what-is-in-it)
- [Windows Server: evaluation and licensed media](#windows-server-evaluation-and-licensed-media)
- [Keep it up to date](#keep-it-up-to-date)
- [Change it](#change-it)
- [Share it with your team](#share-it-with-your-team)
- [If something goes wrong](#if-something-goes-wrong)
- [Licensing](#licensing)

## What you need

| What | Detail |
|---|---|
| Windows 10 or 11 Pro, Enterprise or Education | With Hyper-V on, and your account in the local `Hyper-V Administrators` group. |
| [Vagrant](https://developer.hashicorp.com/vagrant/install) 2.4 or later | Installed on Windows, not in WSL. |
| WSL 2 | With [uv](https://docs.astral.sh/uv/), [just](https://github.com/casey/just) and git. Ansible runs here. |
| Installation media | The ISO from the table above. |
| Memory and processors | 8 GB and 8 processors while it builds. |
| Disk | About 60 GB free while it builds, and as much as the box file for Vagrant's own copy. The file is about 23 GB for Windows 11 and 19 GB for Windows Server. |

To turn Hyper-V on and join the group, run this in an elevated PowerShell, then restart Windows:

```powershell
Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V -All -NoRestart
Add-LocalGroupMember -Group 'Hyper-V Administrators' -Member "$env:USERDOMAIN\$env:USERNAME"
```

## Build it

1. Download the ISO. For Windows 11, compare its SHA-256 with the one on Microsoft's download page:

   ```powershell
   Get-FileHash C:\ISOs\Win11.iso
   ```

   The evaluation page gives none. Open the ISO in Explorer instead, and check that `setup.exe` has a valid Microsoft signature: Properties, Digital Signatures.

2. Let WSL reach the build VM. In an elevated PowerShell, once after each Windows restart:

   ```powershell
   Get-NetIPInterface -AddressFamily IPv4 |
       Where-Object InterfaceAlias -match 'WSL|Default Switch' |
       Set-NetIPInterface -Forwarding Enabled
   ```

3. Build it, from WSL. Give the ISO's Windows path:

   ```bash
   git clone https://github.com/libre-devops/vagrant-boxes.git && cd vagrant-boxes
   WINDOWS_ISO='C:\ISOs\Win11.iso' just build windows-11
   ```

4. Add it to Vagrant, then test it. The test starts two VMs and destroys them:

   ```bash
   just add windows-11
   just test-hyperv windows-11
   ```

5. Delete the box file if you need the space. Vagrant has its own copy, and the file is only needed to [share it](#share-it-with-your-team).

| Step | What happens |
|---|---|
| Install | [`New-BoxVm.ps1`](../scripts/windows/New-BoxVm.ps1) makes a VM and installs Windows with an answer file made from [`autounattend.xml.j2`](../packaging/autounattend.xml.j2). Its last act is to turn WinRM on. |
| Configure | Ansible runs [`libre_devops.vagrant_box_windows`](https://github.com/libre-devops/ansible-role-vagrant-box-windows) from WSL: updates, OpenSSH, the answers for each VM's first boot, clean-up, then Sysprep. |
| Pack | [`Save-BoxVm.ps1`](../scripts/windows/Save-BoxVm.ps1) compacts the disk and packs the box. |

The box, its SHA-256 and the working files are under `%USERPROFILE%\HyperV\vagrant-boxes`. Set `BOX_BUILD_FOLDER` to another Windows path to use a different drive. The build VM, its disk and the copy of the answer file are removed at the end, pass or fail. Expect an hour or more, most of it Windows Update.

## Use it

From Windows, in a folder of its own:

```ruby
Vagrant.configure("2") do |config|
  config.vm.box = "libre-devops/windows-11"
  config.vm.hostname = "win11-dev"

  config.vm.provider "hyperv" do |hyperv|
    hyperv.vmname = "win11-dev"
    hyperv.memory = 8192
    hyperv.cpus = 4
  end

  config.vm.provision "shell", inline: <<~POWERSHELL
    New-Item -ItemType Directory -Force C:/tools | Out-Null
  POWERSHELL
end
```

| Command | What it does |
|---|---|
| `vagrant up --provider hyperv` | Makes and starts the VM. |
| `vagrant winrm --command 'Get-Service sshd'` | Runs a command in it. |
| `vmconnect localhost win11-dev` | Opens its console. Sign in as `vagrant`, password `vagrant`. |
| `vagrant destroy` | Removes the VM. The box stays. |

The first `vagrant up` finishes Windows' setup, so it takes three to five minutes. Windows 11 may install an update and restart as part of it. Vagrant connects once Windows has signed `vagrant` in by itself, which it does that one time only.

Shell provisioners run elevated.

## What is in it

| What | Detail |
|---|---|
| Edition | `windows-11`: Windows 11 Pro, not activated. The build uses Microsoft's published setup key, which chooses the edition and activates nothing. `windows-server-2025`: Windows Server 2025 Standard, evaluation, with the desktop. |
| Account | `vagrant`, password `vagrant`, a local administrator. On Windows Server, the built-in `Administrator` has the same password. |
| Remoting | WinRM, which Vagrant uses, and OpenSSH with PowerShell as its shell and Vagrant's well-known keys. Both take connections from the VM's own subnet and the private address ranges. |
| Identity | Each VM gets its own name and SID on its first boot. `config.vm.hostname` works. |
| Defender | On, with the platform and definitions from the build. Not onboarded to Defender for Endpoint, so a VM can be. |
| Windows Update | On. |
| Language | English (United States) with United Kingdom formats, keyboard and time zone. |

The boxes have no virtual TPM. Features that need one, such as BitLocker with a TPM protector or Windows Hello for Business, do not work in them.

Their password is published. Keep the VMs on a private switch, and do not forward ports to them.

## Windows Server: evaluation and licensed media

The box is built from Microsoft's evaluation media. A new VM has 10 days to activate over the internet, which gives it 180 days. To activate it on the first `vagrant up`:

```ruby
config.vm.provision "shell", inline: "cscript.exe //nologo C:/Windows/System32/slmgr.vbs /ato"
```

An evaluation VM is for testing. When its time is up, destroy it and make a new one.

The build uses the evaluation's last licence reset, so Sysprep fails with `0xc004d307` in a VM made from the box. To make an image with more in it, [add it to the build](#change-it).

To build from licensed media instead, put [Microsoft's setup key for Windows Server 2025 Standard](https://learn.microsoft.com/windows-server/get-started/kms-client-activation-keys) in `setup_key` in [`box.yml`](../boxes/windows-server-2025/box.yml), and give the build that ISO. If Setup stops to ask which edition to install, `edition` there does not match the name on your ISO. Only the evaluation media, and only the edition with the desktop, has been tested.

## Keep it up to date

Rebuild the box when its updates are too old to be useful, for example each month. Raise `version` in its `box.yml` first, and its row in the README and entry in the changelog, so Vagrant keeps the two apart. Then:

```bash
WINDOWS_ISO='C:\ISOs\Win11.iso' just build windows-11
just add windows-11
```

Existing VMs keep using the version they were made from. Destroy them, then `vagrant box prune` removes the old version and frees its space.

## Change it

| To change | Where |
|---|---|
| Memory, processors and disk of a VM | `box.yml`, or a Vagrantfile for the first two |
| Edition | `edition` and `setup_key` in `box.yml` |
| Language, keyboard and time zone | `packaging/autounattend.xml.j2` for the build, and `vagrant_box_windows_locale`, `vagrant_box_windows_ui_language` and `vagrant_box_windows_time_zone` in [`ansible/windows.yml`](../ansible/windows.yml) for each VM |
| Updates, OpenSSH and who may connect | The role's [variables](https://github.com/libre-devops/ansible-role-vagrant-box-windows#role-variables), in `ansible/windows.yml` |
| Software in every VM | A provisioner in your Vagrantfile. Something large that every VM needs can be a role in `ansible/windows.yml`, before `libre_devops.vagrant_box_windows`, whose last step is Sysprep. |

## Share it with your team

If your organisation's licences cover it, put the box on a web server only your organisation can reach:

1. Write its catalogue, giving the address the files will have:

   ```bash
   just catalogue windows-11 https://boxes.example.com
   ```

2. Copy `output/windows-11/windows-11.json` and the box file to the server. It must serve the catalogue as `application/json`.
3. Point Vagrantfiles at it:

   ```ruby
   config.vm.box = "libre-devops/windows-11"
   config.vm.box_url = "https://boxes.example.com/windows-11.json"
   ```

## If something goes wrong

Put `KEEP=1` before `just build` to keep the VM after a failure, and look at it with `vmconnect localhost ldo-build-win`. Remove it before you build again.

| What you see | Why, and what to do |
|---|---|
| `WSL cannot reach the VM` | Windows is not forwarding between WSL and the Default Switch. Do step 2 again: Windows forgets it when it restarts. |
| `A VM called ldo-build-win is already here` | An earlier build was kept, or stopped part way. Run `Stop-VM ldo-build-win -TurnOff` and `Remove-VM ldo-build-win`, then delete the `work` folder beside the box file. |
| `was not ready within 90 minutes` | Setup stopped, and the console shows where. Check that the ISO is x64 and has the edition in `box.yml`. |
| The build waits a long time on "Install every update" | Normal: Windows downloads and installs everything since the ISO was made, and restarts several times. |
| A new Windows 11 VM takes up to four minutes longer than usual to come up | The app that runs Windows' setup failed, which happens on about one new VM in 20, and the box ran setup again. There is nothing to do. `C:\Windows\Setup\Scripts\Watch-FirstBoot.log` in the VM shows it. |
| A new Windows 11 VM stops at "Why did my PC restart?" | The same failure, in a box built with `vagrant_box_windows` 1.1.0 or earlier. Run `vagrant destroy`, then `vagrant up`, and build the box again when you can. |
| Vagrant says it needs administrator rights for Hyper-V | Your account is not in `Hyper-V Administrators` yet. Sign out and in again after joining. |

## Licensing

You need a Windows licence for the VMs you run. Check that yours covers virtual machines, and do not share the box file outside it.
