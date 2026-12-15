import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../services/auth_service.dart';

/// Disk + memory cache for profile photos (no extra packages needed).
///
/// * Kept in the app's own storage (not the temporary folder the phone may empty), so
///   photos show offline and after a restart.
/// * First load downloads the file once; next loads read it from disk.
/// * Photos on our server (`/api/avatar/<id>/`) are fetched with the sign-in token.
/// * Each photo is also kept under its address without `?v=`, so while a new version
///   can't be fetched (offline) the person's last photo still shows.
/// * Concurrent requests for the same URL share a single download.
class AvatarCache {
  AvatarCache._();

  static Directory? _dir;
  static final Map<String, Future<Uint8List?>> _inFlight = {};
  static const _maxAge = Duration(days: 120);

  static Future<Directory> _cacheDir() async {
    if (_dir != null) return _dir!;
    final base = await getApplicationSupportDirectory();
    final d = Directory('${base.path}/avatar_cache');
    if (!await d.exists()) await d.create(recursive: true);
    _dir = d;
    _prune(d);
    return d;
  }

  // Two 32-bit FNV-1a style hashes -> stable, filesystem-safe file name
  // (kept within 32-bit math so it also behaves on web).
  static String _name(String url) {
    var h1 = 0x811c9dc5;
    var h2 = 0x01000193;
    for (final c in url.codeUnits) {
      h1 = ((h1 ^ c) * 0x01000193) & 0xFFFFFFFF;
      h2 = ((h2 * 31) + c) & 0xFFFFFFFF;
    }
    return '${h1.toRadixString(16)}${h2.toRadixString(16)}_${url.length}';
  }

  static Future<void> _prune(Directory d) async {
    try {
      final cutoff = DateTime.now().subtract(_maxAge);
      await for (final f in d.list()) {
        if (f is File && (await f.lastModified()).isBefore(cutoff)) {
          await f.delete();
        }
      }
    } catch (_) {}
  }

  /// The address without its `?v=…`: the person's photo, whatever version.
  static String _latestKey(String url) {
    final q = url.indexOf('?');
    return q < 0 ? url : url.substring(0, q);
  }

  static Future<void> _write(File file, Uint8List bytes) async {
    // Atomically, so a half-written file is never read.
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(file.path);
  }

  /// Keeps [bytes] as the photo at [url] (and as that person's latest), e.g. right after
  /// the user picked a new photo, so it shows at once and offline.
  static Future<void> put(String url, Uint8List bytes) async {
    if (url.isEmpty || bytes.isEmpty) return;
    try {
      final dir = await _cacheDir();
      await _write(File('${dir.path}/${_name(url)}'), bytes);
      await _write(File('${dir.path}/${_name(_latestKey(url))}'), bytes);
    } catch (_) {}
  }

  static Future<Map<String, String>> _headersFor(String url) async {
    if (!url.contains('/api/')) return const {};
    try {
      final token = await AuthService.getToken();
      if (token != null && token.isNotEmpty) return {'Authorization': 'Bearer $token'};
    } catch (_) {}
    return const {};
  }

  /// Returns the image bytes from disk, downloading them if needed.
  static Future<Uint8List?> load(String url) {
    return _inFlight.putIfAbsent(url, () async {
      File? latest;
      try {
        final dir = await _cacheDir();
        final file = File('${dir.path}/${_name(url)}');
        latest = File('${dir.path}/${_name(_latestKey(url))}');
        if (await file.exists()) {
          final bytes = await file.readAsBytes();
          if (bytes.isNotEmpty) {
            unawaited(file.setLastModified(DateTime.now()).catchError((_) {}));
            return bytes;
          }
        }
        final res = await http
            .get(Uri.parse(url), headers: await _headersFor(url))
            .timeout(const Duration(seconds: 15));
        if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
          await _write(file, res.bodyBytes);
          if (latest.path != file.path) await _write(latest, res.bodyBytes);
          return res.bodyBytes;
        }
        // The photo is gone from the server: forget the old copy too.
        if (res.statusCode == 404 && await latest.exists()) await latest.delete();
        return null;
      } catch (_) {
        // Offline or the server didn't answer: the last photo we had for this person.
        try {
          if (latest != null && await latest.exists()) {
            final bytes = await latest.readAsBytes();
            if (bytes.isNotEmpty) return bytes;
          }
        } catch (_) {}
        return null;
      } finally {
        // allow retry after failure / completion
        unawaited(Future.microtask(() => _inFlight.remove(url)));
      }
    });
  }

  /// Download avatars in the background so they are ready before being shown.
  static void warmUp(Iterable<String?> urls) {
    for (final u in urls) {
      if (u != null && u.isNotEmpty) unawaited(load(u));
    }
  }

  /// Forget a URL (use after the user uploads a new avatar to the same URL).
  static Future<void> evict(String? url) async {
    if (url == null || url.isEmpty) return;
    try {
      final dir = await _cacheDir();
      final file = File('${dir.path}/${_name(url)}');
      if (await file.exists()) await file.delete();
    } catch (_) {}
    PaintingBinding.instance.imageCache.clear();
  }
}

/// ImageProvider backed by [AvatarCache].
class CachedAvatarProvider extends ImageProvider<CachedAvatarProvider> {
  final String url;
  const CachedAvatarProvider(this.url);

  @override
  Future<CachedAvatarProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<CachedAvatarProvider>(this);

  @override
  ImageStreamCompleter loadImage(
    CachedAvatarProvider key,
    ImageDecoderCallback decode,
  ) {
    return MultiFrameImageStreamCompleter(
      codec: _load(key, decode),
      scale: 1.0,
      debugLabel: key.url,
    );
  }

  Future<ui.Codec> _load(
    CachedAvatarProvider key,
    ImageDecoderCallback decode,
  ) async {
    final bytes = await AvatarCache.load(key.url);
    if (bytes == null || bytes.isEmpty) {
      // Not cached in imageCache so a later attempt can retry.
      PaintingBinding.instance.imageCache.evict(key);
      throw Exception('Failed to load avatar: ${key.url}');
    }
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    return decode(buffer);
  }

  @override
  bool operator ==(Object other) =>
      other is CachedAvatarProvider && other.url == url;

  @override
  int get hashCode => url.hashCode;
}

/// Drop-in avatar image: cached, down-sampled to its display size, fades in,
/// and shows [fallback] while loading or if loading fails.
class CachedAvatarImage extends StatelessWidget {
  final String url;
  final double size;
  final BoxFit fit;
  final Widget fallback;

  const CachedAvatarImage({
    super.key,
    required this.url,
    required this.size,
    required this.fallback,
    this.fit = BoxFit.cover,
  });

  @override
  Widget build(BuildContext context) {
    final px = (size * MediaQuery.devicePixelRatioOf(context)).round();
    return SizedBox(
      width: size,
      height: size,
      child: Image(
        image: ResizeImage(CachedAvatarProvider(url), width: px, height: px),
        width: size,
        height: size,
        fit: fit,
        gaplessPlayback: true,
        frameBuilder: (context, child, frame, wasSync) {
          if (wasSync) return child;
          return Stack(
            fit: StackFit.expand,
            children: [
              fallback,
              AnimatedOpacity(
                opacity: frame == null ? 0 : 1,
                duration: const Duration(milliseconds: 180),
                child: child,
              ),
            ],
          );
        },
        errorBuilder: (_, __, ___) => fallback,
      ),
    );
  }
}
