#!/usr/bin/env bash
# Exercises resource-bundle install without a Mac or a Swift toolchain.
# A universal product dir often has the binary and not the bundle; the arch
# release dirs have it. The installed bundle must land in Contents/Resources.
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck source=scripts/resource-bundles.sh
source scripts/resource-bundles.sh

fail() { echo "resource-bundles-test: $*" >&2; exit 1; }

names="$(expected_bundle_names)"
[[ "$names" == "Phosphor_PhosphorCore" ]] || fail "expected Phosphor_PhosphorCore, got: $names"

root="$(mktemp -d "${TMPDIR:-/tmp}/phosphor-bundles.XXXXXX")"
trap 'rm -rf "$root"' EXIT
REPO="$root"
mkdir -p "$root"
cp Package.swift "$root/Package.swift"

seed_bundle() {
  local dir="$1"
  mkdir -p "$dir"
  printf 'plist' > "$dir/Info.plist"
  printf '{"window":"7d"}\n' > "$dir/PRRankSnapshot.json"
}

# Xcode's universal backend nests the plist and the resource.
seed_mac_bundle() {
  local dir="$1"
  mkdir -p "$dir/Contents/Resources"
  printf 'plist' > "$dir/Contents/Info.plist"
  printf '{"window":"7d"}\n' > "$dir/Contents/Resources/PRRankSnapshot.json"
}

# Single-arch: the bundle sits next to the binary.
single="$root/single"
seed_bundle "$single/Phosphor_PhosphorCore.bundle"
app="$root/App.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
install_resource_bundles "$single" "$app"
[[ -f "$app/Contents/Resources/Phosphor_PhosphorCore.bundle/PRRankSnapshot.json" ]] \
  || fail "single-arch bundle was not copied into Contents/Resources"
check_resource_bundles "$app"

# Universal: product dir has no bundle; each arch release dir does.
rm -rf "$app"
mkdir -p "$app/Contents/Resources" \
  "$root/.build/apple/Products/Release" \
  "$root/.build/arm64-apple-macosx/release" \
  "$root/.build/x86_64-apple-macosx/release"
printf 'macho' > "$root/.build/apple/Products/Release/Phosphor"
seed_mac_bundle "$root/.build/arm64-apple-macosx/release/Phosphor_PhosphorCore.bundle"
seed_mac_bundle "$root/.build/x86_64-apple-macosx/release/Phosphor_PhosphorCore.bundle"
install_resource_bundles "$root/.build/apple/Products/Release" "$app"
[[ -f "$app/Contents/Resources/Phosphor_PhosphorCore.bundle/Contents/Resources/PRRankSnapshot.json" ]] \
  || fail "universal build did not keep the Mac bundle layout"
[[ -f "$app/Contents/Resources/Phosphor_PhosphorCore.bundle/Contents/Info.plist" ]] \
  || fail "universal build dropped Contents/Info.plist"

# Missing from the app: the guard fails.
rm -rf "$app/Contents/Resources/Phosphor_PhosphorCore.bundle"
if check_resource_bundles "$app"; then
  fail "check passed with the bundle removed"
fi

# Missing from the build products: install fails.
rm -rf "$root/.build"
if install_resource_bundles "$root/.build/apple/Products/Release" "$app"; then
  fail "install passed with no built bundle"
fi

echo "✓ resource bundle install (Contents/Resources, single-arch and universal)"
