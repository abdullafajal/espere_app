/// End-to-end encryption: entries, budgets, savings and own categories are locked on the phone
/// before they are sent. The server keeps locked text only ([VaultKey]); everything it used to
/// work out comes from [VaultBook] on the phone.
///
/// [ApiService] asks [Vault.on] before every call about personal data, so the rest of the app is
/// the same with and without it. While it can't be sure ([VaultBlocked]) nothing is sent: the
/// change waits in the sync queue. An entry is never sent readable once encryption is on.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api_service.dart';
import '../cache_service.dart';
import '../connectivity_service.dart';
import '../sync_service.dart';
import 'vault_book.dart';
import 'vault_crypto.dart';

enum VaultState {
  /// Entries are kept readable on the server, as always.
  off,

  /// On, and this phone has the key.
  open,

  /// On, but this phone needs the recovery code.
  locked,

  /// Was on, and the server says it isn't any more (erased from another phone). Never followed
  /// quietly: that would send readable entries.
  erased,
}

/// Not now: no key, no answer from the server, or it is just being turned on.
class VaultBlocked implements Exception {
  const VaultBlocked();
}

/// Something the person should read.
class VaultProblem implements Exception {
  const VaultProblem(this.message);
  final String message;
}

class VaultEntry {
  VaultEntry(this.pk, this.uid, this.rev, this.kind, this.data, [this.oldId]);

  final int pk;
  final String uid;
  final int rev;
  final String kind;
  final Map<String, dynamic> data;

  /// The id it had before it was locked, so everything on the phone that points to it still does.
  final int? oldId;

  /// Above any id from before, and below the phone's temporary ids (milliseconds).
  int get id => oldId ?? 1000000000 + pk;

  Map<String, dynamic> get withId => {...data, 'id': id};
  Map<String, dynamic> get locked => {'k': kind, if (oldId != null) 'id': oldId, 'v': data};

  static VaultEntry of(int pk, String uid, int rev, Map<String, dynamic> text) => VaultEntry(
      pk, uid, rev, text['k'] as String, Map<String, dynamic>.from(text['v'] as Map), text['id'] as int?);
}

class Vault {
  Vault._();

  static const _onKey = 'vault_on'; // also read by the Quick Add widget
  static const _cacheKey = 'cache_vault';
  static const _secureKey = 'vault_key';

  static FlutterSecureStorage _secure = const FlutterSecureStorage();

  /// Tests start again with a fake store.
  @visibleForTesting
  static void reset({FlutterSecureStorage? storage}) {
    if (storage != null) _secure = storage;
    _run++;
    _clearMemory();
  }

  static final ValueNotifier<VaultState> state = ValueNotifier(VaultState.off);

  static VaultKey? _key;
  static bool _loaded = false;
  static bool _turningOn = false;
  static DateTime? _checked;
  static int _run = 0; // goes up when signed out: work still on its way stops there
  static int _seq = 0;
  static String? _carried; // the month budgets were last copied into
  static Map<int, VaultEntry> _entries = {};
  static List<Map<String, dynamic>> _system = [];
  static String _symbol = '₹';
  static int _unread = 0, _friends = 0;

  /// Entries this phone could not open (0 unless something is wrong).
  static int unreadable = 0;

  static void _clearMemory() {
    _key = null;
    _loaded = false;
    _turningOn = false;
    _checked = null;
    _seq = 0;
    _carried = null;
    _entries = {};
    _system = [];
    _pulling = null;
    _pulled = null;
    unreadable = 0;
    state.value = VaultState.off;
  }

  // ─── Is it on? ──────────────────────────────────────────────────────

  static Future<void> _load() async {
    if (_loaded) return;
    final run = _run;
    final prefs = await SharedPreferences.getInstance();
    final on = prefs.getBool(_onKey) ?? false;
    VaultKey? key;
    try {
      key = VaultKey.fromStored(await _secure.read(key: _secureKey));
    } catch (e) {
      debugPrint('[Vault] Reading the key failed');
    }
    if (run != _run || _loaded) return;
    _key = key;
    try {
      final m = jsonDecode(prefs.getString(_cacheKey) ?? '') as Map;
      if (m['key'] == key?.id) {
        _entries = {
          for (final e in m['items'] as List)
            e[0] as int: VaultEntry.of(e[0] as int, e[1] as String, e[2] as int, Map<String, dynamic>.from(e[3] as Map)),
        };
        _system = [for (final c in m['system'] as List) Map<String, dynamic>.from(c as Map)];
        _symbol = m['symbol'] as String? ?? '₹';
        _carried = m['carried'] as String?;
        unreadable = m['unreadable'] as int? ?? 0;
        _seq = m['seq'] as int;
      }
    } catch (_) {
      _entries = {};
      _seq = 0;
    }
    _loaded = true;
    if (on) state.value = key == null ? VaultState.locked : VaultState.open;
  }

