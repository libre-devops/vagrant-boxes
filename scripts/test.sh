#!/usr/bin/env bash
# Checks a packed Linux box: starts the libvirt box's own disk under QEMU, signs in as Vagrant does,
# and runs the Testinfra checks in tests/box. `just package` has already checked the Hyper-V box's disk holds the
# same data; Hyper-V itself needs a Windows host (scripts/windows/Test-Box.ps1).
#
# Usage: scripts/test.sh <box>
#
# Set KEEP=1 to leave the VM running afterwards, pass or fail, with the SSH command printed.

set -euo pipefail

box=${1:?usage: test.sh <box>}

repo=$(cd -- "$(dirname -- "$0")/.." && pwd)
export PATH="$repo/.venv/bin:$PATH"
boxes=(uv run --quiet --no-sync "$repo/scripts/boxes.py")
version=$("${boxes[@]}" get "$box" version)
file="$repo/output/$box/$box-$version-libvirt-amd64.box"
accelerator=${PKR_VAR_accelerator:-kvm}
firmware_code=${PKR_VAR_efi_firmware_code:-/usr/share/OVMF/OVMF_CODE_4M.fd}
firmware_vars=${PKR_VAR_efi_firmware_vars:-/usr/share/OVMF/OVMF_VARS_4M.fd}

[[ -f $file ]] || {
	echo "test.sh: $file does not exist: run just package $box first" >&2
	exit 1
}

workdir=$(mktemp -d -p "$repo/output/$box")
qemu_pid=
cleanup() {
	if [[ ${KEEP:-0} == 1 && -n $qemu_pid ]]; then
		echo "KEEP=1: the VM is still running. Connect with:" >&2
		echo "  ssh -F $workdir/ssh_config box" >&2
		echo "Stop it with: kill $qemu_pid && rm -rf -- $workdir" >&2
		return
	fi
	if [[ -n $qemu_pid ]] && kill -0 "$qemu_pid" 2>/dev/null; then
		kill "$qemu_pid"
		# It holds the disk open until it has gone.
		timeout 30 tail --pid="$qemu_pid" -f /dev/null || true
	fi
	rm -rf -- "$workdir"
}
trap cleanup EXIT

(cd -- "$(dirname -- "$file")" && sha256sum --quiet --check "$(basename -- "$file").sha256")
tar --extract --file "$file" --directory "$workdir"
qemu-img create -q -f qcow2 -b "$workdir/box.img" -F qcow2 "$workdir/disk.qcow2"
cp -- "$firmware_vars" "$workdir/efivars.fd"
port=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
cpu=host
[[ $accelerator == kvm ]] || cpu=max

# No seed disc: a box has to start by itself, as it does under a hypervisor that gives it none.
qemu-system-x86_64 \
	-machine "q35,accel=$accelerator" -cpu "$cpu" -smp 2 -m 4096 \
	-drive "if=pflash,format=raw,readonly=on,file=$firmware_code" \
	-drive "if=pflash,format=raw,file=$workdir/efivars.fd" \
	-drive "file=$workdir/disk.qcow2,if=virtio,format=qcow2" \
	-netdev "user,id=net0,hostfwd=tcp:127.0.0.1:$port-:22" -device virtio-net-pci,netdev=net0 \
	-display none -serial "file:$repo/output/$box/console.log" \
	-daemonize -pidfile "$workdir/qemu.pid"
qemu_pid=$(cat "$workdir/qemu.pid")

# Vagrant's own well-known key, which every box accepts until the first `vagrant up` replaces it.
"$repo/scripts/retry.sh" 5 10 curl -fsSL -o "$workdir/vagrant_key" https://raw.githubusercontent.com/hashicorp/vagrant/v2.4.9/keys/vagrant.key.ed25519
chmod 600 "$workdir/vagrant_key"
cat >"$workdir/ssh_config" <<CONFIG
Host box
  HostName 127.0.0.1
  Port $port
  User vagrant
  IdentityFile $workdir/vagrant_key
  IdentitiesOnly yes
  BatchMode yes
  ConnectTimeout 5
  LogLevel ERROR
  StrictHostKeyChecking no
  UserKnownHostsFile /dev/null
CONFIG

echo "Waiting for SSH on 127.0.0.1:$port" >&2
for _ in $(seq 1 60); do
	if ssh -F "$workdir/ssh_config" box true 2>/dev/null; then
		break
	fi
	sleep 5
done
ssh -F "$workdir/ssh_config" box true

pytest "$repo/tests/box/test_linux.py" --box "$box" --verbose --durations 5 --junit-xml "$repo/output/$box/test-qemu.xml" \
	--hosts ssh://box --ssh-config "$workdir/ssh_config"
echo "$box $version passed" >&2
