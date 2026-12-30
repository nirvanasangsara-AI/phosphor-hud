#!/usr/bin/env bash
# The tag workflow publishes whatever is at the top of packaging/github-release.md.
# That first section must name the VERSION file and the current public latest.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="$(tr -d '[:space:]' < VERSION)"
NOTES="packaging/github-release.md"
PUBLIC_LATEST="0.4.37"

if [[ ! -f "$NOTES" ]]; then
  echo "error: $NOTES is missing" >&2
  exit 1
fi

HEAD="$(awk 'NF { print; n++ } n == 8 { exit }' "$NOTES")"
if ! grep -q "Phosphor ${VERSION}" <<<"$HEAD"; then
  echo "error: $NOTES must start with Phosphor ${VERSION}" >&2
  echo "$HEAD" >&2
  exit 1
fi
if ! grep -q "public latest stays ${PUBLIC_LATEST}" <<<"$HEAD"; then
  echo "error: $NOTES must say the public latest stays ${PUBLIC_LATEST}" >&2
  echo "$HEAD" >&2
  exit 1
fi
if grep -Eq 'public latest stays 0\.4\.15|The public latest release stays 0\.4\.10' <<<"$HEAD"; then
  echo "error: $NOTES still claims a stale public latest" >&2
  exit 1
fi
echo "release notes start with Phosphor ${VERSION}; public latest stays ${PUBLIC_LATEST}"
