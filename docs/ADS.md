# Ads

One AdMob banner (320 x 50, labelled "Ad") at the bottom of Reports. Google Play build only.
Code: `lib/services/ads.dart` (rules, consent, loading) and `lib/widgets/reports_ad.dart` (the strip).

## When ads are on

Release: only with `-P espere.play=true` **and** all of these dart-defines. Anything missing: ads are
off and the build still works. The website APK never has ads.

| Name | Value |
| --- | --- |
| `ESPERE_PLAY` | `true` (Gradle refuses it without `-P espere.play=true`) |
| `ADMOB_APP_ID` | `ca-app-pub-…~…` |
| `ADMOB_BANNER_ID` | `ca-app-pub-…/…` |
| `ADS_ENABLED` | the switch: `false` turns every ad off (default `true`) |

The "Build Play bundle" workflow passes them from repository **variables** with the same names
(GitHub → Settings → Secrets and variables → Actions → Variables). They are not secrets.
The switch works at build time: to turn ads off for people, set it to `false` and release a new version.

Debug runs use only Google's official test ids.

## Privacy rules (do not loosen)

- Non-personalised requests only. Nothing about the person or their money goes to the SDK: no
  keywords, content urls or extras (tested in `test/ads_test.dart`).
- Consent first: Google's UMP is asked, its form shown if needed, and only when `canRequestAds()` says
  yes is the ad SDK started. This runs when Reports is opened. Settings shows "Privacy choices" when
  Google says it is required.
- `AD_ID` and the three `ACCESS_ADSERVICES_*` permissions are removed in the main manifest.
  `tool/check_ads_manifest.sh` (run by "Build test APK") checks that, and that builds without ads have
  no ad components.
- No other formats, and no ads on any other screen.
