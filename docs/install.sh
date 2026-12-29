#!/bin/sh
# Installs or updates Echo: curl -fsSL https://samanwaybaranwal.github.io/echo/install.sh | sh
set -eu

main() {
  url="${ECHO_URL:-https://github.com/SamanwayBaranwal/echo/releases/latest/download/Echo.zip}"
  fail() { echo "Echo was not installed: $1" >&2; exit 1; }

  [ "$(uname -s)" = Darwin ] || fail "it only runs on a Mac."
  [ "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" = 1 ] || fail "it needs a Mac with Apple silicon (M1 or later)."
  [ "$(sw_vers -productVersion | cut -d. -f1)" -ge 26 ] || fail "it needs macOS 26 or later. You have $(sw_vers -productVersion)."

  apps="${ECHO_DEST:-/Applications}"
  [ -w "$apps" ] || { apps="$HOME/Applications"; mkdir -p "$apps"; }
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT

  echo "Downloading Echo (about 41 MB)..."
  curl -fL --progress-bar "$url" -o "$tmp/Echo.zip" || fail "the download did not finish."
  ditto -x -k "$tmp/Echo.zip" "$tmp" || fail "the download was damaged."
  # Only accept an app signed with Echo's own key.
  codesign --verify --strict -R='identifier "local.murmur.dictation" and certificate leaf = H"5b752cb2e612ef427f5733023a2ea5054cb30fbf"' "$tmp/Echo.app" ||
    fail "the app's signature did not match."

  if [ -z "${ECHO_DEST:-}" ] && pgrep -f "Echo.app/Contents/MacOS/Echo" >/dev/null; then
    osascript -e 'tell application id "local.murmur.dictation" to quit' >/dev/null 2>&1 || true
    sleep 1
  fi
  # Swap the new app in only once it is fully copied.
  ditto "$tmp/Echo.app" "$apps/.Echo-new.app"
  [ ! -d "$apps/Echo.app" ] || mv "$apps/Echo.app" "$tmp/old.app"
  mv "$apps/.Echo-new.app" "$apps/Echo.app"
  echo "Installed $apps/Echo.app"
  [ -n "${ECHO_DEST:-}" ] || open "$apps/Echo.app"
}

main
