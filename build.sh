#!/bin/bash
# Builds "build/Music Widget.app". With --install, also copies it to ~/Applications and opens it.
set -euo pipefail
cd "$(dirname "$0")"

if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "Apple's command line tools are needed. Run: xcode-select --install" >&2
  exit 1
fi

app="build/Music Widget.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp Info.plist "$app/Contents/Info.plist"
xcrun swiftc -O -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macos13.0" \
  Sources/*.swift -o "$app/Contents/MacOS/MusicWidget"
codesign --force --sign - "$app"
echo "Built $app"

if [ "${1:-}" = "--install" ]; then
  installed="$HOME/Applications/Music Widget.app"
  pkill -x MusicWidget || true
  mkdir -p "$HOME/Applications"
  rm -rf "$installed"
  cp -R "$app" "$installed"
  open "$installed"
  echo "Installed to $installed"
fi
