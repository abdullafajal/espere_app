/// Thin wrapper around the native auto-capture channels (Android only).
/// See android/.../autocapture/AutoCaptureBridge.kt.
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class AutoCaptureSource {
  final String id;
  final String label;
  const AutoCaptureSource(this.id, this.label);
}

class AutoCaptureChannel {
  AutoCaptureChannel._();

  static const _method = MethodChannel('com.example.espere_app/auto_capture');
  static const _events = EventChannel('com.example.espere_app/auto_capture_events');

  static bool get isSupported => !kIsWeb && Platform.isAndroid;

  /// Fires when the listener queued new candidate events, or "Save place" saved a place.
  static Stream<void> get newEvents => isSupported
      ? _events.receiveBroadcastStream().map((_) {})
      : const Stream<void>.empty();

  static Future<T?> _call<T>(String method, [Map<String, dynamic>? args]) async {
    if (!isSupported) return null;
    try {
      return await _method.invokeMethod<T>(method, args);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      debugPrint('[AutoCapture] $method failed: ${e.code}');
      return null;
    }
  }

  /// False when this build does not include the notification listener (website APK).
  static Future<bool> isAvailable() async => (await _call<bool>('isAvailable')) ?? false;

  static Future<bool> isPermissionGranted() async =>
      (await _call<bool>('isPermissionGranted')) ?? false;

  static Future<void> openPermissionSettings() => _call<void>('openPermissionSettings');

  static Future<List<Map<dynamic, dynamic>>> getPendingEvents() async {
    final list = await _call<List<dynamic>>('getPendingEvents');
    return (list ?? const []).whereType<Map<dynamic, dynamic>>().toList();
  }

  static Future<void> ackEvents(List<String> ids) async {
    if (ids.isEmpty) return;
    await _call<void>('ackEvents', {'ids': ids});
  }

  static Future<void> clearAll() => _call<void>('clearAll');

  static Future<void> setConfig({required bool enabled, required List<String> disabledGroups}) =>
      _call<void>('setConfig', {'enabled': enabled, 'disabledGroups': disabledGroups});

  static Future<List<AutoCaptureSource>> getSources() async {
    final list = await _call<List<dynamic>>('getSources') ?? const [];
    return list
        .whereType<Map<dynamic, dynamic>>()
        .map((m) => AutoCaptureSource(m['id'].toString(), m['label'].toString()))
        .toList();
  }

  /// A payment may be being added in the background right now (the app was closed): wait for it,
  /// so two copies of Espere never write at the same time. Answers at once otherwise.
  static Future<void> waitForBackground() => _call<void>('waitForBackground')
      .timeout(const Duration(seconds: 4), onTimeout: () => null);

  /// The background run is finished; Android can stop it.
  static Future<void> backgroundDone() => _call<void>('backgroundDone');

  static Future<void> showAddedNotification(
          {required String title, required String body, required int entryId, bool askPlace = false}) =>
      _call<void>('showAddedNotification',
          {'title': title, 'body': body, 'entryId': entryId, 'askPlace': askPlace});

  /// Places read with "Save place" on the notification (SavePlaceActivity.kt), not on their
  /// entries yet.
  static Future<List<({int entryId, double latitude, double longitude})>> getSavedPlaces() async {
    final list = debugSavedPlaces ?? await _call<List<dynamic>>('getSavedPlaces') ?? const [];
    return [
      for (final m in list.whereType<Map<dynamic, dynamic>>())
        (
          entryId: (m['entryId'] as num).toInt(),
          latitude: (m['latitude'] as num).toDouble(),
          longitude: (m['longitude'] as num).toDouble(),
        ),
    ];
  }

  static Future<void> removeSavedPlace(int entryId) async {
    debugSavedPlaces?.removeWhere((m) => (m as Map)['entryId'] == entryId);
    await _call<void>('removeSavedPlace', {'entryId': entryId});
  }

  /// Tests: stands in for the places saved natively.
  @visibleForTesting
  static List<dynamic>? debugSavedPlaces;
}
