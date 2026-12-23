#!/usr/bin/env bash
# Set Den up from this folder. Run it without anything after it, and it asks what to set up.
#
#   ./setup.sh [everything|computer|iphone|android|tv]
#
#   everything  this computer, then each device you say yes to. "make" does this too
#   computer    share the videos on this Mac or Linux computer. Do this first
#   iphone      put Den on the iPhone or iPad connected to this Mac
#   android     put Den on the Android phone connected to this computer
#   tv          put Den on an Android TV on your network
#
# It looks for what each one needs, and asks before it installs anything. Run the same thing
# again to update Den after "git pull"; your settings and library are kept.
set -euo pipefail
cd "$(dirname "$0")"

say() { printf '\n%s\n' "$*"; }
fail() { printf '\n%s\n' "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }
mac() { [[ "$(uname)" == Darwin ]]; }
# Whether the server runs from the menu bar here, instead of in this window.
menu_bar() { mac && [[ "$(sw_vers -productVersion | cut -d. -f1)" -ge 14 ]]; }

# Yes only when someone is there to say so.
agree() {
  local answer=""
  [[ -t 0 ]] || return 1
  read -r -p "$1 [y/N] " answer || true
  [[ "$answer" == [yY]* ]]
}

# offer <what it is> <why> <brew arguments…>: install it with Homebrew, if they agree.
offer() {
  local name="$1" why="$2"; shift 2
  say "$name is missing. $why"
  mac && have brew || return 1
  agree "Install it now with \"brew install $*\"?" || return 1
  brew install "$@"
}

python_ok() { python3 -c 'import sys; sys.exit(sys.version_info < (3, 9))' >/dev/null 2>&1; }
node_ok() { have npm && node -e 'const [a, b] = process.versions.node.split(".").map(Number); process.exit(a > 20 || (a === 20 && b >= 9) ? 0 : 1)' >/dev/null 2>&1; }

# Den in a browser and its admin pages. They aren't in git, and the server has no
# others, so this computer can't be set up without them.
browser_pages() {
  if [[ -f web/out/index.html ]] &&
      [[ -z "$(find web -path web/node_modules -prune -o -path web/out -prune -o -path web/.next -prune -o \
        -type f ! -name next-env.d.ts ! -name '*.tsbuildinfo' ! -name .DS_Store -newer web/out/index.html -print | head -1)" ]]; then
    return
  fi
  if ! node_ok && ! { offer "Node.js 20.9 or later" "It builds Den in a browser and the admin pages." node && node_ok; }; then
    fail "Install Node.js 20.9 or later from https://nodejs.org, then run this again."
  fi
  say "Building Den in a browser (about a minute the first time)…"
  local log; log="$(mktemp -t den-web.XXXXXX)"
  if ! (cd web && npm ci --no-audit --no-fund && npm run build) >"$log" 2>&1; then
    tail -15 "$log" >&2
    fail "Couldn't build it. The full log is in $log"
  fi
  rm -f "$log"
}

computer() {
  python_ok || { offer "Python 3.9 or later" "The server runs on it." python && python_ok; } ||
    fail "Install Python 3.9 or later from https://www.python.org/downloads/, then run this again."
  have ffmpeg || offer "ffmpeg (you can do without)" "It converts videos that a browser can't play, such as AVI and most MKV, while you watch." ffmpeg ||
    say "Going on without ffmpeg. Those videos play in Den's apps, but not in a browser."
  browser_pages
  if menu_bar; then
    if ! xcode-select -p >/dev/null 2>&1; then
      xcode-select --install >/dev/null 2>&1 || true
      fail "Apple's command line tools are missing. Install them from the window that opened, then run this again."
    fi
    scripts/mac-install.sh
    say "Choose your videos folder if it asks. The menu then shows a six-digit code."
    next_steps
  else
    say "Starting the server. Keep this window open while you watch. Next time, run: python3 server/den_server.py"
    next_steps
    exec python3 server/den_server.py
  fi
}

next_steps() {
  echo "To watch, open the address it shows in a browser on any device at home and type the code."
  echo "For an app instead, run ./setup.sh iphone, android or tv."
}

iphone() {
  mac || fail "Apple only lets a Mac do this. On other computers, open Den in the iPhone's or iPad's browser instead."
  xcodebuild -version >/dev/null 2>&1 ||
    fail "Xcode is missing or not set up. Install it from the App Store and open it once, then run this again. If it is installed, run: sudo xcode-select -s /Applications/Xcode.app"
  have xcodegen || { offer "XcodeGen" "It makes the Xcode project." xcodegen && have xcodegen; } ||
    fail "Install XcodeGen (https://github.com/yonaskolb/XcodeGen), then run this again."
  say "Before going on:
  1. Connect the iPhone or iPad with a cable, unlock it and tap Trust.
  2. On it, turn on Settings › Privacy & Security › Developer Mode.
  3. On this Mac, add your Apple ID in Xcode › Settings › Accounts. A free one works, for 7 days at a time."
  [[ ! -t 0 ]] || read -r -p "Press Return when that's done. "
  scripts/ipad-install.sh
}

android_tools() {
  local manager
  if ! java_17; then
    { offer "Java 17" "It builds the Android apps." openjdk@17 && java_17; } ||
      fail "Install Java 17 from https://adoptium.net, then run this again."
  fi
  sdk || { mac && offer "The Android SDK" "It builds the Android apps." --cask android-commandlinetools && sdk; } ||
    fail "Install Android Studio from https://developer.android.com/studio and open it once, then run this again."
  if [[ ! -x "$ANDROID_HOME/platform-tools/adb" || ! -d "$ANDROID_HOME/licenses" ]]; then
    manager="$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager"
    [[ -x "$manager" ]] || fail "In Android Studio, open Settings › Languages & Frameworks › Android SDK › SDK Tools, add Android SDK Platform-Tools and Command-line Tools, then run this again."
    say "Google asks you to accept its licences for the Android SDK:"
    "$manager" --licenses
    "$manager" platform-tools
  fi
  PATH="$ANDROID_HOME/platform-tools:$PATH"
}

# Java 17, which the build asks for by name. Sets JAVA_HOME.
java_17() {
  local at
  for at in "${JAVA_HOME:-}" "$(/usr/libexec/java_home -F -v 17 2>/dev/null || true)" \
      /opt/homebrew/opt/openjdk@17 /usr/local/opt/openjdk@17 /usr/lib/jvm/*17*; do
    if [[ -n "$at" && -x "$at/bin/javac" ]] && "$at/bin/javac" -version 2>&1 | grep -q '^javac 17'; then
      export JAVA_HOME="$at"; return 0
    fi
  done
  return 1
}

# The Android SDK. Sets ANDROID_HOME.
sdk() {
  local at
  for at in "${ANDROID_HOME:-}" "$HOME/Library/Android/sdk" "$HOME/Android/Sdk" \
      /opt/homebrew/share/android-commandlinetools /usr/local/share/android-commandlinetools; do
    if [[ -n "$at" && ( -d "$at/platform-tools" || -d "$at/cmdline-tools" ) ]]; then export ANDROID_HOME="$at"; return 0; fi
  done
  return 1
}

android() {
  android_tools
  say "On the phone, open Settings › About phone and tap Build number seven times. Then turn on USB debugging in Developer options, connect it with a cable and tap Allow."
  [[ ! -t 0 ]] || read -r -p "Press Return when that's done. "
  local phones; phones="$(adb devices | awk 'NR > 1 && $2 == "device"' | wc -l | tr -d ' ')"
  [[ "$phones" != 0 ]] || fail "No phone found. Check the cable, and that the phone is unlocked and allows USB debugging."
  [[ "$phones" == 1 || -n "${ANDROID_SERIAL:-}" ]] || fail "$phones Android devices are connected. Leave only the phone, then run this again."
  say "Building Den (the first build takes a few minutes)…"
  (cd android && ./gradlew -q :phone:installDebug)
  say "Installed Den on the phone."
}

tv() {
  android_tools
  local address="${1:-${DEN_TV_ADDRESS:-}}"
  if [[ -z "$address" && -t 0 ]]; then
    say "On the TV, open Settings › System › About and press Android TV OS build seven times. Then turn on USB or network debugging in Developer options. Its address is under Settings › Network."
    read -r -p "The TV's address, such as 192.168.1.20: " address
  fi
  say "Building Den (the first build takes a few minutes). Choose Allow if the TV asks."
  scripts/tv-install.sh ${address:+"$address"}
}

# This computer and every device they say yes to. One that fails doesn't stop the others.
everything() {
  local left=""
  # Without the menu bar the server takes over this window, so there it goes last.
  ! menu_bar || ./setup.sh computer
  if mac && agree "Put Den on an iPhone or iPad now?"; then ./setup.sh iphone || left+=" iphone"; fi
  if agree "Put Den on an Android phone now?"; then ./setup.sh android || left+=" android"; fi
  if agree "Put Den on an Android TV now?"; then ./setup.sh tv || left+=" tv"; fi
  [[ -z "$left" ]] || say "Not set up:$left. What went wrong is above. To try one again, run ./setup.sh and its name."
  menu_bar || exec ./setup.sh computer
  [[ -z "$left" ]]
}

what="${1:-}"
if [[ -z "$what" && -t 0 ]]; then
  cat <<'MENU'

What do you want to set up?

  1  This computer, to share its videos (do this first)
  2  An iPhone or iPad
  3  An Android phone
  4  An Android TV
  5  Everything: this computer, then each device you say yes to

MENU
  read -r -p "Type a number: " what
fi
case "$what" in
  1|computer) computer ;;
  2|iphone|ipad) iphone ;;
  3|android) android ;;
  4|tv) tv "${2:-}" ;;
  5|everything) everything ;;
  -h|--help|"") sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//' ;;
  *) fail "There is no \"$what\" to set up. Run ./setup.sh to see what there is." ;;
esac
