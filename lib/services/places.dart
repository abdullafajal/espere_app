/// "Save where I spend": the place an expense was added, read once when it is added, or when
/// Espere opens after a payment it added by itself (AutoExpenseService.addPlaces). Only while
/// Espere is on screen, never in the background. Also the groups of places the Activity map shows.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show Locale;

import 'package:flutter/foundation.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/transaction.dart';
import 'cache_service.dart';
import 'connectivity_service.dart';
import 'transaction_store.dart';

/// A place read from the phone: where, and a short name ("Cyber Hub, Gurugram").
@immutable
class PlaceFix {
  final double latitude;
  final double longitude;
  final String name;

  /// Read while the phone shares only its approximate location (can be a few km off).
  final bool approximate;

  /// How close the fix is, in metres (null for a saved place).
  final double? accuracy;
  const PlaceFix(this.latitude, this.longitude, this.name, {this.approximate = false, this.accuracy});

  PlaceFix named(String n) => PlaceFix(latitude, longitude, n, approximate: approximate, accuracy: accuracy);

  /// The place saved on an entry, if it has one.
  static PlaceFix? of(TransactionModel t) =>
      t.hasPlace ? PlaceFix(t.latitude!, t.longitude!, t.place.trim()) : null;

  /// For the entry's data (cache and server).
  Map<String, Object?> toJson() => {'latitude': latitude, 'longitude': longitude, 'place': name};

  /// Clears an entry's place.
  static const Map<String, Object?> none = {'latitude': null, 'longitude': null, 'place': ''};
}

/// Why a place couldn't be read.
enum PlaceDenied { off, denied, forever }

class Places {
  Places._();

  static const kOn = 'places_on';

  /// Whether the person turned on "Save where I spend".
  static Future<bool> isOn() async => (await SharedPreferences.getInstance()).getBool(kOn) ?? false;

  static Future<void> setOn(bool on) async => (await SharedPreferences.getInstance()).setBool(kOn, on);

