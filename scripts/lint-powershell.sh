#!/usr/bin/env bash
# Runs PSScriptAnalyzer over every PowerShell script, in the Libre DevOps powershell container image
# pinned in versions.yml, so neither CI nor a workstation has to install PowerShell.

set -euo pipefail

repo=$(cd -- "$(dirname -- "$0")/.." && pwd)
engine=$(command -v podman || command -v docker) || {
	echo "lint-powershell.sh: needs podman or docker" >&2
	exit 2
}
image=$(sed -n 's/^  powershell: //p' "$repo/versions.yml")

"$repo/scripts/retry.sh" 3 20 "$engine" pull --quiet "$image" >/dev/null
"$engine" run --rm --volume "$repo:/work:ro" --security-opt label=disable "$image" pwsh -NoProfile -Command '
	$found = Get-ChildItem -Path /work/scripts, /work/boxes -Recurse -Filter *.ps1 |
		ForEach-Object { Invoke-ScriptAnalyzer -Path $_.FullName -Settings /work/PSScriptAnalyzerSettings.psd1 }
	$found | Format-Table -AutoSize -Wrap ScriptName, Line, Severity, RuleName, Message | Out-String -Width 200
	exit [int] [bool] $found
'
echo "PSScriptAnalyzer found nothing"
