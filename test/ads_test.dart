import 'package:espere_app/services/ads.dart';
import 'package:espere_app/widgets/reports_ad.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const appId = 'ca-app-pub-1234567890123456~1234567890';
const unitId = 'ca-app-pub-1234567890123456/1234567890';

AdsConfig config({
  bool enabled = true,
  bool play = true,
  bool debug = false,
  String app = appId,
  String unit = unitId,
}) => AdsConfig(enabled: enabled, playBuild: play, debug: debug, appId: app, unitId: unit);

class FakeBackend implements AdsBackend {
  FakeBackend({this.consent = true, this.fill = true, this.updateFails = false});
  final bool consent, fill, updateFails;
  final calls = <String>[];
  int disposed = 0;

  @override
  Future<void> updateConsent() async {
    calls.add('update');
    if (updateFails) throw 'no network';
  }

  @override
  Future<void> askConsentIfNeeded() async => calls.add('ask');
  @override
  Future<bool> canRequestAds() async => consent;
  @override
  Future<bool> privacyChoicesRequired() async => true;
  @override
  Future<void> showPrivacyChoices() async => calls.add('choices');
  @override
  Future<void> start() async => calls.add('start');
  @override
  Future<LoadedBanner?> loadBanner(String unitId) async {
    calls.add('load $unitId');
    if (!fill) return null;
    return LoadedBanner(
      child: const ColoredBox(color: Colors.grey),
      size: const Size(320, 50),
      dispose: () => disposed++,
    );
  }
}

void main() {
  tearDown(() => Ads.instance = Ads());

  group('which builds have ads', () {
    test('the website build has none, even with ids', () async {
      expect(config(play: false).on, isFalse);
      final b = FakeBackend();
      final ads = Ads(config: config(play: false), backend: b, online: () => true);
      expect(await ads.banner(), isNull);
      expect(await ads.privacyChoicesRequired(), isFalse);
      expect(b.calls, isEmpty, reason: 'not even consent is asked');
    });

    test('the Play build needs both real ids', () {
      expect(config().on, isTrue);
      expect(config(app: '').on, isFalse);
      expect(config(unit: '').on, isFalse);
      expect(config(app: 'YOUR_ID').on, isFalse);
    });

    test('one switch turns every ad off', () {
      expect(config(enabled: false).on, isFalse);
      expect(config(enabled: false, debug: true).on, isFalse);
    });

    test('debug runs use only the Google test banner', () {
      expect(config(debug: true).bannerId, AdsConfig.testBannerId);
      expect(config().bannerId, unitId);
    });
  });

  group('consent', () {
    test('without consent the ad SDK is never started', () async {
      final b = FakeBackend(consent: false);
      expect(await Ads(config: config(), backend: b, online: () => true).banner(), isNull);
      expect(b.calls, ['update', 'ask']);
    });

    test('consent is settled before the SDK starts and an ad is asked for', () async {
      final b = FakeBackend();
      final ads = Ads(config: config(), backend: b, online: () => true);
      expect(await ads.banner(), isNotNull);
      expect(b.calls, ['update', 'ask', 'start', 'load $unitId']);
      await ads.banner();
      expect(b.calls.where((c) => c == 'start').length, 1);
    });

    test('a failed consent check with no earlier consent shows nothing', () async {
      final b = FakeBackend(consent: false, updateFails: true);
      expect(await Ads(config: config(), backend: b, online: () => true).banner(), isNull);
      expect(b.calls, ['update']);
    });
  });

  test('requests are non-personalised and say nothing about the person', () {
    const r = GoogleAdsBackend.request;
    expect(r.nonPersonalizedAds, isTrue);
    expect(r.keywords, isNull);
    expect(r.contentUrl, isNull);
    expect(r.neighboringContentUrls, isNull);
    expect(r.extras, isNull);
  });

  group('the strip in Reports', () {
    Future<void> show(WidgetTester t, FakeBackend b, {AdsConfig? c, bool online = true}) async {
      Ads.instance = Ads(config: c ?? config(), backend: b, online: () => online);
      await t.pumpWidget(const MaterialApp(
        home: Scaffold(body: Column(children: [Expanded(child: SizedBox()), ReportsAd()])),
      ));
      await t.pumpAndSettle();
    }

    testWidgets('a loaded ad is labelled and is let go with the screen', (t) async {
      final b = FakeBackend();
      await show(t, b);
      expect(find.text('Ad'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      expect(b.disposed, 1);
    });

    for (final (name, b, c, online) in [
      ('the ad fails', FakeBackend(fill: false), config(), true),
      ('offline', FakeBackend(), config(), false),
      ('there is no consent', FakeBackend(consent: false), config(), true),
      ('it is the website build', FakeBackend(), config(play: false), true),
    ]) {
      testWidgets('no space when $name', (t) async {
        await show(t, b, c: c, online: online);
        expect(find.text('Ad'), findsNothing);
        expect(t.getSize(find.byType(ReportsAd)).height, 0);
      });
    }
  });
}
