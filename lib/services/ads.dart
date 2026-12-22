/// The one small ad in Espere: a banner at the bottom of Reports, only in the Google Play build.
///
/// Rules this file keeps:
/// - Ads are on only when [AdsConfig.on]: the Play build with both AdMob ids set (or a debug run,
///   which always uses Google's test ids). The website build never has them.
/// - The ad SDK is not started before consent is settled ([Ads.banner]).
/// - Every request is non-personalised and carries nothing about the person or their money: no
///   keywords, no content url, no extras.
/// - Anything that goes wrong (offline, no ad, no consent) gives null, and nothing is shown.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'connectivity_service.dart';

/// What the build says about ads (dart-defines; see docs/ADS.md).
class AdsConfig {
  /// The switch: `--dart-define=ADS_ENABLED=false` turns every ad off.
  final bool enabled;
  final bool playBuild;
  final bool debug;
  final String appId;
  final String unitId;

  const AdsConfig({
    required this.enabled,
    required this.playBuild,
    required this.debug,
    required this.appId,
    required this.unitId,
  });

  static const fromBuild = AdsConfig(
    enabled: bool.fromEnvironment('ADS_ENABLED', defaultValue: true),
    playBuild: bool.fromEnvironment('ESPERE_PLAY'),
    debug: kDebugMode,
    appId: String.fromEnvironment('ADMOB_APP_ID'),
    unitId: String.fromEnvironment('ADMOB_BANNER_ID'),
  );

  /// Google's official test banner.
  static const testBannerId = 'ca-app-pub-3940256099942544/6300978111';

  static final _app = RegExp(r'^ca-app-pub-\d{16}~\d{10}$');
  static final _unit = RegExp(r'^ca-app-pub-\d{16}/\d{10}$');

  bool get on => enabled && (debug || (playBuild && _app.hasMatch(appId) && _unit.hasMatch(unitId)));

  /// Debug runs never touch a real ad unit.
  String get bannerId => debug ? testBannerId : unitId;
}

/// A banner that has loaded and is ready to show.
class LoadedBanner {
  final Widget child;
  final Size size;
  final VoidCallback dispose;
  const LoadedBanner({required this.child, required this.size, required this.dispose});
}

/// The Google SDKs behind [Ads], so tests can stand in for them.
abstract class AdsBackend {
  /// Asks Google whether consent is needed here. Completes on success and on failure.
  Future<void> updateConsent();

  /// Shows the consent form if one is needed; completes when it is closed.
  Future<void> askConsentIfNeeded();
  Future<bool> canRequestAds();
  Future<bool> privacyChoicesRequired();
  Future<void> showPrivacyChoices();
  Future<void> start();

  /// Null when no ad came.
  Future<LoadedBanner?> loadBanner(String unitId);
}

class Ads {
  Ads({this.config = AdsConfig.fromBuild, AdsBackend? backend, bool Function()? online})
    : _backend = backend ?? GoogleAdsBackend(),
      _online = online ?? (() => ConnectivityService.isOnline);

  static Ads instance = Ads();

  final AdsConfig config;
  final AdsBackend _backend;
  final bool Function() _online;
  Future<void>? _consent;
  Future<void>? _started;

  /// Once per run of the app. After a failure it is asked again next time.
  Future<void> _updateConsent() async {
    try {
      await (_consent ??= _backend.updateConsent());
    } catch (_) {
      _consent = null;
      rethrow;
    }
  }

  /// The banner for Reports, or null: ads off, offline, no consent, or no ad came.
  Future<LoadedBanner?> banner() async {
    if (!config.on || !_online()) return null;
    try {
      // A failed update still allows ads if consent was given in an earlier run: canRequestAds
      // knows, and says no otherwise.
      try {
        await _updateConsent();
        await _backend.askConsentIfNeeded();
      } catch (e) {
        debugPrint('[Ads] consent: $e');
      }
      if (!await _backend.canRequestAds()) return null;
      await (_started ??= _backend.start());
      return await _backend.loadBanner(config.bannerId);
    } catch (e) {
      debugPrint('[Ads] no ad: $e');
      return null;
    }
  }

  /// Whether Settings has to show "Privacy choices" (only where the law asks for it).
  Future<bool> privacyChoicesRequired() async {
    if (!config.on || !_online()) return false;
    try {
      await _updateConsent();
      return await _backend.privacyChoicesRequired();
    } catch (_) {
      return false;
    }
  }

  Future<void> showPrivacyChoices() async {
    if (config.on) await _backend.showPrivacyChoices();
  }
}

class GoogleAdsBackend implements AdsBackend {
  /// Never put anything about the person in here.
  static const request = AdRequest(nonPersonalizedAds: true);

  @override
  Future<void> updateConsent() {
    final done = Completer<void>();
    ConsentInformation.instance.requestConsentInfoUpdate(
      ConsentRequestParameters(),
      done.complete,
      (e) => done.completeError('${e.errorCode} ${e.message}'),
    );
    return done.future;
  }

  @override
  Future<void> askConsentIfNeeded() async {
    final done = Completer<void>();
    await ConsentForm.loadAndShowConsentFormIfRequired((e) {
      if (e != null) debugPrint('[Ads] consent form: ${e.errorCode} ${e.message}');
      if (!done.isCompleted) done.complete();
    });
    return done.future;
  }

  @override
  Future<bool> canRequestAds() => ConsentInformation.instance.canRequestAds();

  @override
  Future<bool> privacyChoicesRequired() async =>
      await ConsentInformation.instance.getPrivacyOptionsRequirementStatus() ==
      PrivacyOptionsRequirementStatus.required;

  @override
  Future<void> showPrivacyChoices() => ConsentForm.showPrivacyOptionsForm((e) {
    if (e != null) debugPrint('[Ads] privacy choices: ${e.errorCode} ${e.message}');
  });

  @override
  Future<void> start() async {
    // Only ads suitable for everyone, whatever the app's own rating is.
    await MobileAds.instance.updateRequestConfiguration(
      RequestConfiguration(maxAdContentRating: MaxAdContentRating.g),
    );
    await MobileAds.instance.initialize();
  }

  @override
  Future<LoadedBanner?> loadBanner(String unitId) async {
    final done = Completer<LoadedBanner?>();
    const size = AdSize.banner; // 320 x 50, the smallest
    late final BannerAd ad;
    ad = BannerAd(
      adUnitId: unitId,
      size: size,
      request: request,
      listener: BannerAdListener(
        onAdLoaded: (_) {
          if (done.isCompleted) return;
          done.complete(LoadedBanner(
            child: AdWidget(ad: ad),
            size: Size(size.width.toDouble(), size.height.toDouble()),
            dispose: ad.dispose,
          ));
        },
        onAdFailedToLoad: (failed, e) {
          failed.dispose();
          if (!done.isCompleted) done.complete(null);
        },
      ),
    );
    await ad.load();
    return done.future;
  }
}
