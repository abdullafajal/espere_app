/// Auto-track payments: turns payment notifications into transactions, on device.
///
/// Flow: native listener → encrypted queue → [drain] → [NotificationParser] →
/// [AutoDedupEngine] → same insert path as the manual form (cache + optimistic dashboard +
/// SyncService.queueOperation). High-confidence payments are added; low-confidence ones go
/// to the Review list. Off by default; enabled only after the Prominent Disclosure and the
/// system Notification-access permission.
///
/// Every entry added this way carries an "Auto" tag until the person has looked at it on the
/// "Added for you" screen ([entries], [markChecked]). Kept on this phone only.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/transaction.dart';
import 'auto_capture_channel.dart';
import 'auto_capture_store.dart';
import 'auto_category_rules.dart';
import 'auto_dedup_engine.dart';
import 'cache_service.dart';
import 'connectivity_service.dart';
import 'notification_parser.dart';
import 'places.dart';
import 'sync_service.dart';
import 'transaction_store.dart';
import 'widget_service.dart';

class AutoTrackSettings {
  final bool enabled;
  final bool consent;
  final bool permissionGranted;
  final bool includeIncome;
  final bool notifyOnAdd;
  final Set<String> disabledSources;

  const AutoTrackSettings({
    required this.enabled,
    required this.consent,
    required this.permissionGranted,
    required this.includeIncome,
    required this.notifyOnAdd,
    required this.disabledSources,
  });
}

/// One item of the Review list (parsed fields only).
class ReviewItem {
  final String id;
  final AutoTxn txn;

  /// An entry added by hand that looks like the same payment.
  final TransactionModel? twin;
  const ReviewItem(this.id, this.txn, {this.twin});
}

/// An entry Espere added by itself.
class AutoEntry {
  final TransactionModel txn;
  final String? source;
  final bool checked;

  /// An entry added by hand that looks like the same payment.
  final TransactionModel? twin;
  const AutoEntry(this.txn, {this.source, this.checked = false, this.twin});
}

/// What the "Added for you" screen and Home's pill show.
class AutoEntries {
  /// Waiting for a look, newest first.
  final List<AutoEntry> toCheck;

  /// Payments Espere was not sure about: not added yet.
  final List<ReviewItem> unsure;

  /// Already looked at, newest first.
  final List<AutoEntry> checked;
  const AutoEntries({this.toCheck = const [], this.unsure = const [], this.checked = const []});

  int get waiting => toCheck.length + unsure.length;
}

class AutoExpenseService {
  AutoExpenseService._();

  static const _kEnabled = 'auto_track_enabled';
  static const _kConsent = 'auto_track_consent';
  static const _kIncome = 'auto_track_income';
  static const _kNotify = 'auto_track_notify';
  static const _kDisabled = 'auto_track_disabled_sources';

  /// Set once the local store was ever created (so hooks don't open it needlessly).
  static const _kUsed = 'auto_track_used';

  static AutoCaptureStore? _store;
  static AutoDedupEngine? _engine;
  static final _sink = _AppSink();
  static StreamSubscription<void>? _eventsSub;
  static Future<void>? _draining;
  static bool _drainAgain = false;

  /// True while auto-capture itself deletes an entry (a reversed payment), so the
  /// SyncService delete hook does not re-enter the dedup lock.
  static bool _removingOwnEntry = false;

  /// Emits whenever entries were added or the Review list changed (for UI refresh).
  static final _changes = StreamController<void>.broadcast();
  static Stream<void> get changes => _changes.stream;

  static bool get isSupported => AutoCaptureChannel.isSupported;

  /// Ids of the entries that carry the "Auto" tag: added by Espere, not checked yet.
  static final ValueNotifier<Set<int>> tagged = ValueNotifier(const {});

  /// The tags first (the lists listen to them), then everyone who shows the entries.
  static Future<void> _changed() async {
    await entries();
    _changes.add(null);
  }

  @visibleForTesting
  static void debugUse(AutoCaptureStore? store) {
    _store = store;
    _engine = store == null ? null : AutoDedupEngine(store, _sink);
    _available = store == null ? null : true;
    tagged.value = const {};
  }

