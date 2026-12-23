#!/usr/bin/env bash
# Brings a packed Linux box up with Vagrant on libvirt, checks it and destroys it, in a container
# that has both. Needs podman and KVM. tests/libvirt/test.sh has the checks.
#
# Usage: scripts/test-libvirt.sh <box>

set -euo pipefail

box=${1:?usage: test-libvirt.sh <box>}

repo=$(cd -- "$(dirname -- "$0")/.." && pwd)
boxes=(uv run --quiet --no-sync "$repo/scripts/boxes.py")
[[ $("${boxes[@]}" get "$box" family) != windows ]] || {
	echo "test-libvirt.sh: $box is a Windows box, for Hyper-V only" >&2
	exit 2
}

"${boxes[@]}" catalogue "$box" --base-url '' >/dev/null
image=localhost/libre-devops/vagrant-libvirt-test
"$repo/scripts/retry.sh" 3 20 podman build --quiet --tag "$image" "$repo/tests/libvirt" >/dev/null

# Privileged within a rootless container: root of its own network and mounts, not of this machine.
# The box is read where the catalogue says it is.
podman run --rm --privileged --device /dev/kvm --device /dev/net/tun --group-add keep-groups \
	--volume "$repo/output/$box:$repo/output/$box:ro" "$image" \
	"$repo/output/$box/$box.json" "libre-devops/$box" "$("${boxes[@]}" get "$box" version)"
