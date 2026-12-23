#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION_FILE="$ROOT_DIR/VERSION"
CHANGELOG_FILE="$ROOT_DIR/CHANGELOG.md"
MODE="${1:-patch}"

if [ ! -f "$VERSION_FILE" ]; then
  echo "0.1.0" > "$VERSION_FILE"
fi

CURRENT="$(tr -d '[:space:]' < "$VERSION_FILE")"
if ! [[ "$CURRENT" =~ ^([0-9]+)\.([0-9]+)\.([0-9]+)$ ]]; then
  echo "Invalid current VERSION '$CURRENT' (expected MAJOR.MINOR.PATCH)" >&2
  exit 1
fi

MAJOR="${BASH_REMATCH[1]}"
MINOR="${BASH_REMATCH[2]}"
PATCH="${BASH_REMATCH[3]}"

case "$MODE" in
  patch)
    NEXT="${MAJOR}.${MINOR}.$((PATCH + 1))"
    ;;
  minor)
    NEXT="${MAJOR}.$((MINOR + 1)).0"
    ;;
  major)
    NEXT="$((MAJOR + 1)).0.0"
    ;;
  *)
    if [[ "$MODE" =~ ^v?([0-9]+\.[0-9]+\.[0-9]+)$ ]]; then
      NEXT="${BASH_REMATCH[1]}"
    else
      echo "Usage: $0 [patch|minor|major|X.Y.Z]" >&2
      exit 1
    fi
    ;;
esac

printf '%s\n' "$NEXT" > "$VERSION_FILE"

if [ -f "$CHANGELOG_FILE" ] && ! grep -q "^## \[$NEXT\]" "$CHANGELOG_FILE"; then
  DATE_STR="$(date -u +%Y-%m-%d)"
  PREV_TAG="$(git -C "$ROOT_DIR" describe --tags --abbrev=0 2>/dev/null || true)"
  if [ -n "$PREV_TAG" ]; then
    NOTES="$(git -C "$ROOT_DIR" log "${PREV_TAG}..HEAD" --pretty=format:'- %s' --no-merges | head -n 20 || true)"
  else
    NOTES="$(git -C "$ROOT_DIR" log -n 10 --pretty=format:'- %s' --no-merges || true)"
  fi
  if [ -z "$NOTES" ]; then
    NOTES="- Maintenance release v${NEXT}."
  fi

  TMP_FILE="$(mktemp)"
  python3 - "$CHANGELOG_FILE" "$TMP_FILE" "$NEXT" "$DATE_STR" "$NOTES" <<'PY'
import sys
from pathlib import Path

changelog = Path(sys.argv[1]).read_text(encoding="utf-8")
out_path = Path(sys.argv[2])
ver, date_str, notes = sys.argv[3], sys.argv[4], sys.argv[5]
section = f"## [{ver}] - {date_str}\n\n### Changed\n{notes}\n\n"

marker = "\n## ["
idx = changelog.find(marker)
if idx != -1:
    updated = changelog[:idx + 1] + section + changelog[idx + 1:]
else:
    updated = changelog.rstrip() + "\n\n" + section
out_path.write_text(updated, encoding="utf-8")
PY
  mv "$TMP_FILE" "$CHANGELOG_FILE"
fi

printf '%s\n' "$NEXT"
