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

# Xcode's universal backend nests the plist and the resource.
seed_mac_bundle() {
  local dir="$1"
  mkdir -p "$dir/Contents/Resources"
  printf 'plist' > "$dir/Contents/Info.plist"
  printf '{"window":"7d"}\n' > "$dir/Contents/Resources/PRRankSnapshot.json"
}

# Native swift build: a flat bundle with the JSON and no Info.plist.
# It must land in Contents/Resources and at the app root, with a plist added
# so Bundle(path:) can open it after the app leaves the build machine.
single="$root/single"
mkdir -p "$single/Phosphor_PhosphorCore.bundle"
printf '{"window":"7d"}\n' > "$single/Phosphor_PhosphorCore.bundle/PRRankSnapshot.json"
app="$root/App.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
install_resource_bundles "$single" "$app"
for dest in \
  "$app/Contents/Resources/Phosphor_PhosphorCore.bundle" \
  "$app/Phosphor_PhosphorCore.bundle"
do
  [[ -f "$dest/PRRankSnapshot.json" ]] || fail "native bundle missing snapshot at $dest"
  [[ -f "$dest/Info.plist" ]] || fail "native bundle was not given an Info.plist at $dest"
done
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
for dest in \
  "$app/Contents/Resources/Phosphor_PhosphorCore.bundle" \
  "$app/Phosphor_PhosphorCore.bundle"
do
  [[ -f "$dest/Contents/Resources/PRRankSnapshot.json" ]] \
    || fail "universal build did not keep the Mac bundle layout at $dest"
  [[ -f "$dest/Contents/Info.plist" ]] \
    || fail "universal build dropped Contents/Info.plist at $dest"
done

# Missing from either lookup path: the guard fails.
rm -rf "$app/Contents/Resources/Phosphor_PhosphorCore.bundle"
if check_resource_bundles "$app"; then
  fail "check passed with the Resources bundle removed"
fi
install_resource_bundles "$root/.build/apple/Products/Release" "$app"
rm -rf "$app/Phosphor_PhosphorCore.bundle"
if check_resource_bundles "$app"; then
  fail "check passed with the app-root bundle removed"
fi

# Missing from the build products: install fails.
rm -rf "$root/.build"
if install_resource_bundles "$root/.build/apple/Products/Release" "$app"; then
  fail "install passed with no built bundle"
fi

echo "✓ resource bundle install (Resources and app root, native and universal)"
