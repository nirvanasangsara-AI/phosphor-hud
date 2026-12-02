#!/usr/bin/env bash
# Confirms the zip and the DMG both contain Phosphor_Phosphor.bundle, then
# launches each packaged app for 15 seconds. Bundle.module traps when that
# bundle is missing, which killed 0.4.25 a few seconds after launch.
set -euo pipefail
cd "$(dirname "$0")/.."

ZIP="${1:-dist/Phosphor.zip}"
DMG="${2:-dist/Phosphor.dmg}"
[[ -f "$ZIP" ]] || { echo "error: missing $ZIP" >&2; exit 1; }
[[ -f "$DMG" ]] || { echo "error: missing $DMG" >&2; exit 1; }

WORK="$(mktemp -d "${TMPDIR:-/tmp}/phosphor-launch.XXXXXX")"
MOUNT=""
PID=""
cleanup() {
  if [[ -n "$PID" ]]; then
    kill "$PID" >/dev/null 2>&1 || true
    wait "$PID" >/dev/null 2>&1 || true
    PID=""
  fi
  if [[ -n "$MOUNT" && -d "$MOUNT" ]]; then
    hdiutil detach "$MOUNT" >/dev/null 2>&1 || hdiutil detach -force "$MOUNT" >/dev/null 2>&1 || true
    MOUNT=""
  fi
  rm -rf "$WORK"
}
trap cleanup EXIT

assert_bundle() {
  local app="$1"
  ./scripts/resource-bundles.sh check "$app"
  [[ -d "$app/Contents/Resources/Phosphor_Phosphor.bundle" ]] \
    || { echo "error: $app is missing Phosphor_Phosphor.bundle" >&2; exit 1; }
  [[ -f "$app/Contents/Resources/silence.wav" ]] \
    || { echo "error: $app is missing silence.wav" >&2; exit 1; }
  [[ -f "$app/Contents/Resources/Logos/copilot.svg" ]] \
    || { echo "error: $app is missing the bundled Copilot logo" >&2; exit 1; }
}

# Demo still draws service badges, which is the call that trapped in 0.4.25.
launch_for_15s() {
  local app="$1"
  local log="$WORK/launch.log"
  : > "$log"
  PHOSPHOR_DEMO=1 "$app/Contents/MacOS/Phosphor" >"$log" 2>&1 &
  PID=$!
  local second
  for second in $(seq 1 15); do
    if ! kill -0 "$PID" >/dev/null 2>&1; then
      echo "error: $app exited after ${second}s" >&2
      cat "$log" >&2 || true
      exit 1
    fi
    sleep 1
  done
  kill "$PID" >/dev/null 2>&1 || true
  wait "$PID" >/dev/null 2>&1 || true
  PID=""
  echo "• $app stayed up for 15s"
}

audit_dialogs() {
  local app="$1"
  local log="$WORK/audit.log"
  : > "$log"
  "$app/Contents/MacOS/Phosphor" --dialog-audit >"$log" 2>&1 &
  PID=$!
  local second
  for second in $(seq 1 120); do
    if ! kill -0 "$PID" >/dev/null 2>&1; then
      wait "$PID"
      local code=$?
      if [[ "$code" != 0 ]]; then
        echo "error: dialog audit failed" >&2
        cat "$log" >&2 || true
        exit 1
      fi
      PID=""
      echo "• dialog audit passed"
      return
    fi
    sleep 1
  done
  echo "error: dialog audit did not finish" >&2
  cat "$log" >&2 || true
  kill "$PID" >/dev/null 2>&1 || true
  exit 1
}

unzip -q "$ZIP" -d "$WORK/zip"
assert_bundle "$WORK/zip/Phosphor.app"
audit_dialogs "$WORK/zip/Phosphor.app"
launch_for_15s "$WORK/zip/Phosphor.app"

MOUNT="$WORK/mnt"
mkdir -p "$MOUNT"
hdiutil attach "$DMG" -nobrowse -readonly -mountpoint "$MOUNT"
assert_bundle "$MOUNT/Phosphor.app"
launch_for_15s "$MOUNT/Phosphor.app"
hdiutil detach "$MOUNT" >/dev/null
MOUNT=""

echo "✓ packaged app (zip and dmg) includes Phosphor_Phosphor.bundle and stays up"