  static Future<void> _save() async {
    final key = _key;
    if (key == null) return;
    await (await SharedPreferences.getInstance()).setString(
      _cacheKey,
      jsonEncode({
        'key': key.id,
        'seq': _seq,
        'symbol': _symbol,
        'carried': _carried,
        'system': _system,
        'unreadable': unreadable,
        'items': [for (final e in _entries.values) [e.pk, e.uid, e.rev, e.locked]],
      }),
    );
  }

  static Future<void> _setOn(bool on) async {
    final prefs = await SharedPreferences.getInstance();
    on ? await prefs.setBool(_onKey, true) : await prefs.remove(_onKey);
  }

  /// Asks the server whether encryption is on and whose key it is. False when it didn't answer.
  static Future<bool> refresh() async {
    await _load();
    final run = _run;
    final r = await ApiService.vault('GET', '');
    if (run != _run) return false;
    if (r.status != 200 && r.status != 404) return false; // 404: a server without it
    final s = r.status == 200 ? r.body : const <String, dynamic>{};
    if (r.status == 200 && s['active'] is! bool) return false;
    _checked = DateTime.now();
    if (_turningOn) return true;
    if (s['active'] == true) {
      _unread = s['unread_notifications'] as int? ?? 0;
      _friends = s['total_friends'] as int? ?? 0;
      if (state.value == VaultState.off) await _setOn(true);
      if (run != _run) return false;
      state.value = _key?.id == s['key_id'] ? VaultState.open : VaultState.locked;
    } else if (state.value != VaultState.off) {
      state.value = VaultState.erased;
    }
    return true;
  }

  /// Whether personal data goes through here. Throws [VaultBlocked] when nothing may be sent.
  static Future<bool> get on async {
    await _load();
    if (state.value == VaultState.open && !_turningOn) return true;
    final last = _checked;
    final fresh = last != null && DateTime.now().difference(last) < const Duration(minutes: 1);
    if (!fresh && !_turningOn && !await refresh()) _blocked();
    if (_turningOn) _blocked();
    return switch (state.value) {
      VaultState.off => false,
      VaultState.open => true,
      _ => _blocked(),
    };
  }

  /// Whether it is on, from what the phone knows (no network).
  static Future<bool> get isOn async {
    await _load();
    return state.value != VaultState.off || _turningOn;
  }

  /// Counts as "no network" for the sync queue: what waits there is kept and tried again.
  static Never _blocked() {
    ApiService.noteBlocked();
    throw const VaultBlocked();
  }

