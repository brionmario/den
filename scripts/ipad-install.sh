#!/usr/bin/env bash
# Build Den, sign it with your own Apple ID and install it on your iPad or iPhone,
# keeping the app's data.
#
#   scripts/ipad-install.sh [--team TEAM_ID] [--device NAME_OR_UDID] [--bundle-id ID] [--no-launch] [--if-near]
#   scripts/ipad-install.sh --classic
#
# Before the first run: add your Apple ID in Xcode › Settings › Accounts, connect
# the iPad by cable once to pair it, and turn on Developer Mode on it. After that it
# also installs over Wi-Fi, with the iPad unlocked on the same network as this Mac.
#   --team       your team ID. Without it, the script reads it from the Apple
#                Development certificate Xcode made for your Apple ID.
#   --device     the iPad's or iPhone's name or UDID. Without it, the one connected.
#   --bundle-id  the app ID to sign as. Without it, Den's own, com.brionmario.den, or one made
#                from your team ID when that belongs to another Apple ID.
#   --no-launch  install without opening the app
#   --if-near    stop at once, with exit code 3, when the device can't be reached. Den for the Mac
#                renews with this, so it doesn't build for a device that isn't there
#   --classic    for an iPad on iPadOS 15 or 16 (iPad Air 2, iPad mini 4 and others that stop
#                there): builds the version with Apple's player as ios/build/Den-iPadOS15.ipa.
#                This Xcode can't install on iPadOS 15 or 16, so install the file with a
#                sideloading app such as Sideloadly or AltStore, which signs it with your Apple ID.
# The same values can come from DEN_TEAM, DEN_IPAD and DEN_BUNDLE_ID.
#
# With a free Apple ID the signature lasts 7 days; run the script again before then
# to renew it, or let Den for the Mac do it (Devices in its menu). Your library, settings and keys
# are kept. Each install is noted in ~/Library/Application Support/Den/devices for that menu.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
team="${DEN_TEAM:-}"
device="${DEN_IPAD:-}"
bundle_id="${DEN_BUNDLE_ID:-}"
launch=true
if_near=false
classic=false
while [[ $# -gt 0 ]]; do
  case "$1" in
    --team) team="${2:?--team needs a value}"; shift 2 ;;
    --device) device="${2:?--device needs a value}"; shift 2 ;;
    --bundle-id) bundle_id="${2:?--bundle-id needs a value}"; shift 2 ;;
    --no-launch) launch=false; shift ;;
    --if-near) if_near=true; shift ;;
    --classic) classic=true; shift ;;
    -h|--help) sed -n '2,27p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "ipad-install.sh: unknown option $1 (see --help)" >&2; exit 2 ;;
  esac
done

fail() { echo "ipad-install.sh: $*" >&2; exit 1; }
command -v xcodebuild >/dev/null || fail "Xcode is not installed"
command -v xcodegen >/dev/null || fail "xcodegen is missing; install it with: brew install xcodegen"

# iPadOS 15 and 16: an unsigned app in an .ipa, for a sideloading app to sign and install.
if $classic; then
  cd "$root/ios"
  xcodegen generate >/dev/null
  mkdir -p build
  log="$root/ios/build/ipad-classic.log"
  echo "Building Den for iPadOS 15 (the first build takes a few minutes)…"
  if ! xcodebuild -project Den.xcodeproj -scheme DenClassic -configuration Release \
      -destination 'generic/platform=iOS' -derivedDataPath build/dd-classic -skipMacroValidation \
      CODE_SIGNING_ALLOWED=NO ${bundle_id:+PRODUCT_BUNDLE_IDENTIFIER="$bundle_id"} build >"$log" 2>&1; then
    grep -E "error:" "$log" | sort -u | head -5 >&2
    fail "build failed; the full log is in $log"
  fi
  stage="$(mktemp -d -t den-ipa)"
  mkdir -p "$stage/Payload"
  cp -R build/dd-classic/Build/Products/Release-iphoneos/Den.app "$stage/Payload/"
  rm -f build/Den-iPadOS15.ipa
  (cd "$stage" && zip -qry "$root/ios/build/Den-iPadOS15.ipa" Payload)
  rm -rf "$stage"
  echo "Built ios/build/Den-iPadOS15.ipa."
  echo "Install it with Sideloadly or AltStore: connect the iPad, pick this file and sign in with your Apple ID."
  echo "With a free Apple ID it runs for 7 days; sign it again before then. Your library and settings are kept."
  exit 0