  static bool? _available;

  /// Android build that includes the notification listener. Website (sideloaded) APKs do not,
  /// because Play Protect blocks installing them otherwise; the feature is hidden there.
  static Future<bool> isAvailable() async {
    if (_available != null) return _available!; // also set by debugUse, off Android
    if (!isSupported) return false;
    return _available ??= await AutoCaptureChannel.isAvailable();
  }

  // ─── Setup ────────────────────────────────────────────────────────────────

  /// Called once at app start. Wires the delete / id-change hooks and, if the feature is
  /// on, starts listening and drains anything queued while the app was closed.
  static Future<void> init() async {
    if (!await isAvailable()) return;
    SyncService.onTransactionDeleted = onTransactionDeleted;
    SyncService.onTransactionIdChanged = onTransactionIdChanged;
    // Always bring the native listener in line with the saved state (self-healing).
    if (await _savedEnabled()) {
      await _start();
    } else {
      await _pushConfig(enabled: false);
    }
    await entries();
  }

  /// A payment came while the app was closed: Android started a small, invisible part of
  /// Espere (see AutoCaptureBackground.kt) that adds it on the phone and stops again. Sending
  /// it to the account waits until the app is open.
  static Future<void> runInBackground() async {
    if (!await isAvailable()) return;
    SyncService.paused = true;
    await drain();
    await WidgetService.refresh();
  }

