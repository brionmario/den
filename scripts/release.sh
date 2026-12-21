#!/usr/bin/env bash
# Build the signed release APKs into dist/: the TV app and the phone app.
#
# The release key comes from these environment variables:
#   DEN_TV_KEYSTORE           path to the .jks file
#   DEN_TV_KEYSTORE_PASSWORD  keystore password
#   DEN_TV_KEY_ALIAS          key alias
#   DEN_TV_KEY_PASSWORD       key password
# On macOS, a password that is not set is read from the login Keychain
# (generic password, service "den-tv-release", account "keystore").
set -euo pipefail
trap 'echo "release.sh: failed at line $LINENO" >&2' ERR

root="$(cd "$(dirname "$0")/.." && pwd)"

: "${DEN_TV_KEYSTORE:=$HOME/.android-keystores/den-tv-release.jks}"
: "${DEN_TV_KEY_ALIAS:=den-tv}"
if [[ -z "${DEN_TV_KEYSTORE_PASSWORD:-}" ]] && command -v security >/dev/null; then
  DEN_TV_KEYSTORE_PASSWORD="$(security find-generic-password -s den-tv-release -a keystore -w)"
fi
: "${DEN_TV_KEY_PASSWORD:=${DEN_TV_KEYSTORE_PASSWORD:-}}"

if [[ ! -f "$DEN_TV_KEYSTORE" || -z "${DEN_TV_KEYSTORE_PASSWORD:-}" ]]; then
  echo "release.sh: set DEN_TV_KEYSTORE and DEN_TV_KEYSTORE_PASSWORD" >&2
  exit 1
fi
export DEN_TV_KEYSTORE DEN_TV_KEYSTORE_PASSWORD DEN_TV_KEY_ALIAS DEN_TV_KEY_PASSWORD

(cd "$root/android" && ./gradlew -q clean \
  :shared:testDebugUnitTest :app:testDebugUnitTest :phone:testDebugUnitTest \
  :shared:lintDebug :app:lintDebug :phone:lintDebug \
  :app:assembleRelease :phone:assembleRelease)

version="$(sed -n 's/^denVersionName=//p' "$root/android/gradle.properties")"
mkdir -p "$root/dist"
tv="$root/android/app/build/outputs/apk/release/app-release.apk"
phone="$root/android/phone/build/outputs/apk/release/phone-release.apk"
tv_out="$root/dist/den-$version.apk"
phone_out="$root/dist/den-phone-$version.apk"
cp "$tv" "$tv_out"
cp "$phone" "$phone_out"
# Fixed names too, so releases/latest/download/den.apk (and den-phone.apk) always
# work, and the TV's name from before the rename, so links to .../den-tv.apk keep working.
cp "$tv" "$root/dist/den.apk"
cp "$tv" "$root/dist/den-tv.apk"
cp "$phone" "$root/dist/den-phone.apk"

sdk="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
apksigner="$(ls -d "$sdk"/build-tools/*/apksigner 2>/dev/null | sort -V | tail -1 || true)"
for out in "$tv_out" "$phone_out"; do
  if [[ -n "$apksigner" ]]; then
    if ! certs="$("$apksigner" verify --print-certs "$out" 2>&1)"; then
      echo "$certs" >&2
      exit 1
    fi
    grep -E "Signer.* certificate (DN|SHA-256)" <<<"$certs" || true
  fi
  (cd "$root/dist" && shasum -a 256 "$(basename "$out")" > "$(basename "$out").sha256")
  echo "$out"
done
