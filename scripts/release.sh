#!/usr/bin/env bash
# Start the existing Mac release workflow and update its package on success.
# Usage: scripts/release.sh patch|minor|major|vX.Y.Z "Release notes"
set -euo pipefail

repo=compilererrors/RazeCLI
if [[ $# != 2 || ! "$1" =~ ^(patch|minor|major|v[0-9]+\.[0-9]+\.[0-9]+)$ || ! "$2" =~ [^[:space:]] ]]; then
    echo 'Usage: scripts/release.sh patch|minor|major|vX.Y.Z "Release notes"' >&2
    exit 2
fi
input="bump=$1"
if [[ $1 == v* ]]; then input="tag=$1"; fi
url=$(gh workflow run release-manual.yml --repo "$repo" --ref main \
    -f "$input" -f "changes=$2" -f run_tests=true -f publish=true)
echo "$url"
if [[ ! "$url" =~ ^https://github.com/compilererrors/RazeCLI/actions/runs/([0-9]+)$ ]]; then
    echo "Missing run URL. Check Actions before retrying." >&2
    exit 1
fi
id=${BASH_REMATCH[1]}
# Wait only for this release. Never infer its tag from another run or a newer release.
gh run watch "$id" --repo "$repo" --exit-status --compact --interval 30
tag=$(gh run view "$id" --repo "$repo" --json jobs \
    --jq '.jobs[] | select(.conclusion == "success" and (.name | startswith("Publish "))) | .name | ltrimstr("Publish ")')
[[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Missing published tag." >&2; exit 1; }
gh workflow run update.yml --repo compilererrors/homebrew-tap --ref main \
    -f project=RazeCLI -f "tag=$tag" ||
    { echo "Release published. Retry only the Homebrew update for RazeCLI $tag." >&2; exit 1; }
