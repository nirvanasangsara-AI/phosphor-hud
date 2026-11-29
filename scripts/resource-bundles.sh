#!/usr/bin/env bash
# Copies SwiftPM resource bundles into a Mac app and refuses to ship without them.
#
# Bundle.module, for the accessor that fatals with "unable to find bundle named …",
# looks in this order:
#   1. Bundle.main.resourceURL  → Phosphor.app/Contents/Resources/<Package>_<Target>.bundle
#   2. the class bundle's resource URL (the same Resources dir for this executable)
#   3. Bundle.main.bundleURL    → Phosphor.app/<Package>_<Target>.bundle
# The first hit wins, so the bundle belongs in Contents/Resources.
#
# A universal build's --show-bin-path directory holds the lipo'd executable and
# often omits the bundle. The same bundle is in each arch's release directory.
# This script copies every one it finds, then fails if Package.swift still
# expects a bundle that is not inside the app.
set -euo pipefail

REPO="${PHOSPHOR_REPO:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"

expected_bundle_names() {
  REPO="$REPO" python3 - <<'PY'
import os, re
from pathlib import Path
text = Path(os.environ["REPO"], "Package.swift").read_text()
pkg = re.search(r'Package\(\s*name:\s*"([^"]+)"', text)
if not pkg:
    raise SystemExit("error: Package.swift has no package name")
package = pkg.group(1)
for kind, name, body in re.findall(
    r'\.(target|executableTarget)\(\s*name:\s*"([^"]+)"(.*?)\)\s*,',
    text,
    flags=re.S,
):
    resources = re.search(r'resources:\s*\[(.*?)\]', body, flags=re.S)
    if not resources:
        continue
    if not re.search(r'\.(copy|process)\s*\(', resources.group(1)):
        continue
    print(f"{package}_{name}")
PY
}

# Print the built bundle directory for one name, or nothing.
find_built_bundle() {
  local name="$1" bin_dir="$2" candidate found
  local -a candidates=("$bin_dir/$name.bundle")
  if [[ -d "$REPO/.build" ]]; then
    while IFS= read -r candidate; do
      candidates+=("$candidate")
    done < <(find "$REPO/.build" -type d -name "$name.bundle" \
      \( -path '*/release/*' -o -path '*/Release/*' \) -print)
  fi
  for candidate in "${candidates[@]}"; do
    if [[ -d "$candidate" ]]; then
      echo "$candidate"
      return 0
    fi
  done
  return 1
}

copy_tree() {
  local src="$1" dest="$2"
  rm -rf "$dest"
  if command -v ditto >/dev/null 2>&1; then
    ditto "$src" "$dest"
  else
    mkdir -p "$(dirname "$dest")"
    cp -R "$src" "$dest"
  fi
}

# Fail unless every expected bundle is a non-empty Contents/Resources bundle.
# `swift build` on one arch writes a flat bundle (Info.plist at the top).
# `swift build --arch arm64 --arch x86_64` uses the Xcode backend and writes a
# Mac bundle (Contents/Info.plist and Contents/Resources/<file>).
check_resource_bundles() {
  local app="$1" name bundle extra missing=0
  if [[ ! -d "$app" ]]; then
    echo "error: missing app at $app" >&2
    return 1
  fi
  while IFS= read -r name; do
    [[ -z "$name" ]] && continue
    bundle="$app/Contents/Resources/$name.bundle"
    if [[ ! -d "$bundle" ]]; then
      echo "error: $bundle is missing. Bundle.module looks in Contents/Resources." >&2
      missing=1
      continue
    fi
    if [[ ! -f "$bundle/Info.plist" && ! -f "$bundle/Contents/Info.plist" ]]; then
      echo "error: $bundle has no Info.plist" >&2
      missing=1
    fi
    extra="$(find "$bundle" -type f ! -name Info.plist -print -quit)"
    if [[ -z "$extra" ]]; then
      echo "error: $bundle has no resource files" >&2
      missing=1
    fi
  done < <(expected_bundle_names)
  if ! expected_bundle_names | grep -q .; then
    echo "error: Package.swift declares no resource bundles to install" >&2
    return 1
  fi
  return "$missing"
}

install_resource_bundles() {
  local bin_dir="$1" app="$2" name src dest
  mkdir -p "$app/Contents/Resources"
  while IFS= read -r name; do
    [[ -z "$name" ]] && continue
    if ! src="$(find_built_bundle "$name" "$bin_dir")"; then
      echo "error: swift build did not produce $name.bundle (looked in $bin_dir and .build release dirs)" >&2
      return 1
    fi
    dest="$app/Contents/Resources/$name.bundle"
    copy_tree "$src" "$dest"
    echo "• resource bundle Contents/Resources/$name.bundle"
  done < <(expected_bundle_names)
  check_resource_bundles "$app"
}

main() {
  local cmd="${1:-}"
  case "$cmd" in
    copy)
      [[ $# -eq 3 ]] || { echo "usage: resource-bundles.sh copy BIN_DIR APP" >&2; return 2; }
      install_resource_bundles "$2" "$3"
      ;;
    check)
      [[ $# -eq 2 ]] || { echo "usage: resource-bundles.sh check APP" >&2; return 2; }
      check_resource_bundles "$2"
      ;;
    *)
      echo "usage: resource-bundles.sh copy BIN_DIR APP | check APP" >&2
      return 2
      ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  main "$@"
fi