  /// The saved on/off state, read fresh from disk.
  ///
  /// Other parts of the app call `prefs.reload()` often; a reload racing with a write can
  /// briefly hand back the old in-memory value, so never trust a value read right after
  /// writing it. (That race once left the native listener switched off while the app
  /// showed "On".)
  static Future<bool> _savedEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    return prefs.getBool(_kEnabled) ?? false;
  }

  /// App came back to the foreground (e.g. from the Notification-access screen).
  static Future<void> onResume() async {
    if (!await isAvailable()) return;
    await refreshPermissionState();
    // Self-heal: re-send the saved state to the native listener on every resume.
    final enabled = await _savedEnabled();
    await _pushConfig(enabled: enabled);
    if (enabled) {
      _eventsSub ??= AutoCaptureChannel.newEvents.listen((_) => drain().then((_) => addPlaces()));
    }
    await drain();
    unawaited(addPlaces());
  }

  static Future<AutoDedupEngine> _getEngine() async {
    if (_engine != null) return _engine!;
    _store ??= await AutoCaptureStore.open();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kUsed, true);
    return _engine = AutoDedupEngine(_store!, _sink);
  }

  static Future<void> _start() async {
    await _pushConfig(enabled: true);
    _eventsSub ??= AutoCaptureChannel.newEvents.listen((_) => drain().then((_) => addPlaces()));
    final engine = await _getEngine();
    final recovered = await engine.recover();
    if (recovered > 0) _afterInsert();
    await drain();
    unawaited(addPlaces());
  }

  /// Sends the on/off state and disabled sources to the native listener. Callers pass the
  /// values they just decided on instead of re-reading them (see [_savedEnabled]).
  static Future<void> _pushConfig({required bool enabled, Set<String>? disabledSources}) async {
    final disabled = disabledSources ??
        ((await SharedPreferences.getInstance()).getStringList(_kDisabled) ?? const <String>[])
            .toSet();
    await AutoCaptureChannel.setConfig(enabled: enabled, disabledGroups: disabled.toList());
  }

  // ─── Settings ─────────────────────────────────────────────────────────────

  static Future<AutoTrackSettings> settings() async {
    final prefs = await SharedPreferences.getInstance();
    return AutoTrackSettings(
      enabled: prefs.getBool(_kEnabled) ?? false,
      consent: prefs.getBool(_kConsent) ?? false,
      permissionGranted: await AutoCaptureChannel.isPermissionGranted(),
      includeIncome: prefs.getBool(_kIncome) ?? false,
      notifyOnAdd: prefs.getBool(_kNotify) ?? true,
      disabledSources: (prefs.getStringList(_kDisabled) ?? const []).toSet(),
    );
  }

  /// The user tapped "Allow" in the Prominent Disclosure: remember the consent and open
  /// the system Notification-access screen. The feature turns on when the user returns
  /// with access granted (see [refreshPermissionState]).
  static Future<void> acceptDisclosure() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kConsent, true);
    if (await AutoCaptureChannel.isPermissionGranted()) {
      await refreshPermissionState();
    } else {
      await AutoCaptureChannel.openPermissionSettings();
    }
  }

  /// Enables the feature once consent + permission are both present; pauses native
  /// capture if the permission was revoked.
  static Future<void> refreshPermissionState() async {
    final prefs = await SharedPreferences.getInstance();
    final consent = prefs.getBool(_kConsent) ?? false;
    final enabled = prefs.getBool(_kEnabled) ?? false;
    final granted = await AutoCaptureChannel.isPermissionGranted();
    if (consent && granted && !enabled) {
      await prefs.setBool(_kEnabled, true);
      await _start();
      _changes.add(null);
    }
  }

  static Future<void> setIncludeIncome(bool value) async {
    (await SharedPreferences.getInstance()).setBool(_kIncome, value);
    _changes.add(null);
  }

  static Future<void> setNotifyOnAdd(bool value) async {
    (await SharedPreferences.getInstance()).setBool(_kNotify, value);
  }

  static Future<void> setSourceEnabled(String group, bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    final set = (prefs.getStringList(_kDisabled) ?? const <String>[]).toSet();
    enabled ? set.remove(group) : set.add(group);
    await prefs.setStringList(_kDisabled, set.toList());
    await _pushConfig(enabled: await _savedEnabled(), disabledSources: set);
    _changes.add(null);
  }

  /// "Turn off & delete local data": stops capture and wipes the native queue, all
  /// fingerprints, the Review list and the per-payee category memory. Transactions that
  /// were already added stay in the account.
  static Future<void> turnOffAndDeleteLocalData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kEnabled, false);
    await prefs.setBool(_kConsent, false);
    await AutoCaptureChannel.setConfig(enabled: false, disabledGroups: const []);
    await AutoCaptureChannel.clearAll();
    await _eventsSub?.cancel();
    _eventsSub = null;
    final store = await _storeIfUsed();
    await store?.clearAll();
    await _changed();
  }

  static Future<AutoCaptureStore?> _storeIfUsed() async {
    if (_store != null) return _store;
    final prefs = await SharedPreferences.getInstance();
    if (!(prefs.getBool(_kUsed) ?? false)) return null;
    return _store = await AutoCaptureStore.open();
  }

  // ─── Draining the native queue ────────────────────────────────────────────

  /// Processes every pending event. Re-entrant calls are coalesced into one more pass.
  static Future<void> drain() {
    if (_draining != null) {
      _drainAgain = true;
      return _draining!;
    }
    final run = _drainLoop().whenComplete(() => _draining = null);
    _draining = run;
    return run;
  }

  static Future<void> _drainLoop() async {
    do {
      _drainAgain = false;
      await _drainOnce();
    } while (_drainAgain);
  }

  static Future<void> _drainOnce() async {
    if (!await _savedEnabled()) return;
    final s = await settings();

    final events = await AutoCaptureChannel.getPendingEvents();
    if (events.isEmpty) return;

    final engine = await _getEngine();
    final acked = <String>[];
    var added = false;
    var reviewChanged = false;

    for (final ev in events) {
      final id = (ev['id'] ?? '').toString();
      try {
        final raw = RawNotification.fromMap(ev);
        final textHash = AutoDedupEngine.textHashOf(raw.title, raw.text, raw.bigText);
        final r = NotificationParser.parse(raw);
        // Refunds always get a look: they may cancel an auto expense even when only
        // expenses are tracked.
        final wanted = r != null &&
            !s.disabledSources.contains(raw.group) &&
            (r.type == 'expense' || s.includeIncome || r.isReversal);
        if (wanted) {
          final categoryId = await _resolveCategory(r);
          _sink.notifyOnInsert = s.notifyOnAdd;
          final outcome = await engine.process(r,
              notificationKey: raw.key,
              textHash: textHash,
              categoryId: categoryId,
              allowIncome: s.includeIncome);
          _sink.notifyOnInsert = false;
          if (outcome == AutoOutcome.added ||
              outcome == AutoOutcome.promoted ||
              outcome == AutoOutcome.reversed) {
            added = true;
          }
          if (outcome == AutoOutcome.review ||
              outcome == AutoOutcome.promoted ||
              outcome == AutoOutcome.reversed) {
            reviewChanged = true;
          }
        }
        acked.add(id); // processed (or deliberately ignored): drop the raw event now
      } catch (e) {
        // Keep the event for the next pass. Never log notification content.
        _sink.notifyOnInsert = false;
        debugPrint('[AutoExpense] event failed: ${e.runtimeType}');
      }
    }

    await AutoCaptureChannel.ackEvents(acked);
    if (added) _afterInsert();
    if (added || reviewChanged) await _changed();
    if (added) unawaited(addPlaces());
  }

  static void _afterInsert() {
    WidgetService.refresh();
    if (ConnectivityService.isOnline) SyncService.syncAll();
  }

  // ─── Places ───────────────────────────────────────────────────────────────

  /// How far back a payment still gets a place by itself when Espere opens (the owner's choice:
  /// whenever it opens, not only right after paying).
  static const placeWindow = Duration(hours: 24);

  /// After this long the phone may be somewhere else: the receipt then says the place is where
  /// Espere was opened ([placeIsLate]).
  static const sureWindow = Duration(minutes: 10);
  static const _kPlaced = 'cache_auto_placed';
  static const _kLate = 'cache_auto_place_late';
  static bool _placing = false;
  static bool _placeAgain = false;
  static Timer? _placeRetry;

  /// No place found (indoors, GPS just started): asked again this often while Espere is open.
  @visibleForTesting
  static Duration placeRetryAfter = const Duration(seconds: 20);
  static const _placeTries = 4;

  /// Whether [t] can still get a place by itself: an automatic expense within [placeWindow] that
  /// never had one (taken off by hand counts as had).
  static Future<bool> wantsPlace(TransactionModel t) async {
    if (!t.isExpense || t.hasPlace) return false;
    final age = DateTime.now().difference(t.date);
    if (age > placeWindow || age < const Duration(minutes: -1)) return false;
    final store = await _storeIfUsed();
    if (store == null) return false;
    // The entry may be getting its server id right now: the list, the store and [t] change one
    // after the other, so ids are compared by what they are now.
    int now(int id) => SyncService.transactionIdRemap[id] ?? id;
    if (!(await store.entries()).any((e) => now(e.txnId) == now(t.id))) return false;
    return !(await _keys(_kPlaced)).contains(_placeKey(t));
  }

  /// The payment itself, not its id (that changes when it reaches the server).
  static String _placeKey(TransactionModel t) => '${t.date.millisecondsSinceEpoch}';

  /// Read fresh from disk (see [_savedEnabled]), one change at a time.
  static Future<List<String>> _keys(String list) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    return prefs.getStringList(list) ?? const [];
  }

  static Future<void> _changeKeys(String list, List<String> Function(List<String> now) change) =>
      CacheService.locked(() async {
        final next = change(await _keys(list));
        await (await SharedPreferences.getInstance()).setStringList(list, next);
      });

  static List<String> _with(List<String> keys, TransactionModel t) =>
      [_placeKey(t), ...keys.where((k) => k != _placeKey(t)).take(99)];

  /// The place of [t] is settled (saved, or taken off by hand): never look for it again.
  /// [byHand]: the person saw it, so it is theirs now.
  static Future<void> placeSettled(TransactionModel t, {bool byHand = false}) async {
    await _changeKeys(_kPlaced, (k) => _with(k, t));
    if (byHand) await _changeKeys(_kLate, (k) => k.where((x) => x != _placeKey(t)).toList());
  }

  /// Payments (by [TransactionModel.date]) whose place was read long after paying: it is where
  /// Espere was opened, perhaps not where the money was spent.
  static Future<Set<int>> latePlaces() async =>
      {for (final k in await _keys(_kLate)) int.tryParse(k) ?? 0};

  /// "Save where I spend" for automatic entries. First the places saved with "Save place" on the
  /// notification go on their entries; then, for payments that have none, the place is read once.
  /// Only with the app on screen, never in the background.
  static Future<void> addPlaces({int attempt = 1}) async {
    if (SyncService.paused) return;
    if (_placing) {
      _placeAgain = true; // a payment that came while GPS is looking gets its turn after it
      return;
    }
    _placing = true;
    _placeRetry?.cancel();
    var found = true;
    try {
      do {
        _placeAgain = false;
        await _takeSavedPlaces();
        found = await _readPlaces();
      } while (_placeAgain);
    } catch (e) {
      debugPrint('[AutoExpense] place failed: ${e.runtimeType}');
    } finally {
      _placing = false;
    }
    if (!found && attempt < _placeTries) {
      _placeRetry = Timer(placeRetryAfter, () => addPlaces(attempt: attempt + 1));
    }
  }

  static Future<void> _takeSavedPlaces() async {
    var any = false;
    for (final p in await AutoCaptureChannel.getSavedPlaces()) {
      final id = await currentId(p.entryId);
      final t = await TransactionStore.find(id);
      if (t != null && t.isExpense && !t.hasPlace) {
        final name = await Places.nameOf(p.latitude, p.longitude); // empty offline: named later
        if (await TransactionStore.addPlace(id, PlaceFix(p.latitude, p.longitude, name))) {
          await placeSettled(t);
          any = true;
        }
      }
      await AutoCaptureChannel.removeSavedPlace(p.entryId);
    }
    if (any) await _changed();
  }

  /// False when a payment waits for a place and none was found.
  static Future<bool> _readPlaces() async {
    // Null only while the app is starting.
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null && state != AppLifecycleState.resumed) return true;
    final recent = await _wantPlaces();
    if (recent.isEmpty || !await Places.canLocate()) return true;
    final fix = await Places.here();
    if (fix == null) return false;
    var any = false;
    // Asked again: it may have been edited, deleted or settled while GPS was looking.
    for (final t in await _wantPlaces()) {
      if (!recent.any((r) => _placeKey(r) == _placeKey(t))) continue;
      if (await TransactionStore.addPlace(t.id, fix)) {
        await placeSettled(t);
        if (DateTime.now().difference(t.date) > sureWindow) {
          await _changeKeys(_kLate, (k) => _with(k, t));
        }
        any = true;
      }
    }
    if (any) await _changed();
    return true;
  }

  static Future<List<TransactionModel>> _wantPlaces() async {
    final all = await entries();
    return [
      for (final e in [...all.toCheck, ...all.checked])
        if (await wantsPlace(e.txn)) e.txn,
    ];
  }

  // ─── Categories ───────────────────────────────────────────────────────────

  static Future<List<Map<String, dynamic>>> _categories() async {
    final cached = await CacheService.getCachedCategories();
    return List<Map<String, dynamic>>.from(cached?['categories'] ?? const []);
  }

  static Future<int?> _resolveCategory(ParseResult r) async {
    final store = await _storeIfUsed();
    final remembered = r.payee == null ? null : await store?.categoryForPayee(r.payee!);
    return AutoCategoryRules.pick(
      payee: r.payee,
      type: r.type,
      categories: await _categories(),
      rememberedId: remembered,
    );
  }

  /// Category for a payment the user is adding from a shared / scanned receipt: their past
  /// choice for this payee, else payee keywords, else "Other".
  static Future<int?> suggestCategory({required String? payee, required String type}) async {
    final store = await _storeIfUsed();
    final remembered = payee == null ? null : await store?.categoryForPayee(payee);
    return AutoCategoryRules.pick(
      payee: payee,
      type: type,
      categories: await _categories(),
      rememberedId: remembered,
    );
  }

  /// The user edited an entry: if it was auto-tracked, remember its category for the payee.
  static Future<void> learnFromEdit({required int? txnId, required int? categoryId}) async {
    if (txnId == null) return;
    final store = await _storeIfUsed();
    if (store == null) return;
    // Changing an entry is looking at it.
    if (tagged.value.contains(txnId)) await markChecked([txnId]);
    if (categoryId == null) return;
    final payee = await store.payeeForTxn(txnId);
    if (payee == null || payee.isEmpty) return;
    await store.rememberCategory(payee, categoryId);
  }

  // ─── Entries to check ─────────────────────────────────────────────────────

  /// Everything Espere added in the last 60 days, and what it was not sure about. Also
  /// brings the "Auto" tags up to date.
  static Future<AutoEntries> entries() async {
    final store = await _storeIfUsed();
    if (store == null) {
      if (tagged.value.isNotEmpty) tagged.value = const {};
      return const AutoEntries();
    }
    final rows = await store.entries();
    final txns = <int, TransactionModel>{};
    for (final t in await _sink.cachedTransactions()) {
      final m = TransactionModel.fromJson(t);
      txns[m.id] = m;
    }
    // An entry getting its server id right now can have either id in the list and in the store.
    final autoIds = {for (final r in rows) ...[r.txnId, SyncService.transactionIdRemap[r.txnId] ?? r.txnId]};
    final free = <TransactionModel>[];
    if (rows.any((r) => !r.checked && !r.twinOk) || (await store.reviews()).isNotEmpty) {
      final linked = await store.linkedManualIds();
      free.addAll(txns.values.where((t) => !autoIds.contains(t.id) && !linked.contains(t.id)));
    }
    // A hand-added entry can be the double of one payment only.
    TransactionModel? twinOf(double amount, String type, DateTime time) {
      final t = _nearest(free, amount, type, time);
      if (t != null) free.remove(t);
      return t;
    }

    final toCheck = <AutoEntry>[], checked = <AutoEntry>[];
    for (final r in rows) {
      final t = txns[SyncService.transactionIdRemap[r.txnId] ?? r.txnId] ?? txns[r.txnId];
      if (t == null) continue;
      if (r.checked) {
        checked.add(AutoEntry(t, source: r.source, checked: true));
      } else {
        toCheck.add(AutoEntry(t,
            source: r.source,
            twin: r.twinOk ? null : twinOf(double.tryParse(t.amount) ?? 0, t.type, t.date)));
      }
    }
    int byDate(AutoEntry a, AutoEntry b) => b.txn.date.compareTo(a.txn.date);
    toCheck.sort(byDate);
    checked.sort(byDate);
    final unsure = [
      for (final m in await store.reviews())
        () {
          final txn = AutoTxn.fromJson(m);
          return ReviewItem(m['review_id'] as String, txn,
              twin: twinOf(txn.amount, txn.type, txn.time) ??
                  _nearest(txns.values.where((t) => autoIds.contains(t.id)), txn.amount, txn.type, txn.time,
                      within: AutoDedupEngine.manualWindow));
        }(),
    ];
    final ids = {for (final e in toCheck) e.txn.id};
    // A screen can still hold an entry's temporary id for a moment after it synced.
    SyncService.transactionIdRemap.forEach((from, to) {
      if (ids.contains(to)) ids.add(from);
    });
    if (!setEquals(ids, tagged.value)) tagged.value = ids;
    return AutoEntries(toCheck: toCheck, unsure: unsure, checked: checked);
  }

  static TransactionModel? _nearest(
      Iterable<TransactionModel> txns, double amount, String type, DateTime time,
      {Duration within = AutoDedupEngine.doubleWindow}) {
    TransactionModel? best;
    Duration? gap;
    for (final t in txns) {
      if (t.type != type || ((double.tryParse(t.amount) ?? -1) - amount).abs() > 0.005) continue;
      final d = t.date.difference(time).abs();
      if (d > within || (gap != null && d >= gap)) continue;
      best = t;
      gap = d;
    }
    return best;
  }

  /// The person is about to add [amount] by hand: the payment Espere already added that
  /// looks the same (same amount and kind, within two hours), if any.
  static Future<AutoEntry?> findDouble({required double amount, required String type, DateTime? when}) async {
    final all = await entries();
    final list = [...all.toCheck, ...all.checked];
    final t = _nearest(list.map((e) => e.txn), amount, type, when ?? DateTime.now());
    return t == null ? null : list.firstWhere((e) => identical(e.txn, t));
  }

  /// Looked at: the "Auto" tag goes away.
  static Future<void> markChecked(Iterable<int> txnIds) async {
    final store = await _storeIfUsed();
    if (store == null) return;
    await store.lock.run(() => store.markChecked({
          for (final id in txnIds) ...[id, SyncService.transactionIdRemap[id] ?? id],
        }));
    await _changed();
  }

  /// The id an entry has now, from the temporary one it was added with (the notification only
  /// knows that one, and the app may have been closed since it synced).
  static Future<int> currentId(int localId) async =>
      SyncService.transactionIdRemap[localId] ??
      (await (await _storeIfUsed())?.txnIdOf(localId)) ??
      localId;

  /// "Different payment": don't ask about this one again.
  static Future<void> notADouble(int txnId) async {
    final store = await _storeIfUsed();
    await store?.setTwinOk(SyncService.transactionIdRemap[txnId] ?? txnId);
    await _changed();
  }

  // ─── Review list ──────────────────────────────────────────────────────────

  static Future<List<ReviewItem>> reviewItems() async {
    final store = await _storeIfUsed();
    if (store == null) return const [];
    return (await store.reviews())
        .map((m) => ReviewItem(m['review_id'] as String, AutoTxn.fromJson(m)))
        .toList();
  }

  static Future<int> reviewCount() async => (await reviewItems()).length;

  static Future<void> confirmReview(ReviewItem item, {int? categoryId}) async {
    final engine = await _getEngine();
    final txn = await engine.confirmReview(item.id, categoryId: categoryId);
    if (txn != null && categoryId != null && txn.payee != null) {
      await _store?.rememberCategory(txn.payee!, categoryId);
    }
    _afterInsert();
    await _changed();
    unawaited(addPlaces());
  }

  static Future<void> discardReview(ReviewItem item) async {
    final engine = await _getEngine();
    await engine.discardReview(item.id);
    await _changed();
  }

  static Future<List<Map<String, dynamic>>> categoriesFor(String type) async =>
      (await _categories()).where((c) => (c['type'] ?? 'expense') == type).toList();

  // ─── Hooks from SyncService ───────────────────────────────────────────────

  static Future<void> onTransactionDeleted(int id) async {
    if (_removingOwnEntry) return; // the engine already marked it
    if (await _storeIfUsed() == null) return;
    await (await _getEngine()).markDeleted(id);
    if (tagged.value.contains(id)) tagged.value = {...tagged.value}..remove(id);
  }

  static Future<void> onTransactionIdChanged(int oldId, int newId) async {
    if (await _storeIfUsed() == null) return;
    await (await _getEngine()).remap(oldId, newId);
    if (tagged.value.contains(oldId)) tagged.value = {...tagged.value, newId};
  }
}

