#!/usr/bin/env bash
# Builds one Linux box's disk, into output/<box>/disk, from its golden image.
#
# Usage: scripts/build.sh <box>
#
# Builds the golden image first, with packer-images' own `just build` at the pinned commit, unless
# it is already there from that commit. Then makes an SSH key for this build only and runs the
# Vagrant layer on a copy of the golden disk. `just package` makes the boxes from the result.
#
# If the layer fails it runs again from the start, BUILD_ATTEMPTS times in all (default 2). Set
# BUILD_ATTEMPTS=1 to stop at the first failure while debugging.

set -euo pipefail

box=${1:?usage: build.sh <box>}

repo=$(cd -- "$(dirname -- "$0")/.." && pwd)
golden="$repo/.cache/packer-images"
export PATH="$repo/.venv/bin:$golden/.tools/bin:$PATH"
boxes=(uv run --quiet --no-sync "$repo/scripts/boxes.py")
out="$repo/output/$box/disk"

image=$("${boxes[@]}" get "$box" image)
if ! "${boxes[@]}" golden "$box" >/dev/null; then
	echo "build.sh: building packer-images' $image" >&2
	# Its own environment, not this repository's.
	(cd -- "$golden" && env -u VIRTUAL_ENV just build "$image" qemu)
fi

workdir=$(mktemp -d)
trap 'rm -rf -- "$workdir"' EXIT
ssh-keygen -q -t ed25519 -N '' -C "vagrant-build-$box" -f "$workdir/build_key"
"${boxes[@]}" render "$box" --workdir "$workdir" --ssh-key "$workdir/build_key"

export PACKER_CACHE_DIR="$repo/.cache/packer"
export ANSIBLE_CONFIG="$repo/ansible.cfg"
"$repo/scripts/retry.sh" 3 20 packer init "$repo/packer"

trap 'echo "build.sh: interrupted" >&2; exit 130' INT TERM
attempts=${BUILD_ATTEMPTS:-2}
for ((attempt = 1; ; attempt++)); do
	# Packer refuses to write over an earlier build, or a failed attempt.
	rm -rf -- "$out"
	mkdir -p -- "$(dirname -- "$out")"
	status=0
	packer build -var-file="$workdir/build.pkrvars.json" "$repo/packer" || status=$?
	if ((status == 0)); then
		break
	fi
	if ((attempt >= attempts)); then
		echo "build.sh: the build of $box failed $attempts times" >&2
		exit "$status"
	fi
	echo "build.sh: attempt $attempt of $attempts failed (exit $status); building again in 60s" >&2
	sleep 60
done

echo "Built $out" >&2
