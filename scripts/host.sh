# shellcheck shell=bash
# Sourced by the scripts that use Windows from WSL, which set repo to this repository's folder.
: "${repo:?}"

command -v powershell.exe >/dev/null || {
	echo "$(basename -- "$0"): this needs WSL on a Hyper-V host" >&2
	exit 2
}

# Where Windows boxes are built and tests run, as a Windows path and as WSL's path to it.
folder_win=${BOX_BUILD_FOLDER:-$(cd /mnt/c && cmd.exe /c 'echo %USERPROFILE%' 2>/dev/null | tr -d '\r')\\HyperV\\vagrant-boxes}
folder=$(wslpath -u "$folder_win")
mkdir -p -- "$folder/scripts"
cp -- "$repo"/scripts/windows/*.ps1 "$folder/scripts/"

# Runs a script from scripts/windows on the host, from a copy, since Windows' execution policy
# refuses scripts on WSL's own file system.
on_host() {
	local script=$1
	shift
	(cd /mnt/c && powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$folder_win\\scripts\\$script" "$@") | tr -d '\r'
}