/// Writes auto entries exactly like transaction_form_screen.dart does for a new entry.
class _AppSink implements AutoTxnSink {
  bool notifyOnInsert = false;

  static const _methodDisplay = {
    'upi': 'UPI / Mobile Payment',
    'card': 'Credit/Debit Card',
    'bank': 'Bank Transfer',
  };

  @override
  Future<List<Map<String, dynamic>>> cachedTransactions() async {
    final cached = await CacheService.getCachedTransactions();
    return List<Map<String, dynamic>>.from(cached?['transactions'] ?? const []);
  }

  bool _isSame(Map<String, dynamic> t, AutoTxn txn) =>
      t['id'] == txn.localId ||
      ((t['notes'] ?? '').toString() == txn.notes &&
          t['type'] == txn.type &&
          DateTime.tryParse(t['date']?.toString() ?? '')?.millisecondsSinceEpoch ==
              txn.time.millisecondsSinceEpoch);

  @override
  Future<bool> exists(AutoTxn txn) async {
    if ((await cachedTransactions()).any((t) => _isSame(t, txn))) return true;
    final queue = await CacheService.getSyncQueue();
    return queue.any((op) => op['entity'] == 'transaction' && op['entityId'] == txn.localId);
  }

  Future<Map<String, dynamic>> _categoryJson(int? id) async {
    final cached = await CacheService.getCachedCategories();
    final cats = List<Map<String, dynamic>>.from(cached?['categories'] ?? const []);
    return cats.firstWhere((c) => c['id'] == id,
        orElse: () => {'id': id, 'name': 'Other', 'icon': 'category', 'color': '#C8E64A'});
  }