fi

# The team: the OU of an Apple Development certificate in the keychain.
if [[ -z "$team" ]]; then
  teams=()
  while read -r t; do [[ -n "$t" ]] && teams+=("$t"); done < <(
    security find-certificate -a -c "Apple Development" -p 2>/dev/null |
      awk '/BEGIN CERT/{c=""} {c=c $0 "\n"} /END CERT/{printf "%s", c | "openssl x509 -noout -subject"; close("openssl x509 -noout -subject")}' |
      sed -n 's/.*OU *= *\([A-Z0-9]\{10\}\).*/\1/p' | sort -u)
  if [[ ${#teams[@]} -eq 0 ]]; then
    fail "no Apple Development certificate found. Add your Apple ID in Xcode › Settings › Accounts, then click Manage Certificates › + › Apple Development."
  elif [[ ${#teams[@]} -gt 1 ]]; then
    fail "more than one team (${teams[*]}); pass one with --team"
  fi
  team="${teams[0]}"
fi

# The iPad, before the slow build, so a missing one fails fast.
json="$(mktemp -t den-devices).json"
aside="$(mktemp -d -t den-profiles)"
profiles="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
signed=false
# A build that didn't work leaves the profiles as they were.
tidy() {
  local f
  if ! $signed; then for f in "$aside"/*.mobileprovision; do [[ ! -e "$f" ]] || mv -n "$f" "$profiles/"; done; fi
  rm -rf "$json" "$aside"
}
trap tidy EXIT
xcrun devicectl list devices --json-output "$json" >/dev/null 2>&1 || fail "couldn't list devices (xcrun devicectl)"
read -r udid name < <(python3 -I - "$json" "$device" <<'PY'
import json, sys
devices = json.load(open(sys.argv[1]))["result"]["devices"]
want = sys.argv[2]
ipads = [d for d in devices
         if d["hardwareProperties"].get("reality") == "physical"
         and d["hardwareProperties"].get("deviceType") in ("iPad", "iPhone")]
if want:
    ipads = [d for d in ipads if want in (d["hardwareProperties"].get("udid"), d["deviceProperties"].get("name"))]
else:
    ipads = [d for d in ipads if d["connectionProperties"].get("tunnelState") == "connected"] or ipads
if len(ipads) != 1:
    names = ", ".join(d["deviceProperties"]["name"] for d in ipads) or "none"
    print("-", f"{len(ipads)} iPads and iPhones found ({names})")
else:
    d = ipads[0]
    print(d["hardwareProperties"]["udid"], d["deviceProperties"]["name"])
PY
)
[[ "$udid" != "-" ]] || fail "$name. Unlock the device and keep it on the same Wi-Fi as this Mac (or connect it by cable), or pass --device."
echo "Device: $name ($udid), team $team${bundle_id:+, app ID $bundle_id}"

# Listed only means it was paired once. This asks the device itself.
if $if_near && ! xcrun devicectl device info lockState --device "$udid" --timeout 20 >/dev/null 2>&1; then
  echo "ipad-install.sh: $name can't be reached. Unlock it on the same Wi-Fi as this Mac, or connect it by cable." >&2
  exit 3
fi

cd "$root/ios"
xcodegen generate >/dev/null
log="$root/ios/build/ipad-install.log"
mkdir -p "$root/ios/build"
args=(-project Den.xcodeproj -scheme Den -configuration Release
  -destination "id=$udid" -derivedDataPath build/dd-device -skipMacroValidation
  -allowProvisioningUpdates DEVELOPMENT_TEAM="$team"
  'OTHER_SWIFT_FLAGS=$(inherited) -Xfrontend -solver-scope-threshold=10000000 -Xfrontend -solver-memory-threshold=2000000000')
build() { xcodebuild "${args[@]}" ${bundle_id:+PRODUCT_BUNDLE_IDENTIFIER="$bundle_id"} build >"$log" 2>&1; }
# A free Apple ID's profile lasts 7 days, and Xcode uses it until the last one. Without it, Xcode asks
# for a new one, so every install gets the full 7 days. A paid one lasts a year and stays.
for f in "$profiles"/*.mobileprovision; do
  [[ -e "$f" ]] || continue
  plist="$(security cms -D -i "$f" 2>/dev/null)" || continue
  [[ "$(plutil -extract LocalProvision raw - <<<"$plist" 2>/dev/null)" == true ]] || continue
  case "$(plutil -extract Entitlements.application-identifier raw - <<<"$plist" 2>/dev/null)" in
    "$team.${bundle_id:-com.brionmario.den}"|"$team.com.den.t$(tr '[:upper:]' '[:lower:]' <<<"$team")") mv "$f" "$aside/" ;;
  esac
done
taken="cannot be registered\|failed to register\|Failed Registering"
echo "Building and signing (the first build takes a few minutes)…"
built=true
build || built=false
if ! $built && [[ -z "$bundle_id" ]] && grep -q "$taken" "$log"; then
  # Den's own app ID belongs to its owner's Apple ID. This one is the same every time for a team,
  # so running the script again updates the same app and keeps its data.
  bundle_id="com.den.t$(tr '[:upper:]' '[:lower:]' <<<"$team")"
  echo "Den's own app ID belongs to another Apple ID, so yours is $bundle_id."
  built=true
  build || built=false
fi
if ! $built; then
  grep -E "error:" "$log" | sort -u | head -5 >&2
  if grep -q "$taken" "$log"; then
    echo "ipad-install.sh: that app ID belongs to another team. Pass your own: --bundle-id com.yourname.den" >&2
  elif grep -q "No Account for Team\|No signing certificate\|requires a development team" "$log"; then
    echo "ipad-install.sh: Xcode can't sign for team $team. Add your Apple ID in Xcode › Settings › Accounts." >&2
  fi
  fail "build failed; the full log is in $log"
fi
signed=true
app="$root/ios/build/dd-device/Build/Products/Release-iphoneos/Den.app"

echo "Installing…"
xcrun devicectl device install app --device "$udid" "$app" >/dev/null 2>>"$log" ||
  fail "install failed. Is the device unlocked, with Developer Mode on? Details in $log"

version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Info.plist")"
app_id="$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Info.plist")"
expires="$(security cms -D -i "$app/embedded.mobileprovision" 2>/dev/null | plutil -extract ExpirationDate raw - 2>/dev/null || true)"
echo "Installed Den $version on $name."
[[ -n "$expires" ]] && echo "Signed until $(date -j -f '%Y-%m-%dT%H:%M:%SZ' "$expires" '+%e %B %Y' 2>/dev/null | sed 's/^ //' || echo "$expires"); run this script again before then."

# For the menu of Den for the Mac.
[[ -z "$expires" ]] || python3 -I - "$udid" "$name" "$expires" <<'PY' || echo "Couldn't note it for Den for the Mac." >&2
import json, os, sys
udid, name, expires = sys.argv[1:]
folder = os.path.expanduser("~/Library/Application Support/Den/devices")
os.makedirs(folder, exist_ok=True)
path = os.path.join(folder, udid + ".json")
with open(path + ".new", "w") as f:
    json.dump({"id": udid, "name": name, "expires": expires}, f)
os.replace(path + ".new", path)
PY

if $launch; then
  if ! out="$(xcrun devicectl device process launch --device "$udid" "$app_id" 2>&1)"; then
    if [[ "$out" == *"invalid code signature"* || "$out" == *"untrusted"* || "$out" == *"profile has not been explicitly trusted"* ]]; then
      echo "To open it the first time, trust yourself on the device: Settings › General › VPN & Device Management › your Apple ID › Trust."
    else
      echo "Installed, but couldn't open it (is the device locked?). Open Den there."
    fi
  fi
fi
