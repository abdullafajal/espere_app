#!/usr/bin/env bash
# Merges the release manifest three ways and checks what the ad SDK left in it.
# Needs the Android SDK, and `flutter build apk` to have run once (it writes local.properties).
set -euo pipefail
cd "$(dirname "$0")/../android"
defines() { local out=""; for d in "$@"; do out+="${out:+,}$(printf '%s' "$d" | base64 -w0)"; done; echo "$out"; }
merged() {
  ./gradlew -q :app:processReleaseManifest "$@" >&2
  find ../build/app/intermediates/merged_manifest*/release -name AndroidManifest.xml | head -1
}
fail() { echo "::error::$1"; exit 1; }
ADS='gms\.ads\.(APPLICATION_ID|MobileAdsInitProvider|AdActivity|AdService)'
IDS='permission\.AD_ID|ACCESS_ADSERVICES'

for flags in "-Pespere.autoTrack=false" "-Pespere.autoTrack=true"; do
  m=$(merged "$flags")
  if grep -qE "$ADS|$IDS" "$m"; then grep -nE "$ADS|$IDS" "$m"; fail "Ads found in a build without ads ($flags)"; fi
  echo "ok: no ads with $flags"
done

export UPLOAD_KEYSTORE_PATH=ci-test.keystore UPLOAD_STORE_PASSWORD=x UPLOAD_KEY_ALIAS=x UPLOAD_KEY_PASSWORD=x
m=$(merged -Pespere.play=true "-Pdart-defines=$(defines ESPERE_PLAY=true \
  ADMOB_APP_ID=ca-app-pub-3940256099942544~3347511713 ADMOB_BANNER_ID=ca-app-pub-3940256099942544/6300978111)")
grep -qE "$ADS" "$m" || fail "The Play build with ids has no ad SDK entries"
if grep -nE "$IDS" "$m"; then fail "Advertising-id permissions in the Play build"; fi
echo "ok: Play build has ads and no advertising-id permissions. Its permissions:"
grep -oE 'uses-permission[^>]*android:name="[^"]+"' "$m" | grep -oE '"[^"]+"' | sort -u
echo "Ad components:"; grep -oE 'android:name="com\.google\.android\.(gms\.ads|ump|libraries\.ads)[^"]*"' "$m" | sort -u
