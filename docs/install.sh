#!/bin/bash
#
# Deskterm: one-line installer.
# Downloads the current release, checks it, puts it in Applications and opens it.
#
set -euo pipefail

ZIP_URL="${DESKTERM_ZIP:-https://deskterm.vercel.app/download/Deskterm.zip}"
BUNDLE_ID="io.github.aalemoro.deskterm"

say()  { printf '%s\n' "$*"; }
fail() { printf 'Deskterm was not installed: %s\n' "$*" >&2; exit 1; }

main() {
  [ "$(uname -s)" = "Darwin" ] || fail "it only runs on a Mac."
  [ "$(uname -m)" = "arm64" ] || fail "it needs a Mac with Apple silicon."
  local major; major="$(sw_vers -productVersion | cut -d. -f1)"
  [ "$major" -ge 14 ] || fail "it needs macOS 14 Sonoma or later (this Mac has $(sw_vers -productVersion))."

  local tmp; tmp="$(mktemp -d)"
  trap "rm -rf '$tmp'" EXIT

  say "Downloading Deskterm…"
  curl -fsSL "$ZIP_URL" -o "$tmp/Deskterm.zip" || fail "the download did not finish. Check your connection and try again."
  ditto -x -k "$tmp/Deskterm.zip" "$tmp/app" || fail "the download is damaged. Try again."
  local app="$tmp/app/Deskterm.app"
  codesign --verify --deep --strict "$app" 2>/dev/null || fail "the download is damaged. Try again."
  [ "$(defaults read "$app/Contents/Info" CFBundleIdentifier 2>/dev/null)" = "$BUNDLE_ID" ] || fail "the download is not Deskterm."

  local folder="/Applications"
  if [ ! -w "$folder" ]; then folder="$HOME/Applications"; mkdir -p "$folder"; fi

  # Quit a running copy (its shells close with it), then move the old app to the Trash.
  if pkill -x Deskterm 2>/dev/null; then say "Quitting the Deskterm that was running…"; sleep 1; fi
  local old="$folder/Deskterm.app"
  if [ -d "$old" ] && [ "$(defaults read "$old/Contents/Info" CFBundleIdentifier 2>/dev/null)" = "$BUNDLE_ID" ]; then
    mv "$old" "$HOME/.Trash/Deskterm $(date +%H.%M.%S).app"
  fi

  ditto "$app" "$folder/Deskterm.app"
  xattr -dr com.apple.quarantine "$folder/Deskterm.app" 2>/dev/null || true
  open "$folder/Deskterm.app"

  say "Deskterm $(defaults read "$folder/Deskterm.app/Contents/Info" CFBundleShortVersionString) is in $folder and running."
  say "Push the pointer against the right edge of the screen, away from the corners."
  say "To change the edge or switch it off, click Deskterm in the Dock."
}

main "$@"
