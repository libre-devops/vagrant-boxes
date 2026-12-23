#!/usr/bin/env bash
# Runs `packer validate` on the box template, with stand-ins for what a build makes.

set -euo pipefail

repo=$(cd -- "$(dirname -- "$0")/.." && pwd)
export PATH="$repo/.venv/bin:$repo/.cache/packer-images/.tools/bin:$PATH"
export ANSIBLE_CONFIG="$repo/ansible.cfg"

workdir=$(mktemp -d)
trap 'rm -rf -- "$workdir"' EXIT
ssh-keygen -q -t ed25519 -N '' -C validate -f "$workdir/build_key"
touch "$workdir/golden.qcow2"
echo '{}' >"$workdir/box-vars.json"

"$repo/scripts/retry.sh" 3 20 packer init "$repo/packer"
packer validate \
	-var box_name=validate \
	-var golden_image="$workdir/golden.qcow2" \
	-var golden_image_checksum="sha256:$(sha256sum "$workdir/golden.qcow2" | cut -d' ' -f1)" \
	-var golden_ansible_dir="$repo/.cache/packer-images/ansible" \
	-var disk_size=64G \
	-var box_vars_file="$workdir/box-vars.json" \
	-var output_directory="$workdir/out" \
	-var ssh_public_key="$(cat "$workdir/build_key.pub")" \
	-var ssh_private_key_file="$workdir/build_key" \
	"$repo/packer"