  /// Signed out: the key and the copy on this phone go.
  static Future<void> forget() async {
    _run++;
    _clearMemory();
    try {
      await _secure.delete(key: _secureKey);
    } catch (_) {}
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_onKey);
    await prefs.remove(_cacheKey);
  }

  static Future<void> _keep(VaultKey key) async {
    try {
      await _secure.write(key: _secureKey, value: key.toStored());
      if (await _secure.read(key: _secureKey) == key.toStored()) return;
    } catch (_) {}
    throw const VaultProblem("Your phone couldn't keep the key safely. Nothing was changed.");
  }

  // ─── Talking to the server ──────────────────────────────────────────

  /// Runs a call; anything but success throws. Another key or encryption gone: checks what
  /// happened and blocks, so the entry waits instead of being refused.
  static Future<Map<String, dynamic>> _call(String method, String path, [Map<String, dynamic>? body]) async {
    final run = _run;
    final r = await ApiService.vault(method, path, body);
    if (run != _run) _blocked();
    if (r.status >= 200 && r.status < 300) return r.body;
    if (r.status == 409 && r.body['code'] == 'stale') return r.body;
    if (r.status == 409) {
      await refresh();
      _blocked();
    }
    throw VaultProblem('${r.body['error'] ?? "Couldn't reach the server. Please try again."}');
  }

  static List<VaultEntry?> _open(VaultKey key, List<Map> items) => [
        for (final i in items)
          () {
            try {
              return VaultEntry.of(i['id'] as int, i['uid'] as String, i['rev'] as int,
                  key.unlock(i['uid'] as String, i['blob'] as String));
            } catch (_) {
              return null;
            }
          }(),
      ];

  static Future<void>? _pulling;
  static DateTime? _pulled;

  /// Gets what changed on other phones. Asked by several screens at once, it runs once.
  static Future<void> pull({bool force = false}) {
    final running = _pulling;
    if (running != null) return running;
    final last = _pulled;
    if (!force && last != null && DateTime.now().difference(last) < const Duration(seconds: 3)) return Future.value();
    final run = _run;
    late final Future<void> p;
    p = _pull().whenComplete(() {
      if (run == _run && identical(_pulling, p)) _pulling = null;
    });
    return _pulling = p;
  }

  static Future<void> _pull() async {
    final run = _run;
    final key = _key!;
    if (_system.isEmpty) await _loadSystem();
    var changed = false, more = true, bad = 0;
    while (more) {
      final r = await _call('GET', 'items/?since=$_seq');
      if (r['key_id'] != key.id) {
        await refresh();
        _blocked();
      }
      final items = [for (final i in r['items'] as List) i as Map];
      final live = [for (final i in items) if (i['deleted'] != true) i];
      final opened = live.length > 50
          ? await compute((a) => _open(VaultKey.fromStored(a.$1)!, a.$2), (key.toStored(), live))
          : _open(key, live);
      if (run != _run) _blocked();
      for (final i in items.where((i) => i['deleted'] == true)) {
        _entries.remove(i['id']);
      }
      for (final e in opened) {
        if (e == null) {
          bad++;
        } else if ((_entries[e.pk]?.rev ?? 0) <= e.rev) {
          _entries[e.pk] = e;
        }
      }
      changed = changed || items.isNotEmpty;
      more = r['more'] == true;
      _seq = r['seq'] as int;
    }
    if (bad > 0) unreadable += bad;
    if (changed) await _save();
    await _carryBudgets();
    _pulled = DateTime.now();
  }

  static Future<void> _loadSystem() async {
    final run = _run;
    final r = await ApiService.plainCategories();
    if (run != _run) _blocked();
    if (r == null) throw const VaultProblem("Couldn't load the categories.");
    _system = [for (final c in r['categories'] as List) Map<String, dynamic>.from(c as Map)];
    _symbol = '${r['currency_symbol'] ?? '₹'}';
    await _save();
  }

  static VaultBook book() {
    List<Map<String, dynamic>> all(String kind) =>
        [for (final e in _entries.values) if (e.kind == kind) e.withId];
    return VaultBook(
      symbol: _symbol,
      systemCategories: _system,
      ownCategories: all('cat'),
      transactions: all('txn'),
      budgets: all('budget'),
      savings: all('saving'),
      overall: '${all('overall').firstOrNull?['amount'] ?? 0}',
    );
  }

  // ─── Changes ────────────────────────────────────────────────────────

  static VaultEntry? find(String kind, int id) =>
      _entries.values.where((e) => e.kind == kind && e.id == id).firstOrNull;

  static VaultEntry? only(String kind) => _entries.values.where((e) => e.kind == kind).firstOrNull;

  static Never _missing() {
    ApiService.noteStatus(404);
    throw const VaultProblem('Not found.');
  }

  /// Adds one. [name] is the same each time the same thing is sent, so a lost answer never
  /// makes it twice.
  static Future<VaultEntry> add(String kind, Map<String, dynamic> data, {String? name}) async {
    final key = _key!;
    final uid = name == null ? VaultKey.randomUid() : key.uidFor('$kind|$name');
    final blob = key.lock(uid, {'k': kind, 'v': data});
    final r = await _call('POST', 'items/', {
      'key_id': key.id,
      'items': [
        {'uid': uid, 'blob': blob},
      ],
    });
    final i = (r['items'] as List).first as Map;
    if (i['deleted'] == true) return VaultEntry(i['id'] as int, uid, i['rev'] as int, kind, data);
    final e = _open(key, [i]).first;
    if (e == null) throw const VaultProblem("This entry couldn't be saved.");
    _entries[e.pk] = e;
    await _save();
    return e;
  }

  /// Changes one. If another phone changed it first, [edit] runs again on that newer copy.
  static Future<VaultEntry> change(String kind, int id, Map<String, dynamic> Function(Map<String, dynamic>) edit) async {
    final key = _key!;
    var e = find(kind, id);
    if (e == null) {
      await pull(force: true);
      e = find(kind, id);
    }
    for (var tries = 0; e != null && tries < 5; tries++) {
      final data = edit({...e.data});
      final next = VaultEntry(e.pk, e.uid, e.rev, kind, data, e.oldId);
      final r = await _call('PUT', 'items/${e.pk}/', {
        'key_id': key.id,
        'rev': e.rev,
        'blob': key.lock(e.uid, next.locked),
      });
      final now = _open(key, [r['item'] as Map]).first;
      if (now == null) break;
      _entries[now.pk] = now;
      await _save();
      if (r['code'] != 'stale') return now;
      e = now;
    }
    if (e == null) _missing();
    ApiService.noteBlocked();
    throw const VaultProblem("Couldn't save the change. Please try again.");
  }

  static Future<void> remove(String kind, int id) async {
    var e = find(kind, id);
    if (e == null) {
      await pull(force: true);
      e = find(kind, id);
    }
    if (e == null) _missing();
    await _call('DELETE', 'items/${e.pk}/?key_id=${_key!.id}');
    _entries.remove(e.pk);
    await _save();
  }

  /// Copies the budgets that repeat into a new month, once.
  static Future<void> _carryBudgets() async {
    final now = DateTime.now();
    final month = VaultBook.monthKey(now);
    if (_carried == month) return;
    for (final b in book().carriedInto(now)) {
      await add('budget', b, name: 'carry|$month|${b['category_id']}');
    }
    _carried = month;
    await _save();
  }

  static Future<Map<String, dynamic>> dashboard(String? month) async {
    if (month == null) await refresh(); // unread notifications and friends
    await pull();
    return book().dashboard(
      now: DateTime.now(),
      month: month,
      user: await CacheService.getCachedUser() ?? const {},
      unread: _unread,
      friends: _friends,
    );
  }

  static Future<Map<String, dynamic>> categories() async {
    await _loadSystem();
    await pull();
    return {'categories': book().categories(), 'currency_symbol': _symbol};
  }

  // ─── Turning it on, a new phone, a new code ─────────────────────────

  static const _offline = VaultProblem('You need the internet for this. Please try again.');

  /// Locks everything with a new key that [code] opens. The readable copy on the server is
  /// deleted only after every entry arrived locked and was opened again on this phone. Any
  /// failure before that leaves everything as it was.
  static Future<void> turnOn(RecoveryCode code, {void Function(double done)? progress}) async {
    if (!ConnectivityService.isOnline) throw _offline;
    await SyncService.syncAll();
    if (await CacheService.getSyncQueue().then((q) => q.isNotEmpty)) {
      throw const VaultProblem('Some entries are still waiting to be sent. Please try again in a minute.');
    }
    if (!await refresh()) throw _offline;
    if (state.value != VaultState.off) throw const VaultProblem('Encryption is already on.');
    _turningOn = true;
    final run = _run;
    final key = VaultKey.create();
    var kept = false;
    try {
      final plain = await _call('GET', 'plain/');
      final wrapped = key.wrap(code);
      VaultKey.unwrap(key.id, wrapped, code);
      final items = await compute(_lockAll, (key.toStored(), plain));
      progress?.call(0.1);
      await _call('POST', 'setup/', {'key_id': key.id, 'wrapped_key': wrapped, 'proof': key.proof});
      for (var i = 0; i < items.length; i += 100) {
        final part = items.sublist(i, i + 100 > items.length ? items.length : i + 100);
        final r = await _call('POST', 'items/', {'key_id': key.id, 'items': part});
        final back = r['items'] as List;
        for (var k = 0; k < part.length; k++) {
          if (back.length != part.length || back[k]['uid'] != part[k]['uid'] || back[k]['blob'] != part[k]['blob']) {
            throw const VaultProblem("An entry didn't arrive correctly. Nothing was changed. Please try again.");
          }
        }
        progress?.call(0.1 + 0.8 * (i + part.length) / items.length);
      }
      // Before the last step: if its answer gets lost, this phone still has the key.
      await _keep(key);
      kept = true;
      _key = key;
      await _call('POST', 'activate/', {'key_id': key.id, 'stamp': plain['stamp'], 'count': items.length});
    } catch (e) {
      if (run == _run) {
        // The answer may be lost although it worked: ask.
        _turningOn = false;
        final known = kept && await refresh();
        if (state.value != VaultState.open) {
          if (kept && known) {
            _key = null;
            try {
              await _secure.delete(key: _secureKey);
            } catch (_) {}
          }
          if (e is VaultBlocked) {
            throw const VaultProblem('Something changed on another phone meanwhile. Nothing was changed. Please try again.');
          }
          if (kept && !known) {
            throw const VaultProblem(
                'The connection was lost at the last step. Keep your recovery code: encryption may already be on.');
          }
          if (e is VaultProblem) rethrow;
          throw _offline;
        }
      } else {
        rethrow;
      }
    }
    await _setOn(true);
    _turningOn = false;
    _checked = DateTime.now();
    state.value = VaultState.open;
    progress?.call(1);
    await SyncService.syncAll();
  }

  /// Everything from the server's `plain/`, locked and opened once more to be sure.
  static List<Map<String, dynamic>> _lockAll((String, Map<String, dynamic>) a) {
    final key = VaultKey.fromStored(a.$1)!;
    final out = <Map<String, dynamic>>[];
    void put(String kind, Map<String, dynamic> data, {bool keepId = true, String? uid}) {
      final text = {
        'k': kind,
        if (keepId) 'id': data['id'],
        'v': {...data}..remove('id'),
      };
      final u = uid ?? VaultKey.randomUid();
      final blob = key.lock(u, text);
      if (jsonEncode(key.unlock(u, blob)) != jsonEncode(text)) throw const WrongKey();
      out.add({'uid': u, 'blob': blob});
    }

    for (final (kind, list) in const [('cat', 'categories'), ('txn', 'transactions'), ('budget', 'budgets'), ('saving', 'savings')]) {
      for (final d in a.$2[list] as List) {
        put(kind, Map<String, dynamic>.from(d as Map));
      }
    }
    if (VaultBook.cents(a.$2['overall']) > 0) {
      put('overall', {'amount': a.$2['overall']}, keepId: false, uid: key.uidFor('overall|1'));
    }
    return out;
  }

  /// A new phone: opens the key with the recovery code.
  static Future<void> unlock(String typed) async {
    final code = RecoveryCode.parse(typed);
    if (code == null) throw const VaultProblem("That isn't a recovery code. Check each letter.");
    final r = await ApiService.vault('GET', '');
    if (r.status != 200) throw _offline;
    if (r.body['active'] != true) {
      await refresh();
      throw const VaultProblem('Encryption is not on for this account any more.');
    }
    final VaultKey key;
    try {
      key = VaultKey.unwrap(r.body['key_id'] as String, r.body['wrapped_key'] as String, code);
    } on WrongKey {
      throw const VaultProblem("This code doesn't open your entries. It may be an older one.");
    }
    await _keep(key);
    _key = key;
    _entries = {};
    _seq = 0;
    _pulled = null;
    await _setOn(true);
    state.value = VaultState.open;
    await SyncService.syncAll();
  }

  /// Replaces the recovery code; the old one stops working.
  static Future<void> changeCode(RecoveryCode code) async {
    if (!await on) throw const VaultProblem('Encryption is not on.');
    final key = _key!;
    await _call('PUT', 'key/', {'key_id': key.id, 'proof': key.proof, 'wrapped_key': key.wrap(code)});
  }

  /// The code is lost: deletes the locked entries everywhere and starts with none.
  static Future<void> erase() async {
    final r = await ApiService.vault('POST', 'erase/', {'confirm': 'ERASE'});
    if (r.status != 200) throw _offline;
    await startFresh();
  }

  /// After an erase: this phone starts with no entries too.
  static Future<void> startFresh() async {
    await forget();
    await CacheService.clearAll();
    await SyncService.syncAll();
  }
}
