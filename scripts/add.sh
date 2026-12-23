#!/usr/bin/env bash
# From WSL, adds a built box to Vagrant on Windows, with its name and version. A Linux box is read
# from where it was packed, in WSL; a Windows one from where it was built, on the Windows side.
#
# Usage: scripts/add.sh <box> [-Force]

set -euo pipefail

box=${1:?usage: add.sh <box> [-Force]}
shift

repo=$(cd -- "$(dirname -- "$0")/.." && pwd)
boxes=(uv run --quiet --no-sync "$repo/scripts/boxes.py")
# shellcheck source=scripts/host.sh
source "$repo/scripts/host.sh"

version=$("${boxes[@]}" get "$box" version)
file="$box-$version-hyperv-amd64.box"
if [[ $("${boxes[@]}" get "$box" family) == linux ]]; then
	source_win=$(wslpath -w "$repo/output/$box/$file")
else
	source_win="$folder_win\\$file"
fi
on_host Add-Box.ps1 -BoxFile "$source_win" -Name "$("${boxes[@]}" get "$box" box)" -Version "$version" \
	-CatalogueFile "$folder_win\\$box.json" "$@"
