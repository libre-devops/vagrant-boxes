#!/usr/bin/env bash
# From WSL, brings a box up on Hyper-V with Vagrant, checks it and destroys it. Add it first, with
# scripts/add.sh.
#
# Usage: scripts/test-hyperv.sh <box>

set -euo pipefail

box=${1:?usage: test-hyperv.sh <box>}

repo=$(cd -- "$(dirname -- "$0")/.." && pwd)
boxes=(uv run --quiet --no-sync "$repo/scripts/boxes.py")
# shellcheck source=scripts/host.sh
source "$repo/scripts/host.sh"

on_host Test-Box.ps1 -Name "$("${boxes[@]}" get "$box" box)" -Version "$("${boxes[@]}" get "$box" version)" \
	-Family "$("${boxes[@]}" get "$box" family)" -WorkFolder "$folder_win\\test-$box"