  /// Asks for location while the app is in use. Null when allowed, else why not.
  static Future<PlaceDenied?> ask() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return PlaceDenied.off;
      var p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
      if (p == LocationPermission.deniedForever) return PlaceDenied.forever;
      if (p == LocationPermission.denied || p == LocationPermission.unableToDetermine) return PlaceDenied.denied;
      return null;
    } catch (_) {
      return PlaceDenied.denied;
    }
  }

  static Future<void> openSettings() => Geolocator.openAppSettings();

  /// Whether the phone gives Espere only its approximate location (Android 12+ / iOS 14+
  /// "Approximate"): then a fix can be a few km off, so the place name is a nearby area.
  static Future<bool> isApproximate() async {
    try {
      return await Geolocator.getLocationAccuracy() == LocationAccuracyStatus.reduced;
    } catch (_) {
      return false;
    }
  }

  /// Good enough to stop waiting: a fix this close (in metres) names the right area.
  static const _goodEnough = 25.0;

  /// Where the phone is now, with a short name, or null (off, not allowed, no fix in time).
  /// Never asks for permission: that happens once, when the person turns it on.
  static Future<PlaceFix?> here() async {
    final fix = await locate();
    if (fix == null || fix.name.isNotEmpty) return fix;
    return fix.named(await nameOf(fix.latitude, fix.longitude));
  }

  /// Where the phone is now, without waiting for the internet: GPS works offline. The name is
  /// one the person gave a spot within 250 m, else empty ([nameOf] fills it, now or later).
  ///
  /// A saved fix is used only when it is fresh and close; otherwise GPS is listened to for up to
  /// 8 seconds, stopping at the first fix within [_goodEnough], and the closest one is kept. With
  /// no fix at all (indoors, slow start), a saved fix from the last 10 minutes is used.
  /// Previews: where [locate] says the phone is, after [debugWait].
  @visibleForTesting
  static PlaceFix? debugHere;
  /// As the name of [debugHere]: GPS finds nothing.
  @visibleForTesting
  static const debugNothing = '\u0000none';
  @visibleForTesting
  static Duration debugWait = Duration.zero;

  /// "Save where I spend" is on and location is allowed, so [locate] will really look (Quick Add
  /// shows "Finding location…" only then).
  static Future<bool> canLocate() async {
    if (debugHere != null) return true;
    try {
      if (!await isOn()) return false;
      final p = await Geolocator.checkPermission();
      return p == LocationPermission.always || p == LocationPermission.whileInUse;
    } catch (_) {
      return false;
    }
  }

  static Future<PlaceFix?>? _looking;

  /// Two askers at once (an open entry and a payment just added) share one look.
  static Future<PlaceFix?> locate() => _looking ??= _locate().whenComplete(() => _looking = null);

  static Future<PlaceFix?> _locate() async {
    if (debugHere != null) {
      if (debugWait > Duration.zero) await Future<void>.delayed(debugWait);
      return debugHere?.name == debugNothing ? null : debugHere;
    }
    try {
      if (!await isOn()) return null;
      final p = await Geolocator.checkPermission();
      if (p != LocationPermission.always && p != LocationPermission.whileInUse) return null;
      Position? best;
      final last = await Geolocator.getLastKnownPosition();
      final age = last == null ? null : DateTime.now().difference(last.timestamp);
      if (last != null && age!.inSeconds < 30 && last.accuracy <= _goodEnough) {
        best = last;
      } else {
        best = await _listen(const Duration(seconds: 8));
        if (best == null) {
          try {
            best = await Geolocator.getCurrentPosition(
              locationSettings: const LocationSettings(accuracy: LocationAccuracy.best, timeLimit: Duration(seconds: 10)),
            );
          } catch (_) {
            if (last != null && age!.inMinutes < 10 && last.accuracy <= 150) best = last;
          }
        }
      }
      if (best == null) return null;
      final lat = double.parse(best.latitude.toStringAsFixed(5));
      final lng = double.parse(best.longitude.toStringAsFixed(5));
      String? mine;
      try {
        mine = await _remembered(lat, lng);
      } catch (_) {}
      return PlaceFix(lat, lng, mine ?? '', approximate: await isApproximate(), accuracy: best.accuracy);
    } catch (_) {
      return null;
    }
  }

  /// The closest fix GPS gives within [limit] (null if none came).
  static Future<Position?> _listen(Duration limit) async {
    Position? best;
    final done = Completer<void>();
    final sub = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.best, distanceFilter: 0),
    ).listen(
      (pos) {
        if (best == null || pos.accuracy < best!.accuracy) best = pos;
        if (pos.accuracy <= _goodEnough && !done.isCompleted) done.complete();
      },
      onError: (_) {
        if (!done.isCompleted) done.complete();
      },
    );
    await done.future.timeout(limit, onTimeout: () {});
    await sub.cancel();
    return best;
  }

  /// A short name for a spot: the area and the city ("Cyber Hub, Gurugram"), from the phone's
  /// own geocoder (free, no key). Of the geocoder's answers, the most local one is used.
  static Future<String> nameOf(double lat, double lng) async {
    try {
      final mine = await _remembered(lat, lng);
      if (mine != null) return mine;
    } catch (_) {}
    try {
      // On a slow or lost connection the phone's geocoder can take long or never answer.
      final marks = await Geocoding(locale: const Locale('en', 'IN'))
          .placemarkFromCoordinates(lat, lng)
          .timeout(const Duration(seconds: 8));
      return bestName(marks);
    } catch (_) {}
    return '';
  }

  /// The spot of a place typed by name ("CD Chowk, Gurugram"), from the phone's own geocoder;
  /// null when it is not found or there is no internet.
  static Future<PlaceFix?> search(String name) async {
    final n = name.trim();
    if (n.isEmpty) return null;
    if (debugSearch != null) return debugSearch!(n);
    try {
      final l = await Geocoding(locale: const Locale('en', 'IN'))
          .locationFromAddress(n)
          .timeout(const Duration(seconds: 8));
      if (l.isEmpty) return null;
      return PlaceFix(double.parse(l.first.latitude.toStringAsFixed(5)),
          double.parse(l.first.longitude.toStringAsFixed(5)), n);
    } catch (_) {
      return null;
    }
  }

  @visibleForTesting
  static PlaceFix? Function(String name)? debugSearch;

  static bool _filling = false;

  /// Names places saved without one (added offline or on a slow connection), once the phone is
  /// online. A few at a time; safe to call often.
  static Future<void> fillNames() async {
    if (_filling || !ConnectivityService.isOnline) return;
    _filling = true;
    try {
      final cached = await CacheService.getCachedTransactions();
      final list = [
        for (final j in (cached?['transactions'] as List? ?? const []))
          if (j is Map<String, dynamic>) TransactionModel.fromJson(j),
      ];
      var done = 0;
      for (final t in list) {
        if (done >= 10) break;
        if (!t.hasPlace) continue;
        final n = t.place.trim();
        if (n.isNotEmpty && n != 'Pinned place') continue;
        final name = await nameOf(t.latitude!, t.longitude!);
        if (name.isEmpty) break; // still no answer: try again next time
        await TransactionStore.setPlaceName(t, name);
        done++;
      }
    } catch (_) {
    } finally {
      _filling = false;
    }
  }

  static const _kNames = 'place_names';

  /// Names the person gave places (renamed on the add screen), so the next expense there gets
  /// the same name. Kept on the phone, the newest 100.
  static Future<void> remember(PlaceFix p) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = _names(prefs.getString(_kNames))
        ..removeWhere((e) => distanceKm(e.$1, e.$2, p.latitude, p.longitude) < 0.05)
        ..insert(0, (p.latitude, p.longitude, p.name));
      await prefs.setString(
        _kNames,
        jsonEncode([for (final e in list.take(100)) [e.$1, e.$2, e.$3]]),
      );
    } catch (_) {}
  }

  /// The name the person gave the closest place within 250 m, if any.
  static Future<String?> _remembered(double lat, double lng) async {
    final prefs = await SharedPreferences.getInstance();
    return rememberedName(_names(prefs.getString(_kNames)), lat, lng);
  }

  @visibleForTesting
  static String? rememberedName(List<(double, double, String)> names, double lat, double lng) {
    String? best;
    var bestKm = 0.25;
    for (final e in names) {
      final d = distanceKm(e.$1, e.$2, lat, lng);
      if (d < bestKm) {
        bestKm = d;
        best = e.$3;
      }
    }
    return best;
  }

  static List<(double, double, String)> _names(String? raw) {
    if (raw == null) return [];
    try {
      return [
        for (final e in jsonDecode(raw) as List)
          ((e[0] as num).toDouble(), (e[1] as num).toDouble(), e[2] as String),
      ];
    } catch (_) {
      return [];
    }
  }

  static double distanceKm(double a, double b, double c, double d) => PlaceGroup.distanceKm(a, b, c, d);

  /// The neighbourhood from the full address line ("Gali 5, North Ghonda, Shahdara, Delhi 110053,
  /// India" → "North Ghonda"): the part just before the broad area the geocoder names, skipping
  /// house numbers, plus codes and roads. Null when there is none.
  @visibleForTesting
  static String? neighbourhood(Placemark m) {
    final line = m.street;
    if (line == null || !line.contains(',')) return null;
    final parts = [for (final p in line.split(',')) p.trim()]..removeWhere((p) => p.isEmpty);
    String norm(String s) => s.toLowerCase().replaceAll(RegExp(r'\s*\d{6}$'), '').trim();
    var stop = -1;
    for (final broad in [m.subLocality, m.locality, m.subAdministrativeArea, m.administrativeArea]) {
      if (broad == null || broad.trim().isEmpty) continue;
      stop = parts.indexWhere((p) => norm(p) == broad.trim().toLowerCase());
      if (stop >= 0) break;
    }
    if (stop <= 0) return null;
    final road = RegExp(r'\b(road|rd|marg|street|st|gali|lane|path|highway|hwy|flyover|bypass|expressway)\b', caseSensitive: false);
    final number = RegExp(r'^([a-z]{0,4}[\s.\-/]*(no\.?|number)?[\s.\-/]*)?\d', caseSensitive: false);
    final plus = RegExp(r'^[0-9A-Z]{4}\+[0-9A-Z]{2,}');
    for (var i = stop - 1; i >= 0; i--) {
      final p = parts[i];
      if (!RegExp('[A-Za-z]{3}').hasMatch(p) || plus.hasMatch(p) || number.hasMatch(p) || road.hasMatch(p)) continue;
      if (building.hasMatch(p)) continue;
      if (p.length > 40) continue;
      return p;
    }
    return null;
  }

  /// The widget's slip names places without the app: `PlaceNames.kt` has these same rules, so
  /// change both together.
  ///
  /// "Area, City" from all the geocoder's answers. Google lists them from the smallest area
  /// up (house, road, neighbourhood, wider area, city…), so the smallest named area wins:
  /// North Ghonda before Shahdara.
  @visibleForTesting
  static String bestName(List<Placemark> marks) {
    if (marks.isEmpty) return '';
    final area = areaName(marks);
    String? city;
    for (final m in marks) {
      city = [m.locality, m.subAdministrativeArea, m.administrativeArea].firstWhere(_useful, orElse: () => null);
      if (city != null) break;
    }
    if (area == null) {
      for (final m in marks) {
        final n = shortName(m);
        if (n.isNotEmpty) return n;
      }
      return '';
    }
    final parts = [area.trim()];
    if (city != null && city.trim().toLowerCase() != area.trim().toLowerCase()) parts.add(city.trim());
    final s = parts.join(', ');
    return s.length > 120 ? s.substring(0, 120) : s;
  }

  static bool _useful(String? s) =>
      s != null && s.trim().isNotEmpty && !RegExp(r'^[0-9A-Z]{4}\+[0-9A-Z]{2,}').hasMatch(s.trim());

  static final _road =
      RegExp(r'\b(road|rd|marg|street|st|gali|lane|path|highway|hwy|flyover|bypass|expressway)\b', caseSensitive: false);
  static final _number = RegExp(r'^([a-z]{0,4}[\s.\-/]*(no\.?|number)?[\s.\-/]*)?\d', caseSensitive: false);

  /// Whether [s] reads like the name of an area (not a house number, plus code or road).
  static bool _areaLike(String? s) {
    if (!_useful(s)) return false;
    final t = s!.trim();
    return RegExp('[A-Za-z]{3}').hasMatch(t) &&
        !_number.hasMatch(t) &&
        !_road.hasMatch(t) &&
        !building.hasMatch(t) &&
        t.length <= 40;
  }

  /// A part of a building or a plot, not an area: "Block 16", "Tower B", "Plot 4", "Gate 2",
  /// "3rd Floor". (Sector 49 and Phase 2 are areas, so they stay.)
  @visibleForTesting
  static final building = RegExp(
    r'^(block|blk|tower|twr|wing|plot|flat|house|h\.?\s?no|gate|floor|building|bldg|shop|unit|apartment|apt|door|room|suite|hall|basement)\b|\b(floor|tower|wing)$',
    caseSensitive: false,
  );

  /// The smallest named area among the answers:
  /// 1. an answer that is an area itself (no road on it), named by its feature name, smallest first;
  /// 2. the part of an address line just before the broad area ([neighbourhood]);
  /// 3. the smallest sub-locality.
  @visibleForTesting
  static String? areaName(List<Placemark> marks) {
    bool same(String a, String? b) => b != null && a.trim().toLowerCase() == b.trim().toLowerCase();
    bool broad(String n) => marks.any((m) =>
        same(n, m.locality) || same(n, m.subAdministrativeArea) || same(n, m.administrativeArea) || same(n, m.country));
    for (final m in marks) {
      final n = m.name;
      if ((m.thoroughfare ?? '').trim().isNotEmpty || (m.subThoroughfare ?? '').trim().isNotEmpty) continue;
      if (_areaLike(n) && !broad(n!)) return n.trim();
    }
    for (final m in marks) {
      final n = neighbourhood(m);
      if (n != null && !broad(n)) return n;
    }
    for (final m in marks) {
      if (_areaLike(m.subLocality) && !broad(m.subLocality!)) return m.subLocality!.trim();
    }
    return null;
  }

  /// "Area, City" from a geocoder result, skipping blanks, plus codes and repeats.
  @visibleForTesting
  static String shortName(Placemark m) {
    bool useful(String? s) => s != null && s.trim().isNotEmpty && !RegExp(r'^[0-9A-Z]{4}\+[0-9A-Z]{2,}').hasMatch(s.trim());
    final n = neighbourhood(m);
    final area = n ??
        (useful(m.subLocality)
            ? m.subLocality
            : _areaLike(m.name)
                ? m.name
                : useful(m.thoroughfare)
                    ? m.thoroughfare
                    : null);
    final city = [m.locality, m.subAdministrativeArea, m.administrativeArea].firstWhere(useful, orElse: () => null);
    final parts = <String>[];
    for (final p in [area, city]) {
      if (p != null && !parts.any((x) => x.toLowerCase() == p.trim().toLowerCase())) parts.add(p.trim());
    }
    final s = parts.join(', ');
    return s.length > 120 ? s.substring(0, 120) : s;
  }
}

