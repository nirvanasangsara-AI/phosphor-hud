#!/usr/bin/env bash
# Confirms the zip and the DMG both contain Phosphor_Phosphor.bundle, runs the
# dialog audit, then launches each packaged app for 15 seconds.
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

# `open` while TextEdit is front. A direct exec of the binary is already the foreground process.
launch_prompt() {
  local app="$1"
  local result="$WORK/launch-prompt.txt"
  rm -f "$result"
  xattr -cr "$app" 2>/dev/null || true
  # Clearing quarantine breaks the ad-hoc signature, and `open` then never starts the app.
  codesign --force --deep --sign - "$app" >/dev/null 2>&1 || true
  open -a TextEdit
  local second
  for second in $(seq 1 10); do
    sleep 0.3
  done
  open -n -W "$app" --args --launch-prompt "$result" &
  local opener=$!
  for second in $(seq 1 25); do
    if [[ -f "$result" ]] && grep -q '^PASS\|^FAIL' "$result"; then
      cat "$result"
      if grep -q '^PASS' "$result"; then
        echo "• launch prompt passed"
        osascript -e 'tell application "TextEdit" to quit' >/dev/null 2>&1 || true
        wait "$opener" >/dev/null 2>&1 || true
        return
      fi
      echo "error: launch prompt failed" >&2
      osascript -e 'tell application "TextEdit" to quit' >/dev/null 2>&1 || true
      exit 1
    fi
    sleep 1
  done
  echo "error: launch prompt did not finish" >&2
  echo "result file: $(cat "$result" 2>/dev/null || echo missing)" >&2
  ps aux | grep -i -E "[P]hosphor|[T]extEdit" >&2 || true
  exit 1
}

audit_dialogs() {
  local app="$1"
  PHOSPHOR_AUDIT_TALL=1 "$app/Contents/MacOS/Phosphor" --dialog-audit &
  PID=$!
  local second
  for second in $(seq 1 240); do
    if ! kill -0 "$PID" >/dev/null 2>&1; then
      set +e
      wait "$PID"
      local code=$?
      set -e
      PID=""
      if [[ "$code" != 0 ]]; then
        echo "error: dialog audit exited $code" >&2
        exit 1
      fi
      echo "• dialog audit passed"
      return
    fi
    sleep 1
  done
  echo "error: dialog audit did not finish" >&2
  kill "$PID" >/dev/null 2>&1 || true
  exit 1
}

unzip -q "$ZIP" -d "$WORK/zip"
assert_bundle "$WORK/zip/Phosphor.app"
set +e
(audit_dialogs "$WORK/zip/Phosphor.app")
audit_code=$?
(launch_prompt "$WORK/zip/Phosphor.app")
prompt_code=$?
set -e
if [[ "$audit_code" != 0 || "$prompt_code" != 0 ]]; then
  echo "error: packaged checks failed audit=$audit_code prompt=$prompt_code" >&2
  exit 1
fi
launch_for_15s "$WORK/zip/Phosphor.app"

MOUNT="$WORK/mnt"
mkdir -p "$MOUNT"
hdiutil attach "$DMG" -nobrowse -readonly -mountpoint "$MOUNT"
assert_bundle "$MOUNT/Phosphor.app"
launch_for_15s "$MOUNT/Phosphor.app"
hdiutil detach "$MOUNT" >/dev/null
MOUNT=""

echo "✓ packaged app (zip and dmg) includes Phosphor_Phosphor.bundle and stays up"
