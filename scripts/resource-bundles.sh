#!/usr/bin/env bash
# Copies SwiftPM resource bundles into a Mac app and refuses to ship without them.
#
# Two accessors are in the wild, and each looks in a different place:
#   Xcode / "unable to find bundle named …" checks Bundle.main.resourceURL first:
#     Phosphor.app/Contents/Resources/<Package>_<Target>.bundle
#   Native swift build (SwiftPM 6) checks Bundle.main.bundleURL only:
#     Phosphor.app/<Package>_<Target>.bundle
#     then the absolute path inside .build, which is gone after you ship the app.
# The same bundle is installed in both places so either accessor finds it.
#
# Native swift build writes no Info.plist unless the package sets
# defaultLocalization. Bundle(path:) then returns nil. A missing plist is filled
# in on the copy; the guard still passes a bundle that is only the JSON.
#
# A universal build's --show-bin-path directory holds the lipo'd executable and
# often omits the bundle. The same bundle is in each arch's release directory.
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

# Where each accessor looks. Both copies have to be present.
bundle_destinations() {
  local app="$1" name="$2"
  printf '%s\n' "$app/Contents/Resources/$name.bundle" "$app/$name.bundle"
}

# Native swift build omits Info.plist. Bundle(path:) needs one or it returns nil
# and the accessor falls through to the .build path, which is not in the app.
ensure_info_plist() {
  local bundle="$1" name="$2" plist
  if [[ -f "$bundle/Info.plist" || -f "$bundle/Contents/Info.plist" ]]; then
    return 0
  fi
  if [[ -d "$bundle/Contents" ]]; then
    plist="$bundle/Contents/Info.plist"
  else
    plist="$bundle/Info.plist"
  fi
  cat > "$plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleIdentifier</key><string>${BUNDLE_ID:-io.github.nirvanasangsara.phosphor}.$name</string>
  <key>CFBundleName</key><string>$name</string>
  <key>CFBundlePackageType</key><string>BNDL</string>
</dict>
</plist>
PLIST
}

# A resource file other than Info.plist. A plist-only directory is not a bundle
# the app can read the snapshot from.
has_resource_file() {
  local bundle="$1"
  [[ -n "$(find "$bundle" -type f ! -name Info.plist -print -quit)" ]]
}

# Fail unless every expected bundle is installed for both accessors and holds a resource file.
check_resource_bundles() {
  local app="$1" name dest missing=0
  if [[ ! -d "$app" ]]; then
    echo "error: missing app at $app" >&2
    return 1
  fi
  while IFS= read -r name; do
    [[ -z "$name" ]] && continue
    while IFS= read -r dest; do
      if [[ ! -d "$dest" ]]; then
        echo "error: $dest is missing. Bundle.module looks in Contents/Resources and at the app root." >&2
        missing=1
        continue
      fi
      if ! has_resource_file "$dest"; then
        echo "error: $dest has no resource files" >&2
        missing=1
      fi
    done < <(bundle_destinations "$app" "$name")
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
    while IFS= read -r dest; do
      copy_tree "$src" "$dest"
      ensure_info_plist "$dest" "$name"
      echo "• resource bundle ${dest#"$app"/}"
    done < <(bundle_destinations "$app" "$name")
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