/// Entries spent at one place: its name, where its pin goes, and the total.
class PlaceGroup {
  final String name;
  final double latitude;
  final double longitude;
  final List<TransactionModel> entries;
  final double total;
  const PlaceGroup(this.name, this.latitude, this.longitude, this.entries, this.total);

  int get count => entries.length;

  /// Several places as one pin (they sit too close to show apart): named after the biggest.
  static PlaceGroup merge(List<PlaceGroup> gs) => gs.length == 1
      ? gs.first
      : PlaceGroup(gs.first.name, gs.first.latitude, gs.first.longitude, [for (final g in gs) ...g.entries],
          gs.fold<double>(0, (s, g) => s + g.total));

  /// Spending at places, grouped: entries with the same name within ~1.5 km, or with no name
  /// within ~150 m, are one place. Most spent first. Money in is left out.
  static List<PlaceGroup> of(Iterable<TransactionModel> list) {
    final spots = <_Spot>[];
    for (final t in list) {
      if (!t.isExpense || !t.hasPlace) continue;
      final key = t.place.trim().toLowerCase();
      final v = double.tryParse(t.amount) ?? 0;
      _Spot? hit;
      for (final s in spots) {
        final d = distanceKm(s.lat, s.lng, t.latitude!, t.longitude!);
        if ((key.isNotEmpty && s.key == key && d < 1.5) || d < 0.15) {
          hit = s;
          break;
        }
      }
      if (hit == null) {
        spots.add(_Spot(key, t.place.trim(), t.latitude!, t.longitude!)..add(t, v));
      } else {
        hit.add(t, v);
      }
    }
    final out = [
      for (final s in spots)
        PlaceGroup(s.name.isEmpty ? 'Pinned place' : s.name, s.sumLat / s.entries.length, s.sumLng / s.entries.length,
            s.entries, s.total),
    ];
    out.sort((a, b) => b.total.compareTo(a.total));
    return out;
  }

  /// Distance between two points on Earth, in km.
  static double distanceKm(double lat1, double lng1, double lat2, double lng2) {
    const r = 6371.0;
    double rad(double d) => d * math.pi / 180;
    final dLat = rad(lat2 - lat1), dLng = rad(lng2 - lng1);
    final a = math.pow(math.sin(dLat / 2), 2) + math.cos(rad(lat1)) * math.cos(rad(lat2)) * math.pow(math.sin(dLng / 2), 2);
    return 2 * r * math.asin(math.sqrt(a.toDouble()));
  }
}

class _Spot {
  final String key;
  final String name;
  final double lat;
  final double lng;
  final entries = <TransactionModel>[];
  double total = 0, sumLat = 0, sumLng = 0;
  _Spot(this.key, this.name, this.lat, this.lng);

  void add(TransactionModel t, double v) {
    entries.add(t);
    total += v;
    sumLat += t.latitude!;
    sumLng += t.longitude!;
  }
}
