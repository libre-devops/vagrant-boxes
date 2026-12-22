#!/usr/bin/env bash
# Installs the roles and collections requirements.yml pins, and again only when that file changes.
#
# Usage: scripts/galaxy.sh [requirements file] [folder to install in]
#
# --force, because ansible-galaxy leaves a role it finds at another version as it is, and succeeds.

set -euo pipefail

repo=$(cd -- "$(dirname -- "$0")/.." && pwd)
requirements=${1:-$repo/requirements.yml}
target=${2:-$repo/.ansible}
installed="$target/installed-requirements.yml"

if cmp --silent -- "$requirements" "$installed"; then
	exit 0
fi
for kind in role collection; do
	"$repo/scripts/retry.sh" 5 20 uv run --no-sync --project "$repo" ansible-galaxy "$kind" install --force \
		-r "$requirements" -p "$target/${kind}s"
done
cp -- "$requirements" "$installed"
