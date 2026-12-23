#!/usr/bin/env bash
# Makes the GitHub release of a packed box: its files, their SHA-256s and its catalogue. The release
# workflow runs this once the box has been built and tested. `gh` uploads to a draft and publishes it
# last, so a release that fails half way is never public.
#
# Usage: scripts/publish.sh <box>

set -euo pipefail

box=${1:?usage: publish.sh <box>}

repo=$(cd -- "$(dirname -- "$0")/.." && pwd)
github=${GITHUB_REPOSITORY:-libre-devops/vagrant-boxes}
boxes=(uv run --quiet --no-sync "$repo/scripts/boxes.py")
tag=$("${boxes[@]}" release-tag "$box")
version=$("${boxes[@]}" get "$box" version)
name=$("${boxes[@]}" get "$box" box)
commit=${GITHUB_SHA:-$(git -C "$repo" rev-parse HEAD)}

cd -- "$repo/output/$box"
sha256sum --check --strict -- *.box.sha256
"${boxes[@]}" catalogue "$box" --base-url "https://github.com/$github/releases/download/$tag"

notes=$(mktemp)
trap 'rm -f -- "$notes"' EXIT
cat >"$notes" <<NOTES
$("${boxes[@]}" get "$box" description).

\`\`\`ruby
config.vm.box = "$name"
config.vm.box_version = "$version"
config.vm.box_url = "https://${github%%/*}.github.io/${github#*/}/$box.json"
\`\`\`

Vagrant checks the SHA-256 of what it downloads. To check that a file was built by this repository's pipeline: \`gh attestation verify <file> --repo $github\`.
NOTES

gh release create "$tag" --repo "$github" --target "$commit" \
	--title "$name $version" --notes-file "$notes" -- *.box *.box.sha256 "$box.json"
