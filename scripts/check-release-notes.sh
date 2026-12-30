#!/usr/bin/env bash
# packaging/github-release.md is copied onto a tagged GitHub Release.
# README.md ships with the source. Both must read as the public VERSION text.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="$(tr -d '[:space:]' < VERSION)"
NOTES="packaging/github-release.md"
README="README.md"

fail() {
  echo "error: $*" >&2
  exit 1
}

[[ -f "$NOTES" ]] || fail "$NOTES is missing"
[[ -f "$README" ]] || fail "$README is missing"

HEAD="$(awk 'NF { print; n++ } n == 6 { exit }' "$NOTES")"
grep -q "Phosphor ${VERSION}" <<<"$HEAD" || fail "$NOTES must start with Phosphor ${VERSION}"

# These files ship if this version is published. Draft and stale-latest wording does not.
FORBIDDEN='Release candidate|Test build|Not the public latest|public latest stays|public latest release stays|draft candidate|draft build|초안|공개 최신'

if grep -Eiq "$FORBIDDEN" "$NOTES"; then
  echo "error: $NOTES still contains draft, candidate, or stale-latest wording" >&2
  grep -Ein "$FORBIDDEN" "$NOTES" >&2 || true
  exit 1
fi
if grep -Eiq "$FORBIDDEN" "$README"; then
  echo "error: $README still contains draft, candidate, or stale-latest wording" >&2
  grep -Ein "$FORBIDDEN" "$README" >&2 || true
  exit 1
fi

# A published 0.5.0 README must not still present 0.4.1 or 0.4.15 as the current story.
if grep -Eq '^## 0\.4\.(1|15|37)$' "$README"; then
  fail "$README still carries a stale version-history heading"
fi
if grep -Eq '0\.4\.15|0\.4\.10' "$NOTES"; then
  fail "$NOTES still names a stale public version"
fi

echo "release notes and README read as public Phosphor ${VERSION}"
