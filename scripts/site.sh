#!/usr/bin/env bash
# Writes the site GitHub Pages serves into output/site: one catalogue for each box, made from the
# catalogue in every release, so deleting a release withdraws that version.
#
# Usage: scripts/site.sh

set -euo pipefail

repo=$(cd -- "$(dirname -- "$0")/.." && pwd)
github=${GITHUB_REPOSITORY:-libre-devops/vagrant-boxes}
work=$(mktemp -d)
trap 'rm -rf -- "${work:?}"' EXIT

gh release list --repo "$github" --exclude-drafts --limit 1000 --json tagName --jq '.[].tagName' >"$work/tags"
while read -r tag; do
	"$repo/scripts/retry.sh" 3 10 gh release download "$tag" --repo "$github" --pattern '*.json' \
		--output "$work/$tag.json" --clobber </dev/null
done <"$work/tags"

rm -rf -- "$repo/output/site"
shopt -s nullglob
uv run --quiet --no-sync "$repo/scripts/boxes.py" site --folder "$repo/output/site" -- "$work"/*.json
