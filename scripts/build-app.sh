#!/usr/bin/env bash
# Builds dist/Phosphor.app. Usage:
#   ./scripts/build-app.sh            # native arch
#   UNIVERSAL=1 ./scripts/build-app.sh  # arm64 + x86_64 (needs full Xcode)
#   ./scripts/build-app.sh --run      # build and launch
#
# The marketing version is the VERSION file at the repo root (CFBundleShortVersionString).
# CFBundleVersion is the git commit count, or $BUILD_NUMBER when that is set.
# The environment variable VERSION is ignored so a stale shell value cannot override the file.
#
# Signing prefers a stable identity so Keychain ACLs survive rebuilds:
#   1. $PHOSPHOR_SIGN_IDENTITY, if set
#   2. an existing Developer ID Application, Apple Development, or "Phosphor Local" identity
#   3. a newly created self-signed "Phosphor Local" identity (interactive machines only)
#   4. ad-hoc (`codesign --sign -`) in CI, or when no local cert can be used
set -euo pipefail
cd "$(dirname "$0")/.."

APP=Phosphor
if [[ ! -f VERSION ]]; then
  echo "error: VERSION file is missing (it is the app version)." >&2
  exit 1
fi
VERSION="$(tr -d '[:space:]' < VERSION)"
if [[ ! "$VERSION" =~ ^[0-9]+(\.[0-9]+){1,3}$ ]]; then
  echo "error: VERSION must look like 0.2.1, found: $VERSION" >&2
  exit 1
fi
if [[ -n "${BUILD_NUMBER:-}" ]]; then
  BUILD="$BUILD_NUMBER"
elif git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  BUILD="$(git rev-list --count HEAD)"
else
  BUILD="0"
fi
if [[ ! "$BUILD" =~ ^[0-9]+$ ]]; then
  echo "error: build number must be an integer, found: $BUILD" >&2
  exit 1
fi
if [[ -n "${PHOSPHOR_COMMIT:-}" ]]; then
  COMMIT="$(printf '%s' "$PHOSPHOR_COMMIT" | tr -d '[:space:]' | cut -c1-12)"
elif git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  COMMIT="$(git rev-parse --short=12 HEAD)"
else
  COMMIT="unknown"
fi
BUNDLE_ID="${BUNDLE_ID:-io.github.nirvanasangsara.phosphor}"
LOCAL_IDENTITY="Phosphor Local"

if [[ "${UNIVERSAL:-0}" == "1" ]]; then
  swift build -c release --arch arm64 --arch x86_64
  BIN_DIR="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"
else
  swift build -c release
  BIN_DIR="$(swift build -c release --show-bin-path)"
fi

OUT="dist/$APP.app"
rm -rf "$OUT"
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources"
cp "$BIN_DIR/$APP" "$OUT/Contents/MacOS/$APP"
PRICES="packaging/litellm-prices.min.json"
if [[ ! -s "$PRICES" ]]; then
  echo "error: $PRICES is missing. Run ./scripts/update-bundled-prices.sh" >&2
  exit 1