  Map<String, dynamic> _apiData(AutoTxn txn) => {
        'amount': txn.amount.toStringAsFixed(2),
        'type': txn.type,
        'category_id': txn.categoryId,
        'date': txn.time.toUtc().toIso8601String(),
        'payment_method': txn.paymentMethod,
        'notes': txn.notes,
        // The same for this payment wherever it is read (two copies of Espere on one phone, a
        // repeat after a lost answer), so the server saves it once.
        'local_id': 'auto-${sha256Hex('${txn.type}|${(txn.amount * 100).round()}|${txn.time.millisecondsSinceEpoch}').substring(0, 40)}',
      };

  @override
  Future<void> insert(AutoTxn txn) async {
    final category = await _categoryJson(txn.categoryId);
    final fullTxnJson = {
      'id': txn.localId,
      'amount': txn.amount.toStringAsFixed(2),
      'type': txn.type,
      'category': category,
      'date': txn.time.toUtc().toIso8601String(),
      'payment_method': txn.paymentMethod,
      'payment_method_display': _methodDisplay[txn.paymentMethod] ?? 'Other',
      'notes': txn.notes,
    };

    // Each step checks first, so a retry after a crash never writes twice.
    await CacheService.locked(() async {
      if (!(await cachedTransactions()).any((t) => t['id'] == txn.localId)) {
        await CacheService.addTransactionToCache(fullTxnJson);
        await CacheService.updateDashboardOptimistically(txn.type, txn.amount, fullTxnJson);
        if (txn.type == 'expense' && txn.categoryId != null) {
          await CacheService.updateBudgetOptimistically(txn.categoryId!, txn.amount);
        }
      }
      final queue = await CacheService.getSyncQueue();
      final queued = queue.any((op) =>
          op['entity'] == 'transaction' && op['action'] == 'create' && op['entityId'] == txn.localId);
      if (!queued) {
        await SyncService.queueOperation(
          action: 'create',
          entity: 'transaction',
          data: _apiData(txn),
          entityId: txn.localId,
        );
      }
    });

    if (notifyOnInsert) {
      final symbol = (await CacheService.getCachedCategories())?['currency_symbol'] ?? '₹';
      final amount = txn.amount == txn.amount.roundToDouble()
          ? txn.amount.toStringAsFixed(0)
          : txn.amount.toStringAsFixed(2);
      final verb = txn.type == 'income' ? 'received' : 'added to ${category['name']}';
      await AutoCaptureChannel.showAddedNotification(
        title: '$symbol$amount $verb',
        body: '${txn.payee ?? txn.sourceApp} · Tap to edit',
        entryId: txn.localId,
        askPlace: txn.type == 'expense',
      );
    }
  }

  @override
  Future<void> fillMissing(int localId, AutoTxn from) async {
    if (from.payee == null) return;
    await CacheService.locked(() async {
      final id = SyncService.transactionIdRemap[localId] ?? localId;
      final now = (await cachedTransactions()).where((t) => t['id'] == id).firstOrNull;
      // Gone, or it has a note already (perhaps the person's own): nothing to fill in.
      if (now == null || (now['notes'] ?? '').toString().trim().isNotEmpty) return;
      final t = {...now, 'notes': from.payee};
      await CacheService.updateTransactionInCache(id, t);
      await CacheService.updateTransactionInDashboardCache(id, t);
      // Only the note: anything else may have been changed by hand.
      await SyncService.queueOperation(
          action: 'update', entity: 'transaction', entityId: id, data: {'notes': from.payee});
    });
  }

  @override
  Future<void> remove(int localId) async {
    AutoExpenseService._removingOwnEntry = true;
    try {
      await TransactionStore.remove(localId);
    } finally {
      AutoExpenseService._removingOwnEntry = false;
    }
  }
}
