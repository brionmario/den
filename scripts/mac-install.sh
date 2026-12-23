#!/usr/bin/env bash
# Build Den for the Mac, the app that runs the folder server from the Mac's menu bar, install it
# in Applications and open it.
#
#   scripts/mac-install.sh [--build-only]
#
#   --build-only  leave it in mac/build, without installing or opening it
#
# It needs Xcode or its command line tools (xcode-select --install), and Python 3.9 or later.
# The app runs the server in this folder, so keep the folder. If you move it, run this again.
# Your settings are the server's own, so nothing is lost by installing again.
# DEN_SIGN names the certificate to sign with. Without it, the Apple Development one Xcode made
# is used if there is one, so the Mac remembers which folders you let Den read.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
install=true
while [[ $# -gt 0 ]]; do
  case "$1" in
    --build-only) install=false; shift ;;
    -h|--help) sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "mac-install.sh: unknown option $1 (see --help)" >&2; exit 2 ;;
  esac
done
fail() { echo "mac-install.sh: $*" >&2; exit 1; }
[[ "$(uname)" == Darwin ]] || fail "this is for a Mac. Elsewhere, run python3 server/den_server.py"
xcode-select -p >/dev/null 2>&1 || fail "Apple's command line tools are missing; install them with: xcode-select --install"

cd "$root/mac"
mkdir -p build
echo "Building Den for the Mac…"
swift build -c release >build/build.log 2>&1 || { grep -E "error:" build/build.log | sort -u | head -5 >&2; fail "build failed; the full log is in $root/mac/build/build.log"; }

app="$root/mac/build/Den.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/DenServer" "$app/Contents/MacOS/"
cp Info.plist "$app/Contents/"
plutil -replace DenFolder -string "$root" "$app/Contents/Info.plist"
cp menubar.svg "$app/Contents/Resources/"
swift "$root/scripts/mac-icon.swift" "$root/docs/brand/icon.svg" build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns"

sign="${DEN_SIGN:-$(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(Apple Development: .*\)"/\1/p' | head -1)}"
codesign --force --sign "${sign:--}" "$app" 2>>build/build.log || fail "couldn't sign it; see $root/mac/build/build.log, or run it again with DEN_SIGN=-"

$install || { echo "Built mac/build/Den.app."; exit 0; }

to="/Applications"
[[ -w "$to" ]] || { to="$HOME/Applications"; mkdir -p "$to"; }
# An open one keeps running the old version. Quitting it also stops the server cleanly.
if pgrep -xq DenServer; then
  osascript -e 'quit app id "com.brionmario.den.server"' >/dev/null 2>&1 || true
  for _ in {1..20}; do pgrep -xq DenServer || break; sleep 0.5; done
  ! pgrep -xq DenServer || fail "Den is still open. Quit it from the menu bar, then run this again."
fi
id_of() { plutil -extract CFBundleIdentifier raw "$1/Contents/Info.plist" 2>/dev/null || true; }
# The iPad app can be on a Mac under the same name, so replace only this one.
[[ ! -e "$to/Den.app" || "$(id_of "$to/Den.app")" == com.brionmario.den.server ]] ||
  fail "there is another app called Den in $to. Rename it or move it away, then run this again."
rm -rf "$to/Den.app"
# What it was called at first.
[[ "$(id_of "$to/Den Server.app")" != com.brionmario.den.server ]] || rm -rf "$to/Den Server.app"
cp -R "$app" "$to/"
open "$to/Den.app"
echo "Installed Den in $to. Look for it in the menu bar."
