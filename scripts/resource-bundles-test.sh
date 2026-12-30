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
expected=$'Phosphor_PhosphorCore\nPhosphor_Phosphor'
[[ "$names" == "$expected" ]] || fail "expected both resource bundles, got: $names"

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
# It belongs in Contents/Resources. The app root is not a signed location.
single="$root/single"
mkdir -p "$single/Phosphor_PhosphorCore.bundle" "$single/Phosphor_Phosphor.bundle"
printf '{"window":"7d"}\n' > "$single/Phosphor_PhosphorCore.bundle/PRRankSnapshot.json"
printf 'RIFF' > "$single/Phosphor_Phosphor.bundle/silence.wav"
app="$root/App.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
install_resource_bundles "$single" "$app"
[[ -f "$app/Contents/Resources/Phosphor_PhosphorCore.bundle/PRRankSnapshot.json" ]] \
  || fail "native bundle missing snapshot in Contents/Resources"
[[ -f "$app/Contents/Resources/Phosphor_Phosphor.bundle/silence.wav" ]] \
  || fail "native bundle missing the Phosphor resource bundle"
[[ ! -e "$app/Phosphor_PhosphorCore.bundle" ]] \
  || fail "bundle was copied to the app root, which codesign will not seal"
[[ ! -e "$app/Phosphor_Phosphor.bundle" ]] \
  || fail "Phosphor bundle was copied to the app root"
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
for arch in arm64-apple-macosx x86_64-apple-macosx; do
  mkdir -p "$root/.build/$arch/release/Phosphor_Phosphor.bundle/Contents/Resources"
  printf 'RIFF' > "$root/.build/$arch/release/Phosphor_Phosphor.bundle/Contents/Resources/silence.wav"
done
install_resource_bundles "$root/.build/apple/Products/Release" "$app"
dest="$app/Contents/Resources/Phosphor_PhosphorCore.bundle"
[[ -f "$dest/Contents/Resources/PRRankSnapshot.json" ]] \
  || fail "universal build did not keep the Mac bundle layout"
[[ -f "$dest/Contents/Info.plist" ]] \
  || fail "universal build dropped Contents/Info.plist"
[[ -f "$app/Contents/Resources/Phosphor_Phosphor.bundle/Contents/Resources/silence.wav" ]] \
  || fail "universal build dropped Phosphor_Phosphor.bundle"
[[ ! -e "$app/Phosphor_PhosphorCore.bundle" ]] \
  || fail "universal bundle was copied to the app root"
rm -rf "$app/Contents/Resources/Phosphor_Phosphor.bundle"
if check_resource_bundles "$app"; then
  fail "check passed with Phosphor_Phosphor.bundle removed"
fi

# Missing from the app: the guard fails.
rm -rf "$app/Contents/Resources/Phosphor_PhosphorCore.bundle"
if check_resource_bundles "$app"; then
  fail "check passed with the Resources bundle removed"
fi

# Missing from the build products: install fails.
rm -rf "$root/.build"
if install_resource_bundles "$root/.build/apple/Products/Release" "$app"; then
  fail "install passed with no built bundle"
fi

echo "✓ resource bundle install (Resources and app root, native and universal)"
