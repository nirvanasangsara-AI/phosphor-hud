#!/usr/bin/env bash
# Copies SwiftPM resource bundles into a Mac app and refuses to ship without them.
#
# Xcode's Bundle.module ("unable to find bundle named …") checks
# Bundle.main.resourceURL first:
#   Phosphor.app/Contents/Resources/<Package>_<Target>.bundle
# Native swift build checks only Bundle.main.bundleURL, which is the app root.
# codesign rejects a bundle there ("unsealed contents present in the bundle root"),
# so the app reads the snapshot from Contents/Resources itself and does not call
# that accessor when the file is already in the app.
#
# Native swift build writes no Info.plist unless the package sets
# defaultLocalization. The guard does not require one. It requires the resource
# file, which is what the app opens.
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

def calls(source):
    """Bodies of .target( and .executableTarget(, with nested parentheses kept."""
    i = 0
    while True:
        match = re.search(r'\.(?:executableTarget|target)\(', source[i:])
        if not match:
            return
        start = i + match.end()
        depth = 1
        j = start
        while j < len(source) and depth:
            if source[j] == '(':
                depth += 1
            elif source[j] == ')':
                depth -= 1
            j += 1
        yield source[start:j - 1]
        i = j

found = False
for body in calls(text):
    name = re.search(r'name:\s*"([^"]+)"', body)
    if not name:
        continue
    if not re.search(r'resources:\s*\[', body):
        continue
    if not re.search(r'\.(copy|process)\s*\(', body):
        continue
    print(f"{package}_{name.group(1)}")
    found = True
if not found:
    raise SystemExit("error: Package.swift declares no resource bundles")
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

# A resource file other than Info.plist. A plist-only directory is not a bundle
# the app can read the snapshot from. Native swift build may omit Info.plist.
has_resource_file() {
  local bundle="$1"
  [[ -n "$(find "$bundle" -type f ! -name Info.plist -print -quit)" ]]
}

# Fail unless every expected bundle is in Contents/Resources and holds a resource file.
check_resource_bundles() {
  local app="$1" name dest missing=0
  if [[ ! -d "$app" ]]; then
    echo "error: missing app at $app" >&2
    return 1
  fi
  while IFS= read -r name; do
    [[ -z "$name" ]] && continue
    dest="$app/Contents/Resources/$name.bundle"
    if [[ ! -d "$dest" ]]; then
      echo "error: $dest is missing. The app and Xcode's Bundle.module look in Contents/Resources." >&2
      missing=1
      continue
    fi
    if ! has_resource_file "$dest"; then
      echo "error: $dest has no resource files" >&2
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
