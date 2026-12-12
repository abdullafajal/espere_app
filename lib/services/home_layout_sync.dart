/// Keeps a copy of the Home layout on the server, so a reinstall or a new phone shows the same
/// Home (and the same lock). The newer of the phone's copy and the server's wins, by the time
/// saved with it (`t`).
library;

import 'package:flutter/foundation.dart';

import 'api_service.dart';
import 'cache_service.dart';
import 'home_layout.dart';
import 'sync_service.dart';

class HomeLayoutSync {
  HomeLayoutSync._();

  static const entity = 'home_layout';

  /// Bumps when the phone's layout was replaced (by the server's copy, or the lock in Settings),
  /// so Home loads it again.
  static final changed = ValueNotifier<int>(0);

  static void init() => HomeLayout.onSaved = push;

  static int _time(Map<String, dynamic>? j) => (j?['t'] as num?)?.toInt() ?? 0;

  /// Queues the saved layout for the server (only the latest one is kept in the queue).
  static Future<void> push(Map<String, dynamic> saved) async {
    final queue = await CacheService.getSyncQueue();
    for (final o in queue.where((o) => o['entity'] == entity).toList()) {
      await CacheService.removeFromSyncQueue(o['id'] as String);
    }
    await SyncService.queueOperation(action: 'save', entity: entity, data: {'layout': saved});
  }

  /// Fetches the server's copy and keeps the newer one.
  static Future<void> pull() async {
    if (await SyncService.hasPending(entity)) return;
    final res = await ApiService.getHomeLayout();
    if (!res.isSuccess) return;
    final remote = res.data;
    final local = await HomeLayout.loadRaw();
    if (remote == null) {
      // Nothing on the server yet: send what this phone has (a Home set up before this).
      if (local != null) await push({...local, 't': _time(local) == 0 ? DateTime.now().millisecondsSinceEpoch : _time(local)});
      return;
    }
    if (local == null || _time(remote) > _time(local)) {
      await HomeLayout.saveRaw(remote);
      changed.value++;
    } else if (_time(local) > _time(remote)) {
      await push(local);
    }
  }

  /// Locks or unlocks Home (Settings), saved and sent like any change.
  static Future<void> setLocked(bool on) async {
    final l = await HomeLayout.load();
    await l.copyWith(locked: on, setUp: true).save();
    changed.value++;
  }
}