fi
cp "$PRICES" "$OUT/Contents/Resources/litellm-prices.json"
# Notification Center only plays sounds from the app bundle. This file is silence,
# so a banner does not fall back to the system alert.
cp "Sources/Phosphor/silence.wav" "$OUT/Contents/Resources/silence.wav"
cp "packaging/AppIcon.icns" "$OUT/Contents/Resources/AppIcon.icns"
mkdir -p "$OUT/Contents/Resources/Logos"
cp Sources/Phosphor/BundledLogos/* "$OUT/Contents/Resources/Logos/"
# Bundle.module reads Contents/Resources/<Package>_<Target>.bundle. Fail here
# for both native and UNIVERSAL=1 builds if that bundle never made it in.
./scripts/resource-bundles.sh copy "$BIN_DIR" "$OUT"

cat > "$OUT/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$APP</string>
  <key>CFBundleDisplayName</key><string>$APP</string>
  <key>CFBundleExecutable</key><string>$APP</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>PhosphorCommit</key><string>${COMMIT}</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

in_ci() {
  [[ "${CI:-}" == "true" || -n "${GITHUB_ACTIONS:-}" || -n "${GITHUB_ACTION:-}" ]]
}

# Prints identity names (quoted as `security find-identity` does), one per line, no hashes.
codesigning_identities() {
  security find-identity -v -p codesigning 2>/dev/null \
    | sed -n 's/.*"\(.*\)"$/\1/p'
}

identity_exists() {
  local want="$1" name
  while IFS= read -r name; do
    [[ "$name" == "$want" ]] && return 0
  done < <(codesigning_identities)
  return 1
}

# Interactive builds may use Apple Development / Developer ID (may prompt once).
# Unattended builds prefer "Phosphor Local", whose keychain ACL we control.
is_interactive() { [[ -t 0 && -t 1 ]]; }

pick_existing_identity() {
  local name local_name="" dev_id="" apple_dev=""
  while IFS= read -r name; do
    [[ -z "$name" || "$name" == "-" ]] && continue
    case "$name" in
      "$LOCAL_IDENTITY") local_name="$name" ;;
      "Developer ID Application:"*) [[ -z "$dev_id" ]] && dev_id="$name" ;;
      "Apple Development:"*) [[ -z "$apple_dev" ]] && apple_dev="$name" ;;
    esac
  done < <(codesigning_identities)
  if [[ -n "$local_name" ]]; then echo "$local_name"; return 0; fi
  if is_interactive; then
    if [[ -n "$dev_id" ]]; then echo "$dev_id"; return 0; fi
    if [[ -n "$apple_dev" ]]; then echo "$apple_dev"; return 0; fi
  fi
  return 1
}

create_local_identity() {
  # Interactive only: trusting a new self-signed cert needs a Keychain / admin prompt.
  # Unattended builds fall back to ad-hoc rather than leaving untrusted duplicates.
  is_interactive || return 1
  identity_exists "$LOCAL_IDENTITY" && return 0
  local tmp pass
  tmp="$(mktemp -d "${TMPDIR:-/tmp}/phosphor-sign.XXXXXX")" || return 1
  pass="$(/usr/bin/openssl rand -hex 16)"
  if ! /usr/bin/openssl req -x509 -newkey rsa:2048 -sha256 -days 3650 -nodes \
    -subj "/CN=${LOCAL_IDENTITY}/O=Phosphor/" \
    -addext "basicConstraints=critical,CA:FALSE" \
    -addext "keyUsage=critical,digitalSignature" \
    -addext "extendedKeyUsage=codeSigning" \
    -keyout "$tmp/key.pem" -out "$tmp/cert.pem" >/dev/null 2>&1; then
    rm -rf "$tmp"
    return 1
  fi
  if ! /usr/bin/openssl pkcs12 -export -inkey "$tmp/key.pem" -in "$tmp/cert.pem" \
    -out "$tmp/cert.p12" -passout "pass:${pass}" -name "$LOCAL_IDENTITY" >/dev/null 2>&1; then
    rm -rf "$tmp"
    return 1
  fi
  local keychain="${HOME}/Library/Keychains/login.keychain-db"
  if [[ ! -f "$keychain" ]]; then
    keychain="${HOME}/Library/Keychains/login.keychain"
  fi
  if ! security import "$tmp/cert.p12" -k "$keychain" -P "$pass" \
    -T /usr/bin/codesign -T /usr/bin/security >/dev/null; then
    rm -rf "$tmp"
    return 1
  fi
  # Trust for code signing (may prompt once). Then shred the temp key material.
  security add-trusted-cert -d -r trustRoot -p codeSign -k "$keychain" "$tmp/cert.pem" >/dev/null 2>&1 || true
  security set-key-partition-list -S "apple-tool:,apple:,codesign:" -s -k "" "$keychain" >/dev/null 2>&1 || true
  unset pass
  rm -rf "$tmp"
  identity_exists "$LOCAL_IDENTITY"
}

# Print an identity for logs without leaking an Apple ID email.
describe_identity() {
  echo "$1" | sed -E 's/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/[apple-id]/g'
}

# codesign can block on a Keychain "Allow" prompt. Fail after a short wait so
# the script can fall back to a local identity or an ad-hoc signature.
try_codesign() {
  local identity="$1"
  local log rc=0
  log="$(mktemp "${TMPDIR:-/tmp}/phosphor-codesign.XXXXXX")"
  codesign --force --deep --sign "$identity" "$OUT" >"$log" 2>&1 &
  local pid=$!
  local i=0
  while kill -0 "$pid" 2>/dev/null; do
    i=$((i + 1))
    if (( i > 25 )); then
      kill "$pid" 2>/dev/null || true
      wait "$pid" 2>/dev/null || true
      rm -f "$log"
      return 1
    fi
    sleep 1
  done
  wait "$pid" || rc=$?
  rm -f "$log"
  return "$rc"
}

resolve_identity() {
  if [[ -n "${PHOSPHOR_SIGN_IDENTITY:-}" ]]; then
    if identity_exists "$PHOSPHOR_SIGN_IDENTITY"; then
      echo "$PHOSPHOR_SIGN_IDENTITY"
      return 0
    fi
    echo "error: PHOSPHOR_SIGN_IDENTITY is set but not in the keychain: $PHOSPHOR_SIGN_IDENTITY" >&2
    return 1
  fi
  if pick="$(pick_existing_identity)"; then
    echo "$pick"
    return 0
  fi
  if in_ci; then
    return 1
  fi
  if create_local_identity; then
    echo "$LOCAL_IDENTITY"
    return 0
  fi
  return 1
}

sign_app() {
  local identity
  if identity="$(resolve_identity)" && try_codesign "$identity"; then
    echo "• signed with $(describe_identity "$identity")"
    return 0
  fi
  echo "• no usable local signing identity; ad-hoc signature"
  codesign --force --deep --sign - "$OUT" >/dev/null
}

sign_app

echo "✓ built $OUT ($VERSION, build $BUILD)"

if [[ "${1:-}" == "--run" ]]; then
  pkill -x "$APP" 2>/dev/null || true
  open "$OUT"
fi
