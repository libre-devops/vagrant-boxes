#!/usr/bin/env bash
# Builds a Windows box on this machine's Hyper-V, from WSL.
#
# Usage: WINDOWS_ISO='C:\path\Win11.iso' scripts/build-windows.sh <box>
#
# Windows PowerShell makes the VM and packs it; Ansible, from here, does everything inside it. Needs
# WSL on the Hyper-V host, an account in Hyper-V Administrators, and forwarding between WSL's switch
# and the Default Switch (docs/hyper-v.md). The build works in BOX_BUILD_FOLDER, by default
# %USERPROFILE%\HyperV\vagrant-boxes, and leaves the box and its SHA-256 there.
#
# The build VM and its work folder are removed at the end, pass or fail. Set KEEP=1 to leave them, for
# looking around after a failure.

set -euo pipefail

box=${1:?usage: build-windows.sh <box>}
iso=${WINDOWS_ISO:?set WINDOWS_ISO to the Windows path of the installation ISO}

repo=$(cd -- "$(dirname -- "$0")/.." && pwd)
export PATH="$repo/.venv/bin:$PATH"
boxes=(uv run --quiet --no-sync "$repo/scripts/boxes.py")
# shellcheck source=scripts/host.sh
source "$repo/scripts/host.sh"
[[ $("${boxes[@]}" get "$box" family) == windows ]] || {
	echo "build-windows.sh: $box is not a Windows box" >&2
	exit 2
}

vm=ldo-build-win
version=$("${boxes[@]}" get "$box" version)
mkdir -p -- "$folder/work"
"${boxes[@]}" answers "$box" "$folder/work/autounattend.xml" --computer-name "$vm"

workdir=$(mktemp -d)
cleanup() {
	rm -rf -- "${workdir:?}"
	if [[ ${KEEP:-0} != 1 ]]; then
		on_host Remove-BoxVm.ps1 -Name "$vm" -WorkFolder "$folder_win\\work"
	fi
}
trap cleanup EXIT

on_host New-BoxVm.ps1 -Name "$vm" -IsoPath "$iso" -AnswerFile "$folder_win\\work\\autounattend.xml" \
	-WorkFolder "$folder_win\\work" -DiskGB "$("${boxes[@]}" get "$box" disk_gb)" | tee "$workdir/new-vm.log"
address=$(sed -n 's/^ADDRESS=//p' "$workdir/new-vm.log")
[[ -n $address ]]

"$repo/scripts/retry.sh" 6 10 timeout 5 bash -c "</dev/tcp/$address/5985" || {
	echo "build-windows.sh: WSL cannot reach the VM at $address: see docs/hyper-v.md, 'Reaching a VM from WSL'" >&2
	exit 1
}

"${boxes[@]}" render "$box" --workdir "$workdir"
cat >"$workdir/inventory.yml" <<INVENTORY
all:
  children:
    windows_build:
      hosts:
        $vm:
          ansible_host: $address
          ansible_connection: ansible.builtin.winrm
          ansible_port: 5985
          ansible_winrm_scheme: http
          ansible_winrm_transport: basic
          ansible_winrm_read_timeout_sec: 120
          ansible_winrm_operation_timeout_sec: 90
          ansible_user: vagrant
          ansible_password: vagrant
INVENTORY
ANSIBLE_CONFIG="$repo/ansible.cfg" ansible-playbook -i "$workdir/inventory.yml" -e "@$workdir/box-vars.json" "$repo/ansible/windows.yml"

"${boxes[@]}" metadata "$box" --provider hyperv --folder "$folder/work/box"
on_host Save-BoxVm.ps1 -Name "$vm" -BoxFolder "$folder_win\\work\\box" -DiskName "$box.vhdx" \
	-BoxFile "$folder_win\\$box-$version-hyperv-amd64.box"
# For `just catalogue`, which reads it from where a Linux box has its own.
mkdir -p -- "$repo/output/$box"
cp -- "$folder/$box-$version-hyperv-amd64.box.sha256" "$repo/output/$box/"
echo "Built $folder_win\\$box-$version-hyperv-amd64.box" >&2
