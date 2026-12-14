#!/usr/bin/env bash
# Build the submission archive BC2025025_OSLab_Project.zip
#
# Contents: source code (git-tracked files), documentation and the
# presentation slides from deliverables/.
set -euo pipefail
cd "$(dirname "$0")/.."

ROLL="BC2025025"
NAME="${ROLL}_OSLab_Project"
OUT="$PWD/${NAME}.zip"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

mkdir -p "$STAGE/$NAME"
git archive --format=tar HEAD | tar -x -C "$STAGE/$NAME"

if [[ -d deliverables ]]; then
    cp -r deliverables/. "$STAGE/$NAME/deliverables/" 2>/dev/null || true
fi

rm -f "$OUT"
if command -v zip >/dev/null; then
    (cd "$STAGE" && zip -qr "$OUT" "$NAME")
else
    # no zip tool installed: Python's zipfile keeps the Unix permissions too
    (cd "$STAGE" && python3 -m zipfile -c "$OUT" "$NAME")
fi
echo "Created $OUT"
python3 -m zipfile -l "$OUT" | wc -l | xargs echo "files:"
