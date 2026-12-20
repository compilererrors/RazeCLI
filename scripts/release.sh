#!/usr/bin/env bash
# Start the existing Mac release workflow and update its package on success.
# Usage: scripts/release.sh patch|minor|major|vX.Y.Z "Release notes"
set -euo pipefail

repo=compilererrors/RazeCLI
if [[ $# != 2 || ! "$1" =~ ^(patch|minor|major|v[0-9]+\.[0-9]+\.[0-9]+)$ || ! "$2" =~ [^[:space:]] ]]; then
    echo 'Usage: scripts/release.sh patch|minor|major|vX.Y.Z "Release notes"' >&2
    exit 2
fi
tap="${HOMEBREW_TAP_DIR:-$(cd "$(dirname "$0")/../.." && pwd)/homebrew-tap}"
[[ -f "$tap/scripts/update.py" ]] ||
    { echo "Set HOMEBREW_TAP_DIR to your trusted tap checkout." >&2; exit 1; }
[[ "$(gh api "repos/$repo" --jq .permissions.admin)" == true ]]
[[ "$(gh api "repos/$repo/immutable-releases" --jq .enabled)" == true ]]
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
verified=$(gh run view "$id" --repo "$repo" --json jobs \
    --jq '.jobs[] | select(.conclusion == "success" and (.name | startswith("Verify draft "))) | .name')
[[ "$verified" =~ ^Verify\ draft\ (v[0-9]+\.[0-9]+\.[0-9]+)\ ([0-9a-f]{40})$ ]] ||
    { echo "Missing verified draft." >&2; exit 1; }
tag=${BASH_REMATCH[1]}
revision=${BASH_REMATCH[2]}
if [[ $1 == v* && $1 != "$tag" ]]; then echo "Unexpected tag." >&2; exit 1; fi

# Only the repository admin can create the tag. Publish the exact draft tested by this run.
draft=$(gh release view "$tag" --repo "$repo" --json isDraft,isPrerelease,tagName,targetCommitish,assets \
    --jq 'select(.isDraft and (.isPrerelease | not) and (.assets | length == 8)) | [.tagName,.targetCommitish] | join(" ")')
[[ "$draft" == "$tag $revision" ]] || { echo "Draft changed." >&2; exit 1; }
gh release edit "$tag" --repo "$repo" --draft=false --latest
[[ "$(gh api "repos/$repo/releases/tags/$tag" --jq .immutable)" == true ]]
[[ "$(gh api "repos/$repo/commits/$tag" --jq .sha)" == "$revision" ]]
python3 -I -B "$tap/scripts/update.py" --project RazeCLI --tag "$tag" --publish ||
    { echo "Release published. Retry only the Homebrew update for RazeCLI $tag." >&2; exit 1; }
