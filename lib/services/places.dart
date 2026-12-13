/// "Save where I spend": the place an expense was added, read once when it is added (only
/// while the app is open, never in the background), and the groups of places the Activity
/// map shows.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show Locale;

import 'package:flutter/foundation.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/transaction.dart';

/// A place read from the phone: where, and a short name ("Cyber Hub, Gurugram").
@immutable
class PlaceFix {
  final double latitude;
  final double longitude;
  final String name;

  /// Read while the phone shares only its approximate location (can be a few km off).
  final bool approximate;
  const PlaceFix(this.latitude, this.longitude, this.name, {this.approximate = false});

  PlaceFix named(String n) => PlaceFix(latitude, longitude, n, approximate: approximate);

  /// The place saved on an entry, if it has one.
  static PlaceFix? of(TransactionModel t) =>
      t.hasPlace ? PlaceFix(t.latitude!, t.longitude!, t.place.trim().isEmpty ? 'Pinned place' : t.place.trim()) : null;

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
  ///
  /// A saved fix is used only when it is fresh and close; otherwise GPS is listened to for up to
  /// 8 seconds, stopping at the first fix within [_goodEnough], and the closest one is kept.
  static Future<PlaceFix?> here() async {
    try {
      if (!await isOn()) return null;
      final p = await Geolocator.checkPermission();
      if (p != LocationPermission.always && p != LocationPermission.whileInUse) return null;
      Position? best;
      final last = await Geolocator.getLastKnownPosition();
      if (last != null && DateTime.now().difference(last.timestamp).inSeconds < 30 && last.accuracy <= _goodEnough) {
        best = last;
      } else {
        best = await _listen(const Duration(seconds: 8));
        best ??= await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(accuracy: LocationAccuracy.best, timeLimit: Duration(seconds: 10)),
        );
      }
      final lat = double.parse(best.latitude.toStringAsFixed(5));
      final lng = double.parse(best.longitude.toStringAsFixed(5));
      return PlaceFix(lat, lng, await nameOf(lat, lng), approximate: await isApproximate());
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
      final marks = await Geocoding(locale: const Locale('en', 'IN')).placemarkFromCoordinates(lat, lng);
      final name = bestName(marks);
      if (name.isNotEmpty) return name;
    } catch (_) {}
    return 'Pinned place';
  }

  /// The name from the most local answer: one with a neighbourhood (sub-locality) first.
  @visibleForTesting
  static String bestName(List<Placemark> marks) {
    bool has(String? s) => s != null && s.trim().isNotEmpty;
    final local = marks.where((m) => has(m.subLocality));
    for (final m in [...local, ...marks]) {
      final n = shortName(m);
      if (n.isNotEmpty) return n;
    }
    return '';
  }

  /// "Area, City" from a geocoder result, skipping blanks, plus codes and repeats.
  @visibleForTesting
  static String shortName(Placemark m) {
    bool useful(String? s) => s != null && s.trim().isNotEmpty && !RegExp(r'^[0-9A-Z]{4}\+[0-9A-Z]{2,}').hasMatch(s.trim());
    final area = [m.subLocality, m.name, m.thoroughfare].firstWhere(useful, orElse: () => null);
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
