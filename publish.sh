#!/bin/bash
# Upload one version: code + build. Run after tests, export and pack.py.
# Usage: bash publish.sh 0.3.0 "What changed"
set -euo pipefail
cd "$(dirname "$0")"
export PATH="$PATH:/c/Program Files/GitHub CLI"
V="v${1:?version, e.g. 0.3.0}"; NOTES="${2:?what changed}"
ZIP=export/RidgelineCommand.zip
[ -f "$ZIP" ] || { echo "no build zip"; exit 1; }
[ "$ZIP" -nt export/RidgelineCommand.exe ] || { echo "zip is older than the exe: run pack.py"; exit 1; }
if [ -n "$(find rg/scripts rg/config rg/audio rg/main.tscn rg/project.godot -type f -newer export/RidgelineCommand.exe | head -1)" ]; then
  echo "game files are newer than the exe: export again"; exit 1; fi
if gh release view "$V" >/dev/null 2>&1; then echo "$V is already released"; exit 1; fi
git add -A
git diff --cached --quiet || git commit -q -m "Ridgeline Command $V" -m "$NOTES" -m "Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>"
git rev-parse -q --verify "refs/tags/$V" >/dev/null || git tag -a "$V" -m "$NOTES"
[ "$(git rev-parse "$V^{commit}")" = "$(git rev-parse HEAD)" ] || { echo "$V points at another commit"; exit 1; }
git push -q origin main "$V"
gh release create "$V" "$ZIP" --verify-tag --title "Ridgeline Command $V" --notes "$NOTES"
