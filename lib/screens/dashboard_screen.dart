/// Home, measured against the month's income everywhere: greeting + bell → the lens card
/// (Month / Week / Today) → Add expense / Scan → Worth knowing (a few cards that say what
/// matters, each with one action) → Where it's going (categories with their budgets) →
/// Split (what comes back, what you owe) → Recent, by day.
library;

import '../widgets/morph_text.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show CustomSemanticsAction;
import 'package:intl/intl.dart';
import 'dart:math' as math;
import '../theme/app_theme.dart';
import '../widgets/nav_space.dart';
import '../theme/motion.dart';
import '../models/dashboard.dart';
import '../services/cache_service.dart';
import '../widgets/transaction_tile.dart';
import '../widgets/thanos_snap_widget.dart';
import '../utils/icon_mapper.dart';
import '../utils/app_toast.dart';
import '../services/sync_service.dart';
import '../services/widget_service.dart';
import 'transaction_form_screen.dart';
import 'quick_add_screen.dart';
import 'notifications_screen.dart';
import '../widgets/profile_avatar.dart';
import '../services/notification_inbox.dart';
import '../services/api_service.dart';
import '../models/transaction.dart';
import '../models/category.dart';
import '../services/auto_expense_service.dart';
import '../services/receipt_service.dart';
import '../services/transaction_store.dart';
import '../services/budget_service.dart';
import '../widgets/home_lens.dart';
import '../widgets/keep_more_cards.dart';
import '../services/keep_more.dart';
import '../widgets/progress_bar.dart';
import '../widgets/swipe_deck.dart';
import '../widgets/ui_kit.dart';
import '../widgets/home_cards.dart';
import '../widgets/home_customise.dart';
import '../services/home_layout.dart';
import '../services/home_stats.dart';
import '../widgets/home_tiles.dart';
import '../widgets/spend_map.dart';
import '../services/places.dart';
import '../services/home_layout_sync.dart';
import 'package:image_picker/image_picker.dart';
import '../widgets/added_flight.dart';

class DashboardScreen extends StatefulWidget {
  final Function(int)? onTabChange;

  const DashboardScreen({super.key, this.onTabChange});

  @override
  State<DashboardScreen> createState() => DashboardScreenState();
}

class DashboardScreenState extends State<DashboardScreen> with WidgetsBindingObserver, TickerProviderStateMixin {
  DashboardData? _data;

  /// A new entry arriving from Quick Add: its row opens up in Recent (the rows below slide
  /// down) while the slip flies into it ([AddedFlight]); then a light passes over it once.
  int? _enteringId;
  int? _landedId;
  late final AnimationController _enterC =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 640));
  final Map<int, GlobalKey> _rowKeys = {};
  final Map<int, Widget Function()> _rowLooks = {};
  bool _isLoading = true;
  StreamSubscription<void>? _syncSub;
  final Map<int, GlobalKey<ThanosSnapWidgetState>> _snapKeys = {};

  /// Expenses by date (day only), for the Week view.
  Map<DateTime, double> _byDate = const {};

  /// This month's budgets by category id.
  Map<int, BudgetInfo> _budgets = const {};

  /// Split: what comes back to you and what you owe, across groups, and who.
  double _getBack = 0, _owe = 0;
  List<String> _getBackFrom = const [], _oweTo = const [];

  /// Everything saved on the phone (for the category and month charts).
  List<TransactionModel> _txns = const [];

  /// "Save where I spend" is on (the Where you spent card and the place tiles).
  bool _placesOn = false;

  /// Frequent expenses offered as one-tap repeats.
  List<_Again> _again = const [];

  int _reviewCount = 0;

  /// Keep more: done for today, buys skipped this month, small buys to halve.
  bool _doneToday = false;
  List<(int, String, double)> _skips = const [];
  Set<String> _halved = const {};
  StreamSubscription<void>? _autoSub;

  /// Unread notifications (daily reminders, split updates).
  int _unread = 0;

  /// The cards on Home, their order, styles and data (Customise Home), and whether
  /// Home is being edited.
  HomeLayout _layout = HomeLayout.standard;
  bool _editing = false;
  StreamSubscription<void>? _inboxSub;

  /// Month shown in the hero card; [_past] holds its numbers when it is not this month.
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  _MonthView? _past;

  bool get _isThisMonth {
    final now = DateTime.now();
    return _month.year == now.year && _month.month == now.month;
  }

  @override
  void initState() {
    super.initState();
    _loadDashboard();
    _loadUnread();
    KeepMore.forgetGoal();
    _reloadLayout();
    _loadPlacesOn();
    HomeLayoutSync.changed.addListener(_reloadLayout);
    NotificationInbox.refresh();
    _inboxSub = NotificationInbox.changes.listen((_) => _loadUnread());
    WidgetsBinding.instance.addObserver(this);

    // Listen for background sync completions to refresh UI immediately
    _syncSub = SyncService.onSyncComplete.listen((_) {
      debugPrint('[Dashboard] Background sync detected — refreshing data...');
      _loadDashboard();
    });
    _autoSub = AutoExpenseService.changes.listen((_) => _loadExtras());
  }

  @override
  void dispose() {
    _enterC.dispose();
    HomeLayoutSync.changed.removeListener(_reloadLayout);
    _undoTimer?.cancel();
    _syncSub?.cancel();
    _autoSub?.cancel();
    _inboxSub?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Public method for parent to trigger a data reload.
  /// After Quick Add saved something: reload, then fly its slip into the new row.
  Future<void> landNew() async {
    final f = AddedFlight.take();
    await _loadDashboard();
    if (f == null) return;
    if (!mounted) {
      f.away();
      return;
    }
    TransactionModel? txn;
    final d = _data;
    if (d != null && _isThisMonth) {
      for (final t in d.recentTransactions) {
        final amount = double.tryParse(t.amount) ?? -1;
        if ((amount - f.amount).abs() < 0.005 &&
            t.notes.trim() == f.notes &&
            t.date.toLocal().difference(f.when).inMinutes.abs() <= 2) {
          txn = t;
          break;
        }
      }
    }
    if (txn == null) {
      f.away();
      return;
    }
    final id = txn.id;
    _enterC.value = 0;
    setState(() {
      _enteringId = id;
      _landedId = null;
    });
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return f.away();
    // Recent is often further down Home: bring the new row into view first, while the slip
    // waits where it was.
    final rowContext = _rowKeys[id]?.currentContext;
    if (rowContext != null && rowContext.mounted) {
      final box = rowContext.findRenderObject() as RenderBox?;
      final screen = MediaQuery.sizeOf(context);
      final top = box != null && box.attached ? box.localToGlobal(Offset.zero).dy : 0.0;
      if (top < 80 || top > screen.height * 0.62) {
        await Scrollable.ensureVisible(
          rowContext,
          alignment: 0.42,
          duration: const Duration(milliseconds: 420),
          curve: AppMotion.easeInOut,
        );
        if (!mounted) return f.away();
      }
    }
    final box = _rowKeys[id]?.currentContext?.findRenderObject() as RenderBox?;
    final look = _rowLooks[id];
    final screen = MediaQuery.sizeOf(context);
    Rect? rect;
    if (box != null && box.attached && box.hasSize) rect = box.localToGlobal(Offset.zero) & box.size;
    if (rect == null || look == null || rect.top > screen.height - 60 || rect.bottom < 0) {
      f.away();
      setState(() => _enteringId = null);
      return;
    }
    _enterC.forward(from: 0);
    f.flyTo(rect, row: look(), onLanded: () {
      if (mounted) {
        setState(() {
          _enteringId = null;
          _landedId = id;
        });
      }
    });
  }

  void reload() {
    _loadDashboard();
    _loadPlacesOn();
    if (!_isThisMonth) _loadMonth(_month);
  }

  /// A reminder may have arrived while the app was in the background.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadUnread();
      _loadPlacesOn();
    }
  }

  Future<void> _loadPlacesOn() async {
    final on = await Places.isOn();
    if (mounted && on != _placesOn) setState(() => _placesOn = on);
  }

  Future<void> _turnOnPlaces() async {
    if (await turnOnPlaces(context) && mounted) setState(() => _placesOn = true);
  }

  Future<void> _loadUnread() async {
    final n = await NotificationInbox.unreadCount();
    if (mounted && n != _unread) setState(() => _unread = n);
  }

  Future<void> _openNotifications() async {
    AppHaptics.tap();
    await NotificationsScreen.open(context);
    _loadUnread();
    _loadExtras();
  }

  /// Month picker: this month and the 11 before it.
  Future<void> _pickMonth() async {
    AppHaptics.tap();
    final now = DateTime.now();
    final months = List.generate(12, (i) => DateTime(now.year, now.month - i));
    final picked = await showModalBottomSheet<DateTime>(
      context: context,
      backgroundColor: AppColors.card,
      builder:
          (ctx) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Show month', style: AppText.section),
                  const SizedBox(height: 14),
                  GridView.count(
                    crossAxisCount: 3,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 2.4,
                    children: [
                      for (final m in months)
                        Builder(
                          builder: (_) {
                            final on = m.year == _month.year && m.month == _month.month;
                            return Material(
                              color: on ? AppColors.dark : AppColors.surface,
                              borderRadius: BorderRadius.circular(16),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(16),
                                onTap: () => Navigator.pop(ctx, m),
                                child: Center(
                                  child: Text(
                                    m.year == now.year
                                        ? DateFormat('MMMM').format(m)
                                        : DateFormat('MMM yyyy').format(m),
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: on ? Colors.white : AppColors.text,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
    );
    if (picked == null || !mounted) return;
    _selectMonth(picked);
  }

  void _selectMonth(DateTime m) {
    setState(() {
      _month = DateTime(m.year, m.month);
      _past = null;
    });
    if (!_isThisMonth) _loadMonth(_month);
  }

  /// Numbers for an earlier month: from the transactions on this phone first, then from
  /// the server (which also knows the budget and older entries).
  Future<void> _loadMonth(DateTime month) async {
    final key = DateFormat('yyyy-MM').format(month);
    final cached = await CacheService.getCachedTransactions();
    final txns =
        ((cached?['transactions'] as List?) ?? const [])
            .whereType<Map>()
            .map((t) => TransactionModel.fromJson(Map<String, dynamic>.from(t)))
            .where((t) => DateFormat('yyyy-MM').format(t.date.toLocal()) == key)
            .toList()
          ..sort((a, b) => b.date.compareTo(a.date));
    final local = _MonthView.fromTransactions(month, txns);
    if (!mounted || month != _month) return;
    setState(() => _past = local);

    final r = await ApiService.getDashboard(month: key);
    if (!mounted || month != _month || !r.isSuccess || r.data == null) return;
    final d = r.data!;
    if (d.month != key) return; // older server ignores ?month: keep the phone's numbers
    setState(() => _past = _MonthView.fromServer(month, d, local));
  }

  Future<void> _loadDashboard() async {
    final cached = await CacheService.getCachedDashboard();
    final cachedUser = await CacheService.getCachedUser();

    if (cached != null && mounted) {
      if (cachedUser != null) {
        cached['user'] = cachedUser;
      }
      final d = DashboardData.fromJson(cached);
      setState(() {
        _data = d;
        _isLoading = false;
      });

      _loadExtras();

      // Update home screen widget
      WidgetService.updateDashboard(
        totalBalance: double.tryParse(d.totalBalance.replaceAll(',', '')) ?? 0,
        totalIncome: double.tryParse(d.monthlyIncome.replaceAll(',', '')) ?? 0,
        totalExpense: double.tryParse(d.monthlyExpenses.replaceAll(',', '')) ?? 0,
        currencySymbol: d.currencySymbol,
      );
    } else {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Spending by day, one-tap repeats, budgets, Split totals and the review count, all
  /// from what is saved on the phone.
  Future<void> _loadExtras() async {
    final cached = await CacheService.getCachedTransactions();
    final txns = ((cached?['transactions'] as List?) ?? const []).whereType<Map>().toList();
    final today = DateUtils.dateOnly(DateTime.now());
    final byDate = <DateTime, double>{};
    final counts = <String, _Again>{};
    for (final t in txns) {
      if (t['type'] != 'expense') continue;
      final date = DateTime.tryParse(t['date']?.toString() ?? '')?.toLocal();
      final amount = double.tryParse(t['amount']?.toString() ?? '') ?? 0;
      if (date == null || amount <= 0) continue;
      final day = DateUtils.dateOnly(date);
      byDate[day] = (byDate[day] ?? 0) + amount;
      final age = today.difference(day).inDays;
      if (age < 0 || age > 60) continue;
      final cat = t['category'] is Map ? Map<String, dynamic>.from(t['category'] as Map) : null;
      final note = (t['notes'] ?? '').toString().trim();
      final key = '${note.toLowerCase()}|${cat?['id']}|${amount.toStringAsFixed(2)}';
      final prev = counts[key];
      counts[key] = _Again(
        label: note.isNotEmpty ? note : (cat?['name']?.toString() ?? 'Other'),
        amount: amount,
        note: note,
        category: cat == null ? null : CategoryModel.fromJson(cat),
        count: (prev?.count ?? 0) + 1,
      );
    }
    final again = counts.values.where((a) => a.count >= 2).toList()..sort((a, b) => b.count.compareTo(a.count));
    var review = 0;
    if (await AutoExpenseService.isAvailable()) review = await AutoExpenseService.reviewCount();
    final all =
        txns
            .map((t) {
              try {
                return TransactionModel.fromJson(Map<String, dynamic>.from(t));
              } catch (_) {
                return null;
              }
            })
            .whereType<TransactionModel>()
            .toList();
    final budgets = await BudgetService.byCategory();
    // Split: each group's balance for you (+ comes back, − you owe).
    var getBack = 0.0, owe = 0.0;
    final from = <String>[], to = <String>[];
    for (final g in await CacheService.getCachedSplitGroups() ?? const <Map<String, dynamic>>[]) {
      final b = double.tryParse('${g['net_balance'] ?? 0}') ?? 0;
      final name = (g['name'] ?? '').toString();
      if (b > 0.005) {
        getBack += b;
        from.add(name);
      } else if (b < -0.005) {
        owe += -b;
        to.add(name);
      }
    }
    final done = await KeepMore.isDoneToday();
    final skips = await KeepMore.skips();
    final halved = await KeepMore.halved();
    if (!mounted) return;
    setState(() {
      _doneToday = done;
      _skips = skips;
      _halved = halved;
      _byDate = byDate;
      _budgets = budgets;
      _txns = all;
      _again = again.take(4).toList();
      _reviewCount = review;
      _getBack = getBack;
      _owe = owe;
      _getBackFrom = from;
      _oweTo = to;
    });
  }

  String _money(num v, String symbol) {
    final whole = v == v.roundToDouble();
    final f = NumberFormat.decimalPatternDigits(locale: 'en_IN', decimalDigits: whole ? 0 : 2);
    return '${v < 0 ? '−' : ''}$symbol${f.format(v.abs())}';
  }

  double _num(String s) => double.tryParse(s.replaceAll(',', '')) ?? 0;

  Future<void> _openQuickAdd({String type = 'expense'}) async {
    final added = await QuickAddScreen.open(context, type: type);
    if (added && mounted) landNew();
  }

  Future<void> _scanReceipt() async {
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (picked == null || !mounted) return;
    final scan = await ReceiptService.recognize(picked.path);
    if (!mounted) return;
    if (scan == null) {
      AppToast.error(context, 'Could not read text from this image.');
      return;
    }
    await ReceiptService.openForm(context, scan: scan);
    if (mounted) _loadDashboard();
  }

  Future<void> _addAgain(_Again a, String symbol) async {
    if (!await confirmSpendAfterDone(context, amount: a.amount, symbol: symbol)) return;
    if (!mounted) return;
    _doneToday = await KeepMore.isDoneToday();
    AppHaptics.confirm();
    final id = await TransactionStore.create(amount: a.amount, type: 'expense', category: a.category, notes: a.note);
    if (!mounted) return;
    await _loadDashboard();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('−${_money(a.amount, symbol)} added · ${a.label}'),
          duration: const Duration(seconds: 4),
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 96),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () async {
              await TransactionStore.remove(id);
              if (mounted) _loadDashboard();
            },
          ),
        ),
      );
  }

  // ─── Home: top part ──────────────────────────────────────────────────────

  Widget _header(DashboardData d, [HomeBarsConfig? cfg, bool preview = false]) {
    final b = cfg ?? _layout.bars;
    final parts = d.user.displayName.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    final firstName = parts.isEmpty ? '' : parts.first;
    final full = d.user.displayName.trim().isEmpty ? firstName : d.user.displayName.trim();
    final name = switch (b.name) {
      'none' => '',
      'first' => firstName,
      _ => full,
    };
    final editing = _editing && !preview;
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 16),
      child: SizedBox(
        height: 48,
        child: Row(
          children: [
            Semantics(
              button: true,
              label: 'Profile and settings',
              excludeSemantics: true,
              child: SpringPress(
                onTap: () async {
                  await Navigator.pushNamed(context, '/profile');
                  if (mounted) _loadDashboard();
                },
                child: ProfileAvatar(
                  name: d.user.displayName,
                  avatar: d.user.avatar,
                  size: 44,
                  background: AppColors.dark,
                  foreground: AppColors.accent,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (b.greeting)
                    Text(
                      'Good ${d.greeting.toLowerCase()}',
                      style: name.isEmpty ? AppText.rowTitle.copyWith(fontSize: 17) : AppText.rowSub,
                    ),
                  if (name.isNotEmpty)
                    preview
                        ? Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.text),
                        )
                        : MorphText(
                          id: 'home-name',
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.text),
                        ),
                ],
              ),
            ),
            if (editing)
              Semantics(
                button: true,
                label: 'Done editing Home',
                excludeSemantics: true,
                child: SpringPress(
                  haptic: HapticKind.confirm,
                  onTap: _stopEditing,
                  child: Container(
                    height: 44,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: AppColors.dark, borderRadius: BorderRadius.circular(22)),
                    child: Text(
                      'Done',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.accent),
                    ),
                  ),
                ),
              )
            else
              Semantics(
                button: true,
                label: _unread + _reviewCount > 0 ? 'Notifications, ${_unread + _reviewCount} new' : 'Notifications',
                excludeSemantics: true,
                child: SpringPress(
                  haptic: HapticKind.none,
                  onTap: _openNotifications,
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: AppColors.accent,
                      shape: BoxShape.circle,
                      boxShadow: AppShadows.accent,
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        const Icon(Icons.notifications_rounded, size: 22, color: AppColors.dark),
                        if (_unread + _reviewCount > 0)
                          Positioned(
                            top: 9,
                            right: 10,
                            child: Container(
                              width: 12,
                              height: 12,
                              decoration: BoxDecoration(
                                color: AppColors.dark,
                                shape: BoxShape.circle,
                                border: Border.all(color: AppColors.accent, width: 2),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// The Add expense row under the top card, in the style the person picked.
  Widget _actions([HomeBarsConfig? cfg]) {
    final style = (cfg ?? _layout.bars).add;
    final slim = style == 'slim';
    final h = slim ? 46.0 : 58.0;
    final add = Semantics(
      button: true,
      label: 'Add expense',
      excludeSemantics: true,
      child: SpringPress(
        haptic: HapticKind.confirm,
        onTap: _openQuickAdd,
        child: Container(
          height: h,
          decoration: BoxDecoration(
            color: AppColors.accent,
            borderRadius: BorderRadius.circular(slim ? AppRadius.lg : AppRadius.xl),
            boxShadow: AppShadows.accent,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: slim ? 26 : 30,
                height: slim ? 26 : 30,
                decoration: const BoxDecoration(color: AppColors.dark, shape: BoxShape.circle),
                child: Icon(Icons.add_rounded, size: slim ? 18 : 20, color: AppColors.accent),
              ),
              const SizedBox(width: 10),
              Text(
                'Add expense',
                style: TextStyle(fontSize: slim ? 14.5 : 16, fontWeight: FontWeight.w800, color: AppColors.dark),
              ),
            ],
          ),
        ),
      ),
    );
    if (style == 'add') return add;
    final pair = style == 'pair';
    final scan = Semantics(
      button: true,
      label: 'Scan receipt',
      excludeSemantics: true,
      child: SpringPress(
        onTap: _scanReceipt,
        child: Container(
          width: pair ? null : h,
          height: h,
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(slim ? AppRadius.lg : AppRadius.xl),
            boxShadow: AppShadows.soft,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.document_scanner_rounded, size: slim ? 20 : 24, color: AppColors.dark),
              if (pair) ...[
                const SizedBox(width: 8),
                const Text(
                  'Scan receipt',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.dark),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    return Row(children: [Expanded(child: add), const SizedBox(width: 10), pair ? Expanded(child: scan) : scan]);
  }

  void _edit(TransactionModel txn) => TransactionFormScreen.show(
    context,
    transactionId: txn.id,
    onSaved: () {
      _loadDashboard();
      if (!_isThisMonth) _loadMonth(_month);
    },
  );

  Future<void> _delete(TransactionModel txn, GlobalKey<ThanosSnapWidgetState> snapKey) async {
    final sign = txn.isIncome ? '+' : '−';
    final ok = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: const Text('Delete this entry?'),
            content: Text(
              '${txn.notes.trim().isNotEmpty ? txn.notes.trim() : txn.category.name} '
              '($sign${_data?.currencySymbol ?? '₹'}${txn.amount}) will be removed.',
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
              TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
            ],
          ),
    );
    if (ok != true || !mounted) return;
    AppHaptics.confirm();
    await snapKey.currentState?.startSnap();
    await TransactionStore.remove(txn.id);
    if (!mounted) return;
    await _loadDashboard();
    if (!_isThisMonth) _loadMonth(_month);
    if (mounted) AppToast.success(context, 'Deleted');
  }

  // ─── Home: the lens card ─────────────────────────────────────────────────

  List<TransactionModel> _inMonth(DateTime m) =>
      _txns.where((t) {
        final x = t.date.toLocal();
        return x.year == m.year && x.month == m.month;
      }).toList();

  /// Category totals of [list] (expenses), largest first; past the fourth they join "Other".
  List<(String, IconData, double, int?)> _categoryTotals(List<TransactionModel> list) {
    final map = <String, (IconData, double, int?)>{};
    for (final t in list) {
      if (t.isIncome) continue;
      final v = double.tryParse(t.amount) ?? 0;
      final prev = map[t.category.name];
      map[t.category.name] = (IconMapper.map(t.category.icon), (prev?.$2 ?? 0) + v, t.category.id);
    }
    final sorted =
        map.entries.map((e) => (e.key, e.value.$1, e.value.$2, e.value.$3)).toList()
          ..sort((a, b) => b.$3.compareTo(a.$3));
    if (sorted.length <= 5) return sorted;
    final rest = sorted.skip(4).fold<double>(0, (a, c) => a + c.$3);
    return [...sorted.take(4), ('Other', Icons.more_horiz_rounded, rest, null)];
  }

  static String _payShort(String m) => switch (m) {
    'upi' => 'UPI',
    'cash' => 'Cash',
    'card' => 'Card',
    'bank' => 'Bank',
    _ => '',
  };

  HomeLensData _lensData(DashboardData d) {
    final now = DateTime.now();
    final m = _month;
    final days = DateUtils.getDaysInMonth(m.year, m.month);
    final day = _isThisMonth ? now.day : days;
    final list = _inMonth(m);
    var spentLocal = 0.0, incomeLocal = 0.0;
    for (final t in list) {
      final v = double.tryParse(t.amount) ?? 0;
      if (t.isIncome) {
        incomeLocal += v;
      } else {
        spentLocal += v;
      }
    }
    final spent = _isThisMonth ? _num(d.monthlyExpenses) : (_past?.spent ?? spentLocal);
    final income = _isThisMonth ? _num(d.monthlyIncome) : (_past?.income ?? incomeLocal);
    // Last month, by the same day.
    final prev = DateTime(m.year, m.month - 1);
    final prevList = _inMonth(prev).where((t) => !t.isIncome).toList();
    final lastSame =
        prevList.isEmpty
            ? null
            : prevList
                .where((t) => t.date.toLocal().day <= day)
                .fold<double>(0, (a, t) => a + (double.tryParse(t.amount) ?? 0));
    final todayList =
        !_isThisMonth
            ? <TransactionModel>[]
            : (list.where((t) => !t.isIncome && DateUtils.isSameDay(t.date.toLocal(), now)).toList()
              ..sort((a, b) => b.date.compareTo(a.date)));
    return HomeLensData(
      month: m,
      isThisMonth: _isThisMonth,
      day: day,
      days: days,
      income: income,
      spent: spent,
      categories: [for (final c in _categoryTotals(list)) LensCategory(c.$1, c.$2, c.$3)],
      byDate: _byDate,
      lastMonthSameDay: lastSame,
      today: [
        for (final t in todayList)
          LensEntry(
            IconMapper.map(t.category.icon),
            t.notes.trim().isNotEmpty ? t.notes.trim() : t.category.name,
            [
              t.category.name,
              DateFormat('h:mm a').format(t.date.toLocal()),
              _payShort(t.paymentMethod),
            ].where((x) => x.isNotEmpty).join(' · '),
            double.tryParse(t.amount) ?? 0,
            t.date.toLocal(),
          ),
      ],
      usual: [for (final a in _again) LensEntry(IconMapper.map(a.category?.icon ?? 'category'), a.label, '', a.amount)],
      symbol: d.currencySymbol,
      doneToday: _isThisMonth && _doneToday,
      keptSoFar:
          _isThisMonth
              ? KeepMore.stats(
                byDate: _byDate,
                month: m,
                day: day,
                share: income > 0 ? income / days : 0,
                doneToday: _doneToday,
              ).kept
              : 0,
    );
  }

  // ─── Home: keep more ────────────────────────────────────────────────────

  KeepStats _keepStats(HomeLensData l) =>
      KeepMore.stats(byDate: _byDate, month: l.month, day: l.day, share: l.share, doneToday: _doneToday);

  /// The usual buys, as one-tap skips (biggest three of the four most repeated).
  List<SkipOption> get _skipOptions {
    final list = [for (final a in _again) SkipOption(a.label, a.amount, IconMapper.map(a.category?.icon ?? 'category'))]
      ..sort((a, b) => b.amount.compareTo(a.amount));
    return list.take(3).toList();
  }

  Widget _keepMore(DashboardData d, HomeLensData l, [HomeCardConfig? cfg]) {
    final c = cfg ?? HomeLayout.card('keep');
    if (l.share <= 0 || !(c.on('jar') || c.on('streak'))) return const SizedBox.shrink();
    final stats = _keepStats(l);
    final today = DateTime.now().day;
    final opts = _skipOptions;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader('Keep more'),
        if (c.on('jar')) ...[
          KeepJarCard(
            stats: stats,
            income: l.income,
            daysInMonth: l.days,
            symbol: d.currencySymbol,
            options: c.on('skips') ? opts : const [],
            skippedToday: {
              for (final s in _skips)
                if (s.$1 == today) s.$2,
            },
            skips: _skips,
            onSkip: (o) => _skip(o, d.currencySymbol),
          ),
        ],
        if (c.on('streak')) ...[
          if (c.on('jar')) const SizedBox(height: 12),
          StreakCard(stats: stats, day: l.day, daysInMonth: l.days, share: l.share, symbol: d.currencySymbol),
        ],
      ],
    );
  }

  Future<void> _markDone(HomeLensData l) async {
    AppHaptics.confirm();
    await KeepMore.setDoneToday(true);
    if (!mounted) return;
    setState(() => _doneToday = true);
    final left = l.share - l.todaySpent;
    if (left > 0) AppToast.success(context, 'Done for today. ${_money(left.roundToDouble(), l.symbol)} kept.');
  }

  Future<void> _skip(SkipOption o, String sym) async {
    AppHaptics.confirm();
    await KeepMore.addSkip(o.label, o.amount);
    final skips = await KeepMore.skips();
    if (!mounted) return;
    setState(() => _skips = skips);
    final total = skips.fold<double>(0, (a, s) => a + s.$3);
    AppToast.success(context, 'Skipped ${o.label}. ${_money(total.roundToDouble(), sym)} not spent this month.');
  }

  Future<void> _toggleHalf(String key) async {
    final next = {..._halved};
    if (!next.remove(key)) next.add(key);
    await KeepMore.setHalved(next);
    AppHaptics.tap();
    if (mounted) setState(() => _halved = next);
  }

  // ─── Home: worth knowing ─────────────────────────────────────────────────

  List<Widget> _insights(DashboardData d, HomeLensData l, [HomeCardConfig? cfg]) {
    final c = cfg ?? HomeLayout.card('insights');
    final out = <Widget>[];
    final sym = d.currencySymbol;
    String m(double v) => _money(v.roundToDouble(), sym);
    String k(double v) => v.abs() >= 1000 ? '$sym${(v / 1000).toStringAsFixed(1).replaceAll('.0', '')}k' : m(v);
    final month = DateFormat('MMMM').format(l.month);
    // Shares are of what the phone has for the month, the same numbers as the rows below.
    final monthTotal = _inMonth(
      l.month,
    ).where((t) => !t.isIncome).fold<double>(0, (a, t) => a + (double.tryParse(t.amount) ?? 0));
    TextStyle bold(bool dark) => TextStyle(fontWeight: FontWeight.w800, color: dark ? Colors.white : AppColors.text);

    // 1 · the budget that went furthest over: the most urgent, so first and dark.
    final over =
        _budgets.values.where((b) => b.limit > 0 && b.spent > b.limit).toList()
          ..sort((a, b) => (b.spent - b.limit).compareTo(a.spent - a.limit));
    if (c.on('budget') && over.isNotEmpty) {
      final b = over.first;
      final f = b.limit / b.spent;
      out.add(
        InsightCard(
          dark: true,
          icon: IconMapper.map(b.icon),
          topic: '${b.name} budget',
          badge: 'Needs a look',
          value: '+${m(b.spent - b.limit)}',
          unit: 'over',
          why: TextSpan(
            children: [
              TextSpan(text: '${b.name} passed its ${m(b.limit)} budget'),
              if (b.ranOutDay != null) ...[
                const TextSpan(text: ' on '),
                TextSpan(text: '${b.ranOutDay} ${DateFormat('MMM').format(l.month)}', style: bold(true)),
              ],
              if (monthTotal > 0) TextSpan(text: '. It\'s ${(b.spent / monthTotal * 100).round()}% of all you spent.'),
            ],
          ),
          picture: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              PlateLabels('Budget ${m(b.limit)}', 'Spent ${m(b.spent)}', dark: true, strongRight: true),
              ShareBar(
                parts: [BarPart(f, KitColors.paper), BarPart(1 - f, AppColors.accent)],
                height: 12,
                track: AppColors.darkCardRaised,
                mark: l.isThisMonth ? l.day / l.days : null,
                markRing: Colors.transparent,
                markColor: AppColors.mutedLight,
              ),
            ],
          ),
          action: 'Open budgets',
          onAction: () => widget.onTabChange?.call(2),
        ),
      );
    }

    // 2 · against last month by the same day.
    final last = l.lastMonthSameDay;
    if (c.on('vs') && last != null && last > 0 && l.isThisMonth) {
      final diff = l.spent - last;
      final prevName = DateFormat('MMMM').format(DateTime(l.month.year, l.month.month - 1));
      final mx = math.max(last, l.spent);
      Widget bar(String label, double v, Color c, bool strong) => Row(
        children: [
          SizedBox(
            width: 30,
            child: Text(
              label,
              style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: AppColors.mutedLight),
            ),
          ),
          Expanded(child: ProgressBar(value: v / mx, height: 10, color: c, track: KitColors.track, mark: 1)),
          SizedBox(
            width: 54,
            child: Text(
              k(v),
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                color: strong ? AppColors.text : AppColors.mutedLight,
              ),
            ),
          ),
        ],
      );
      out.add(
        InsightCard(
          icon: diff <= 0 ? Icons.trending_down_rounded : Icons.trending_up_rounded,
          topic: 'Vs $prevName',
          value: m(diff.abs()),
          unit: diff <= 0 ? 'less' : 'more',
          why: TextSpan(
            text:
                'Than you\'d spent by ${l.day} $prevName. ${diff <= 0 ? 'Nice going.' : 'Worth a look at the categories below.'}',
          ),
          picture: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              bar(
                DateFormat('MMM').format(DateTime(l.month.year, l.month.month - 1)).toUpperCase(),
                last,
                AppColors.mutedLight,
                false,
              ),
              const SizedBox(height: 8),
              bar(DateFormat('MMM').format(l.month).toUpperCase(), l.spent, AppColors.dark, true),
            ],
          ),
          action: 'See activity',
          onAction: () => widget.onTabChange?.call(1),
        ),
      );
    }

    // 3 · where the month ends at this pace.
    if (c.on('byend') && l.income > 0 && l.isThisMonth && l.day < l.days) {
      final pace = l.spent / l.day * l.days;
      final keep = l.income - pace;
      final f = (pace / l.income).clamp(0.0, 1.0);
      out.add(
        InsightCard(
          icon: Icons.savings_rounded,
          topic: 'By the ${l.days}th',
          value: keep >= 0 ? k(keep) : '−${k(-keep)}',
          unit: keep >= 0 ? 'you\'ll keep' : 'short',
          why: TextSpan(
            children: [
              const TextSpan(text: 'At this pace, '),
              TextSpan(text: keep >= 0 ? '${(keep / l.income * 100).round()}%' : m(-keep), style: bold(false)),
              TextSpan(
                text: keep >= 0 ? ' of $month\'s income stays with you.' : ' more than $month\'s income goes out.',
              ),
            ],
          ),
          picture: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              PlateLabels('Spend ~${k(pace)}', keep >= 0 ? 'Keep ${k(keep)}' : 'Over ${k(-keep)}', strongRight: true),
              ShareBar.light(
                parts: [BarPart(f, AppColors.dark), if (f < 1) BarPart(1 - f, AppColors.accent)],
                height: 12,
                mark: l.day / l.days,
              ),
            ],
          ),
          action: 'Set a budget',
          onAction: () => widget.onTabChange?.call(2),
        ),
      );
    }

    // 4 · a habit: the most frequent repeat this month.
    final habit = _habit(l);
    if (c.on('habit') && habit != null) {
      final (a, days) = habit;
      out.add(
        InsightCard(
          icon: IconMapper.map(a.category?.icon ?? 'category'),
          topic: 'Habit',
          value: '${a.label} × ${days.length}',
          unit: m(a.amount * days.length),
          why: TextSpan(
            children: [
              TextSpan(
                text: days.length * 2 >= l.day ? 'About every other day. ' : '${days.length} times this month. ',
              ),
              const TextSpan(text: 'That\'s '),
              TextSpan(text: m(a.amount * days.length * 12), style: bold(false)),
              const TextSpan(text: ' a year.'),
            ],
          ),
          picture: _habitDots(days, l),
          action: 'Add ${a.label} ${m(a.amount)}',
          actionIcon: Icons.add_rounded,
          onAction: () => _addAgain(a, sym),
        ),
      );
    }
    // Small buys that add up (repeat buys up to 500 each, 3+ times this month).
    final small = KeepMore.smallBuys(_inMonth(l.month).where((t) => !t.isIncome));
    if (c.on('small') && l.isThisMonth && small.isNotEmpty) {
      final top = small.take(2).toList();
      final halvedSave = small.where((b) => _halved.contains(b.key)).fold<double>(0, (a, b) => a + b.total / 2);
      final all = small.fold<double>(0, (a, b) => a + b.total);
      out.add(
        InsightCard(
          icon: Icons.water_drop_rounded,
          topic: 'Small buys',
          value: m(all),
          unit: 'this month',
          why: TextSpan(
            children:
                halvedSave > 0
                    ? [
                      const TextSpan(text: 'Halving them keeps '),
                      TextSpan(text: m(halvedSave), style: bold(false)),
                      const TextSpan(text: ' next month.'),
                    ]
                    : [
                      TextSpan(text: '${small.map((b) => '${b.label} ${b.count}×').join(', ')}. '),
                      const TextSpan(text: 'Halve one to keep more next month.'),
                    ],
          ),
          picture: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final b in top)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      Container(
                        width: 24,
                        height: 24,
                        decoration: const BoxDecoration(color: AppColors.card, shape: BoxShape.circle),
                        child: Icon(IconMapper.map(b.categoryIcon), size: 13, color: AppColors.text),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${b.label} · ${b.count}× · ${m(b.total)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.text),
                        ),
                      ),
                      SpringPress(
                        haptic: HapticKind.none,
                        onTap: () => _toggleHalf(b.key),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          curve: AppMotion.easeOut,
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: _halved.contains(b.key) ? AppColors.accent : AppColors.card,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            _halved.contains(b.key) ? 'Halved' : 'Half it',
                            style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: AppColors.text),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          action: 'See activity',
          onAction: () => widget.onTabChange?.call(1),
        ),
      );
    }

    // This week's challenge: a target a little under the usual week.
    final target = l.isThisMonth ? KeepMore.weekTarget(_byDate, DateTime.now(), l.share) : null;
    if (c.on('challenge') && target != null) {
      final today = DateUtils.dateOnly(DateTime.now());
      var week = 0.0;
      for (var k = 0; k < 7; k++) {
        week += _byDate[today.subtract(Duration(days: k))] ?? 0;
      }
      final over = week > target;
      out.add(
        InsightCard(
          icon: Icons.emoji_events_rounded,
          topic: 'This week\'s challenge',
          value: m((target - week).abs()),
          unit: over ? 'over ${m(target)}' : 'left of ${m(target)}',
          why: TextSpan(
            children:
                over
                    ? [const TextSpan(text: 'This week went past the target. A new week starts tomorrow.')]
                    : [
                      const TextSpan(text: 'Your usual week, a little less. Finish under it and keep '),
                      TextSpan(text: m(target - week), style: bold(false)),
                      const TextSpan(text: '.'),
                    ],
          ),
          picture: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              PlateLabels('Spent ${m(week)}', 'Target ${m(target)}', strongRight: true),
              ProgressBar(
                value: week / target,
                height: 10,
                color: over ? AppColors.dark : AppColors.accent,
                track: KitColors.track,
                mark: 1,
              ),
            ],
          ),
          action: 'See this week',
          onAction: () => widget.onTabChange?.call(1),
        ),
      );
    }
    return c.count == null ? out : out.take(c.count!).toList();
  }

  /// The repeat bought on the most days this month (4 days or more).
  (_Again, Set<int>)? _habit(HomeLensData l) {
    if (!l.isThisMonth) return null;
    (_Again, Set<int>)? best;
    for (final a in _again) {
      final days = <int>{};
      for (final t in _inMonth(l.month)) {
        if (t.isIncome) continue;
        final label = t.notes.trim().isNotEmpty ? t.notes.trim() : t.category.name;
        if (label.toLowerCase() == a.label.toLowerCase() &&
            ((double.tryParse(t.amount) ?? 0) - a.amount).abs() < 0.01) {
          days.add(t.date.toLocal().day);
        }
      }
      if (days.length >= 4 && (best == null || days.length > best.$2.length)) best = (a, days);
    }
    return best;
  }

  Widget _habitDots(Set<int> days, HomeLensData l) {
    final cols = (l.days / 2).ceil();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var r = 0; r < 2; r++)
          Padding(
            padding: EdgeInsets.only(bottom: r == 0 ? 3 : 0),
            child: Row(
              children: [
                for (var c = 0; c < cols; c++)
                  Builder(
                    builder: (_) {
                      final day = r * cols + c + 1;
                      final future = day > l.day;
                      return Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 1.5),
                          child: AspectRatio(
                            aspectRatio: 1,
                            child:
                                day > l.days
                                    ? const SizedBox()
                                    : Container(
                                      decoration: BoxDecoration(
                                        color: days.contains(day) ? AppColors.dark : (future ? null : KitColors.track),
                                        borderRadius: BorderRadius.circular(4),
                                        border: future ? Border.all(color: KitColors.track, width: 1.2) : null,
                                      ),
                                    ),
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _worthKnowing(DashboardData d, HomeLensData l, [HomeCardConfig? cfg]) {
    final c = cfg ?? HomeLayout.card('insights');
    final cards = _insights(d, l, c);
    if (cards.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader('Worth knowing', count: cards.length),
        if (c.style == 'list')
          for (var i = 0; i < cards.length; i++) ...[if (i > 0) const SizedBox(height: 10), cards[i]]
        else
          SwipeDeck(count: cards.length, cardHeight: 288, itemBuilder: (context, i, front) => cards[i]),
      ],
    );
  }

  // ─── Home: where it's going ──────────────────────────────────────────────

  Widget _whereItGoes(DashboardData d, HomeLensData l, [HomeCardConfig? cfg]) {
    final cc = cfg ?? HomeLayout.card('categories');
    final list = _inMonth(l.month).where((t) => !t.isIncome).toList();
    final all = _categoryTotals(list);
    if (all.isEmpty) return const SizedBox.shrink();
    final total = all.fold<double>(0, (a, c) => a + c.$3);
    final cats = all.take(cc.count ?? all.length).toList();
    final sym = d.currencySymbol;
    if (cc.style == 'bar' || cc.style == 'tiles') return _whereItGoesAlt(d, l, cc, cats, total);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader('Where it\'s going', action: 'Budgets', onAction: () => widget.onTabChange?.call(2)),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(AppRadius.xxl),
            boxShadow: AppShadows.soft,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    _money(total.roundToDouble(), sym),
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.6,
                      color: AppColors.text,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'spent in ${DateFormat('MMMM').format(l.month)} · ${cats.length} categories',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.rowSub,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              ShareBar.light(
                parts: [for (var i = 0; i < cats.length; i++) BarPart(cats[i].$3, KitColors.light(i))],
                height: 10,
                mark: l.isThisMonth ? l.day / l.days : null,
              ),
              for (var i = 0; i < cats.length; i++) ...[
                if (i > 0) const Divider(height: 1, color: AppColors.border),
                Builder(
                  builder: (_) {
                    final c = cats[i];
                    final b = c.$4 == null ? null : _budgets[c.$4];
                    final hasBudget = b != null && b.limit > 0 && l.isThisMonth;
                    final top =
                        (list.where((t) => t.category.name == c.$1).toList()..sort(
                              (a, b) => (double.tryParse(b.amount) ?? 0).compareTo(double.tryParse(a.amount) ?? 0),
                            ))
                            .take(3)
                            .map(
                              (t) => (
                                t.notes.trim().isNotEmpty
                                    ? t.notes.trim()
                                    : DateFormat('d MMM').format(t.date.toLocal()),
                                _money((double.tryParse(t.amount) ?? 0).roundToDouble(), sym),
                              ),
                            )
                            .toList();
                    return CategoryUsageRow(
                      icon: c.$2,
                      dot: KitColors.light(i),
                      name: c.$1,
                      amount: cc.on('amount') ? _money(c.$3.roundToDouble(), sym) : '',
                      share: cc.on('share') ? '${(c.$3 / total * 100).round()}%' : '',
                      budgetFraction: hasBudget && cc.on('budget') ? b.spent / b.limit : null,
                      mark: hasBudget && l.isThisMonth ? l.day / l.days : null,
                      note:
                          !hasBudget || !cc.on('budget')
                              ? null
                              : b.spent > b.limit
                              ? '${_money((b.spent - b.limit).roundToDouble(), sym)} over its ${_money(b.limit, sym)} budget'
                              : '${_money((b.limit - b.spent).roundToDouble(), sym)} left of ${_money(b.limit, sym)}',
                      top: c.$1 == 'Other' ? const [] : top,
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  // ─── Home: split ─────────────────────────────────────────────────────────

  Widget _split(DashboardData d, [HomeCardConfig? cfg]) {
    if (_getBack <= 0 && _owe <= 0) return const SizedBox.shrink();
    final c = cfg ?? HomeLayout.card('split');
    if (c.style == 'net') return _splitNet(d, c);
    final sym = d.currencySymbol;
    String names(List<String> n) =>
        !c.on('names') || n.isEmpty
            ? ''
            : n.length <= 2
            ? n.join(', ')
            : '${n.take(2).join(', ')} +${n.length - 2}';
    Widget half(String label, double v, String who, bool owe) => Expanded(
      child: SpringPress(
        haptic: HapticKind.tap,
        onTap: () => widget.onTabChange?.call(4),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: KitColors.plate, borderRadius: BorderRadius.circular(18)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(color: owe ? AppColors.dark : AppColors.accent, shape: BoxShape.circle),
                child: Icon(
                  owe ? Icons.north_east_rounded : Icons.south_west_rounded,
                  size: 15,
                  color: owe ? Colors.white : AppColors.dark,
                ),
              ),
              const SizedBox(height: 10),
              Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.muted)),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  v > 0 ? _money(v.roundToDouble(), sym) : '—',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                    color: AppColors.text,
                  ),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                v > 0 ? who : 'All settled',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, height: 1.35, fontWeight: FontWeight.w600, color: AppColors.muted),
              ),
            ],
          ),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader('Split', action: 'Open', onAction: () => widget.onTabChange?.call(4)),
        Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(AppRadius.xxl),
            boxShadow: AppShadows.soft,
          ),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                half('You get back', _getBack, names(_getBackFrom), false),
                const SizedBox(width: 6),
                half('You owe', _owe, names(_oweTo), true),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ─── Home: recent, by day ────────────────────────────────────────────────

  Widget _recent(DashboardData d, [HomeCardConfig? cfg, bool preview = false]) {
    final c = cfg ?? HomeLayout.card('recent');
    final compact = c.style == 'compact';
    final past = _isThisMonth ? null : _past;
    final list = (past?.recent ?? d.recentTransactions).take(c.count ?? 6).toList();
    final sym = d.currencySymbol;
    final today = DateUtils.dateOnly(DateTime.now());
    String dayName(DateTime x) {
      final day = DateUtils.dateOnly(x);
      if (day == today) return 'Today';
      if (day == today.subtract(const Duration(days: 1))) return 'Yesterday';
      return DateFormat('EEEE, d MMM').format(day);
    }

    final groups = <DateTime, List<TransactionModel>>{};
    for (final t in list) {
      groups.putIfAbsent(DateUtils.dateOnly(t.date.toLocal()), () => []).add(t);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          _isThisMonth ? 'Recent' : 'In ${DateFormat('MMMM').format(_month)}',
          action: 'See all',
          onAction: () => widget.onTabChange?.call(1),
        ),
        Container(
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(AppRadius.xxl),
            boxShadow: AppShadows.soft,
          ),
          clipBehavior: Clip.antiAlias,
          child:
              list.isEmpty
                  ? Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      _isThisMonth
                          ? 'No entries yet. Tap “Add expense” to log your first one.'
                          : 'Nothing was logged in ${DateFormat('MMMM').format(_month)}.',
                      style: AppText.rowSub,
                    ),
                  )
                  : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (compact) const SizedBox(height: 6),
                      for (final e in groups.entries) ...[
                        if (!compact)
                          DayHeader(
                            dayName(e.key),
                            total:
                                !c.on('totals')
                                    ? null
                                    : () {
                                      final spent = e.value
                                          .where((t) => !t.isIncome)
                                          .fold<double>(0, (a, t) => a + (double.tryParse(t.amount) ?? 0));
                                      return spent > 0 ? '−${_money(spent.roundToDouble(), sym)}' : null;
                                    }(),
                          ),
                        for (var i = 0; i < e.value.length; i++) ...[
                          if (i > 0 || (compact && e.key != groups.keys.first))
                            const Divider(height: 1, indent: 68, endIndent: 16, color: AppColors.border),
                          Builder(
                            builder: (_) {
                              final txn = e.value[i];
                              if (preview) {
                                return TransactionTile(
                                  transaction: txn,
                                  currencySymbol: sym,
                                  card: false,
                                  timeOnly: !compact,
                                );
                              }
                              final snapKey = _snapKeys.putIfAbsent(txn.id, () => GlobalKey<ThanosSnapWidgetState>());
                              Widget look() => TransactionTile(
                                    transaction: txn,
                                    currencySymbol: sym,
                                    card: false,
                                    timeOnly: !compact,
                                    showActions: true,
                                    onTap: () => _edit(txn),
                                    onEdit: () => _edit(txn),
                                    onDelete: () => _delete(txn, snapKey),
                                  );
                              _rowLooks[txn.id] = look;
                              Widget row = ThanosSnapWidget(key: snapKey, child: look());
                              if (_landedId == txn.id) row = LandedSweep(key: ValueKey('landed-${txn.id}'), child: row);
                              if (_enteringId == txn.id) {
                                // Opens from nothing so the rows below glide down; stays hidden
                                // until the flying slip lands exactly on it.
                                row = SizeTransition(
                                  sizeFactor: CurvedAnimation(parent: _enterC, curve: const Cubic(0.2, 0.85, 0.25, 1)),
                                  alignment: Alignment.topCenter,
                                  child: KeyedSubtree(
                                    key: _rowKeys.putIfAbsent(txn.id, GlobalKey.new),
                                    child: Visibility(
                                      visible: false,
                                      maintainSize: true,
                                      maintainAnimation: true,
                                      maintainState: true,
                                      child: row,
                                    ),
                                  ),
                                );
                              }
                              return row;
                            },
                          ),
                        ],
                      ],
                      const SizedBox(height: 6),
                    ],
                  ),
        ),
      ],
    );
  }

  // ─── Home: other looks for Where it's going and Split ────────────────────

  Widget _whereItGoesAlt(
    DashboardData d,
    HomeLensData l,
    HomeCardConfig c,
    List<(String, IconData, double, int?)> cats,
    double total,
  ) {
    final sym = d.currencySymbol;
    final mark = l.isThisMonth ? l.day / l.days : null;
    BudgetInfo? budgetOf((String, IconData, double, int?) x) {
      final b = x.$4 == null ? null : _budgets[x.$4];
      return b != null && b.limit > 0 && l.isThisMonth ? b : null;
    }

    String pct(double v) => '${(v / total * 100).round()}%';
    final Widget body;
    if (c.style == 'bar') {
      final shown = cats.fold<double>(0, (a, x) => a + x.$3);
      final over = [
        for (final x in cats)
          if (budgetOf(x) case final b? when b.spent > b.limit) (x.$1, b.spent - b.limit),
      ];
      final anyBudget = cats.any((x) => budgetOf(x) != null);
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                _money(total.roundToDouble(), sym),
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.6,
                  color: AppColors.text,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(child: Text('spent in ${DateFormat('MMMM').format(l.month)}', style: AppText.rowSub)),
            ],
          ),
          const SizedBox(height: 10),
          ShareBar.light(
            parts: [
              for (var i = 0; i < cats.length; i++) BarPart(cats[i].$3, KitColors.light(i)),
              if (total - shown > 0.5) BarPart(total - shown, KitColors.light(4)),
            ],
            height: 12,
            mark: mark,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              for (var i = 0; i < cats.length; i++)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(color: KitColors.light(i), shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      [
                        cats[i].$1,
                        if (c.on('amount')) _money(cats[i].$3.roundToDouble(), sym),
                        if (c.on('share')) pct(cats[i].$3),
                      ].join(' · '),
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.text),
                    ),
                  ],
                ),
            ],
          ),
          if (c.on('budget') && anyBudget) ...[
            const SizedBox(height: 10),
            Text(
              over.isEmpty
                  ? 'Every budget here is within its limit.'
                  : '${over.first.$1} is ${_money(over.first.$2.roundToDouble(), sym)} over its budget'
                      '${over.length > 1 ? ', and ${over.length - 1} more' : ''}.',
              style: AppText.rowSub.copyWith(height: 1.4),
            ),
          ],
        ],
      );
    } else {
      body = LayoutBuilder(
        builder: (context, box) {
          final w = (box.maxWidth - 8) / 2;
          return Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final x in cats)
                Builder(
                  builder: (_) {
                    final b = c.on('budget') ? budgetOf(x) : null;
                    final isOver = b != null && b.spent > b.limit;
                    return Container(
                      width: w,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: KitColors.plate, borderRadius: BorderRadius.circular(18)),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 30,
                            height: 30,
                            decoration: const BoxDecoration(color: AppColors.card, shape: BoxShape.circle),
                            child: Icon(x.$2, size: 16, color: AppColors.categoryInk),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            x.$1,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.text),
                          ),
                          if (c.on('amount'))
                            Text(
                              _money(x.$3.roundToDouble(), sym),
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                                color: AppColors.text,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          if (b != null) ...[
                            const SizedBox(height: 6),
                            MiniBar(fraction: b.spent / b.limit, over: isOver, mark: mark),
                            const SizedBox(height: 4),
                            Text(
                              isOver
                                  ? '${_money((b.spent - b.limit).roundToDouble(), sym)} over'
                                  : '${_money((b.limit - b.spent).roundToDouble(), sym)} left',
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.muted),
                            ),
                          ],
                          if (c.on('share'))
                            Text(
                              '${pct(x.$3)} of spending',
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.muted),
                            ),
                        ],
                      ),
                    );
                  },
                ),
            ],
          );
        },
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader('Where it\'s going', action: 'Budgets', onAction: () => widget.onTabChange?.call(2)),
        HomeCardBody(padding: const EdgeInsets.all(14), child: body),
      ],
    );
  }

  Widget _splitNet(DashboardData d, HomeCardConfig c) {
    final sym = d.currencySymbol;
    final net = _getBack - _owe;
    final groups = [..._getBackFrom, ..._oweTo];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader('Split', action: 'Open', onAction: () => widget.onTabChange?.call(4)),
        HomeCardBody(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    '${net >= 0 ? '+' : '−'}${_money(net.abs().roundToDouble(), sym)}',
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.8,
                      color: AppColors.text,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(net >= 0 ? 'overall, comes back to you' : 'overall, you owe', style: AppText.rowSub),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'You get back ${_money(_getBack.roundToDouble(), sym)}, you owe ${_money(_owe.roundToDouble(), sym)}'
                '${c.on('names') && groups.isNotEmpty ? ' (${groups.take(3).join(', ')}${groups.length > 3 ? ' +${groups.length - 3}' : ''})' : ''}.',
                style: AppText.rowSub.copyWith(height: 1.4),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ─── Home: the cards the person picked (Customise Home) ──────────────────

  Widget _cardFor(DashboardData d, HomeLensData l, HomeCardConfig c, {bool preview = false}) => switch (c.id) {
    'categories' => _whereItGoes(d, l, c),
    'pace' => PaceCard(data: l, config: c),
    'week' => _isThisMonth ? WeekCard(data: l, config: c) : const SizedBox.shrink(),
    'calendar' => CalendarCard(data: l, config: c),
    'keep' => _isThisMonth ? _keepMore(d, l, c) : const SizedBox.shrink(),
    'split' => _isThisMonth ? _split(d, c) : const SizedBox.shrink(),
    'recent' => _recent(d, c, preview),
    'insights' => _isThisMonth ? _worthKnowing(d, l, c) : const SizedBox.shrink(),
    'places' => PlacesHomeCard(
      entries: _inMonth(l.month),
      symbol: d.currencySymbol,
      period: DateFormat('MMMM').format(l.month),
      config: c,
      on: _placesOn,
      preview: preview,
      onTurnOn: _turnOnPlaces,
    ),
    _ => const SizedBox.shrink(),
  };

  static bool _isEmpty(Widget w) => w is SizedBox && w.child == null && w.height == 0;

  /// The card as the editor and the edit frames show it; says why when it has nothing yet.
  Widget _previewCard(DashboardData d, HomeLensData l, HomeCardConfig c) {
    final w = _cardFor(d, l, c, preview: true);
    if (!_isEmpty(w)) return w;
    final why =
        !_isThisMonth && const {'week', 'keep', 'split', 'insights'}.contains(c.id)
            ? 'Shows for this month.'
            : switch (c.id) {
              'split' => 'You\'re all settled. It shows when someone owes you, or you owe.',
              'keep' =>
                l.share <= 0 ? 'Add this month\'s income to see what you keep.' : 'Switch something on to show here.',
              'insights' => 'Shows when there\'s something worth knowing.',
              'categories' => 'Shows once you\'ve spent something this month.',
              _ => 'Nothing to show yet.',
            };
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: HomeCardBody(child: Text(why, style: AppText.rowSub.copyWith(height: 1.4))),
    );
  }

  // ─── Home: the board (tiles and cards) and editing it ────────────────────

  /// What the tiles are worked out from: this month, the months before, Split.
  HomeStats _stats(DashboardData d, HomeLensData l) {
    final now = DateTime.now();
    final months = HomeStats.months(
      upTo: DateTime(now.year, now.month),
      entries: _txns.map((t) => (t.date.toLocal(), double.tryParse(t.amount) ?? 0, t.isIncome)),
      serverIncome: d.barIncome,
      serverSpent: d.barExpense,
    );
    final keep = l.isThisMonth && l.share > 0 ? _keepStats(l) : null;
    final places = PlaceGroup.of(_inMonth(l.month));
    return HomeStats(
      now: now,
      month: l.month,
      isThisMonth: l.isThisMonth,
      day: l.day,
      days: l.days,
      income: l.income,
      spent: l.spent,
      byDate: _byDate,
      entries: [
        for (final t in _inMonth(l.month))
          if (!t.isIncome)
            StatEntry(
              t.notes.trim().isNotEmpty ? t.notes.trim() : t.category.name,
              t.category.name,
              t.date.toLocal(),
              double.tryParse(t.amount) ?? 0,
            ),
      ],
      history: [
        for (final m in months)
          if (!m.month.isAfter(l.month)) m.month == l.month ? MonthMoney(m.month, l.income, l.spent) : m,
      ],
      lastMonthSameDay: l.lastMonthSameDay,
      kept: keep?.kept ?? 0,
      counted: keep?.counted ?? 0,
      under: keep?.underDays.length ?? 0,
      getBack: _getBack,
      owe: _owe,
      getBackFrom: _getBackFrom,
      oweTo: _oweTo,
      symbol: d.currencySymbol,
      places: [for (final g in places) (g.name, g.total, g.count)],
      placesOn: _placesOn,
      placeAreas: PlacesHomeCard.areas(places),
    );
  }

  /// A tile or card as Home shows it; [preview] says why a card is empty.
  Widget _item(DashboardData d, HomeLensData l, HomeStats s, HomeItem it, {bool preview = false}) {
    if (it.isTile) {
      return HomeTileCard(spec: HomeLayout.tileSpec(it.tile!)!, value: s.value(it.tile!), wide: it.big, large: it.large);
    }
    return preview ? _previewCard(d, l, it.block!) : _cardFor(d, l, it.block!);
  }

  /// The top card for a layout (the main number picker and the setup).
  Widget _lensFor(HomeLensData l, HomeLayout layout) => HomeLensCard(
    key: ValueKey('lens-preview-${layout.top.key}'),
    data: l,
    onPickMonth: () {},
    onUsual: (_) {},
    onDoneToday: () {},
    initialLens: layout.opensOn,
    config: layout.top,
  );

  /// Loads the saved layout (at start, and when the server's copy or the lock replaced it).
  Future<void> _reloadLayout() async {
    final l = await HomeLayout.load();
    if (!mounted) return;
    setState(() {
      _layout = l;
      if (l.locked) _editing = false;
    });
  }

  /// Something on the board is being dragged: the edit bar steps aside.
  bool _dragging = false;

  void _startEditing() {
    if (_layout.locked) return;
    if (!_editing) {
      AppHaptics.confirm();
      _undo.clear();
      _redo.clear();
    }
    setState(() => _editing = true);
  }

  void _stopEditing() => setState(() {
    _editing = false;
    _hidden = null;
    _undo.clear();
    _redo.clear();
  });

  /// While editing: the layouts before each change (Undo) and the ones undone (Redo).
  final _undo = <HomeLayout>[];
  final _redo = <HomeLayout>[];

  Future<void> _setLayout(HomeLayout l, {bool record = true}) async {
    if (_editing && record && !l.sameAs(_layout)) {
      _undo.add(_layout);
      if (_undo.length > 50) _undo.removeAt(0);
      _redo.clear();
    }
    setState(() => _layout = l);
    await l.save();
  }

  void _undoStep() {
    if (_undo.isEmpty) return;
    AppHaptics.tap();
    _redo.add(_layout);
    _hidden = null;
    _setLayout(_undo.removeLast(), record: false);
  }

  void _redoStep() {
    if (_redo.isEmpty) return;
    AppHaptics.tap();
    _undo.add(_layout);
    _hidden = null;
    _setLayout(_redo.removeLast(), record: false);
  }

  /// Undo and Redo, side by side in one pill (between Home settings and Done).
  Widget _undoRedo() {
    Widget button(IconData icon, String label, bool on, VoidCallback onTap) => Semantics(
      key: ValueKey('home-${label.toLowerCase()}'),
      button: true,
      enabled: on,
      label: label,
      excludeSemantics: true,
      child: SpringPress(
        haptic: HapticKind.none,
        onTap: on ? onTap : null,
        child: SizedBox(
          width: 48,
          height: 44,
          child: Center(
            child: AnimatedOpacity(
              opacity: on ? 1 : 0.3,
              duration: const Duration(milliseconds: 160),
              curve: AppMotion.easeOut,
              child: Icon(icon, size: 22, color: AppColors.dark),
            ),
          ),
        ),
      ),
    );
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 2),
      decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(22), boxShadow: AppShadows.soft),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          button(Icons.undo_rounded, 'Undo', _undo.isNotEmpty, _undoStep),
          Container(width: 1, height: 20, color: KitColors.track),
          button(Icons.redo_rounded, 'Redo', _redo.isNotEmpty, _redoStep),
        ],
      ),
    );
  }

  void _setItems(List<HomeItem> items) => _setLayout(_layout.copyWith(items: items, setUp: true));

  void _move(int i, int by) {
    final to = i + by;
    if (to < 0 || to >= _layout.items.length) return;
    AppHaptics.land();
    _moveTo(i, to);
  }

  /// A tile or card dropped somewhere else on the board (or moved by a screen reader).
  void _moveTo(int from, int to) {
    if (from == to) return;
    final list = [..._layout.items];
    list.insert(to, list.removeAt(from));
    _setItems(list);
  }

  /// [size]: 0 small / short, 1 wide / full, 2 large (tiles).
  void _resize(int i, int size) {
    final it = _layout.items[i];
    if (it.size == size) return;
    _setItems([..._layout.items]..[i] = it.sized(size));
  }

  /// What was just hidden, so it can come back.
  ({HomeItem item, int at})? _hidden;
  Timer? _undoTimer;

  void _hide(int i) {
    AppHaptics.tap();
    _hidden = (item: _layout.items[i], at: i);
    _undoTimer?.cancel();
    _undoTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _hidden = null);
    });
    _setItems([..._layout.items]..removeAt(i));
  }

  void _undoHide() {
    final h = _hidden;
    if (h == null) return;
    AppHaptics.tap();
    _undoTimer?.cancel();
    _hidden = null;
    final list = [..._layout.items];
    if (list.any((it) => it.id == h.item.id)) return setState(() {});
    final at = h.at.clamp(0, list.length);
    list.insert(at, h.item);
    _setItems(list);
  }

  static List<HomeSize> _sizesOf(HomeItem it) => [
    for (var k = 0; k <= it.maxSize; k++) (name: HomeItem.sizeName(it.isTile, k), what: HomeItem.sizeWhat(it.isTile, k)),
  ];

  static const List<HomeSize> _topSizes = [
    (name: 'Simple', what: 'Just the main number'),
    (name: 'Detailed', what: 'With the bar and more'),
  ];

  Future<void> _moreCard(int i, DashboardData d, HomeLensData l) async {
    final it = _layout.items[i];
    final res = await showCardEditor(context, config: it.block!, preview: (c) => _previewCard(d, l, c));
    if (res == null || !mounted) return;
    if (res.remove) return _hide(i);
    _setItems([..._layout.items]..[i] = HomeItem.block(res.config!, big: it.big));
  }

  Future<void> _openGallery(DashboardData d, HomeLensData l, HomeStats s) async {
    final v = await showTileGallery(context, layout: _layout, preview: (it) => _item(d, l, s, it, preview: true));
    if (v == null || !mounted) return;
    _setLayout(v.copyWith(setUp: true));
  }

  Future<void> _openSetup(DashboardData d, HomeLensData l, HomeStats s) async {
    final v = await showHomeSetup(
      context,
      current: _layout,
      mainPreview: (layout) => _lensFor(l, layout),
      itemPreview: (it) => _item(d, l, s, it, preview: true),
    );
    if (v == null || !mounted) return;
    _setLayout(v);
    AppToast.success(context, 'Home is set up. Hold any tile to move it or change its size.');
  }

  Future<void> _openMain(HomeLensData l) async {
    final v = await showMainPicker(context, layout: _layout, preview: (layout) => _lensFor(l, layout));
    if (v == null || !mounted) return;
    _setLayout(v.copyWith(setUp: true));
  }

  Future<void> _editLens(HomeLensData l) async {
    final v = await showTopCardEditor(
      context,
      top: _layout.top,
      lens: _layout.opensOn,
      preview:
          (top, view) => HomeLensCard(
            key: ValueKey('lens-preview-$view-${top.key}'),
            data: l,
            onPickMonth: () {},
            onUsual: (_) {},
            onDoneToday: () {},
            initialLens: view,
            config: top,
          ),
    );
    if (v == null || !mounted) return;
    _setLayout(_layout.copyWith(top: v.top, lens: v.lens, setUp: true));
  }

  Future<void> _editBars(DashboardData d) async {
    final v = await showBarsEditor(
      context,
      bars: _layout.bars,
      preview: (b) => Column(mainAxisSize: MainAxisSize.min, children: [_header(d, b, true), _actions(b)]),
    );
    if (v == null || !mounted) return;
    _setLayout(_layout.copyWith(bars: v, setUp: true));
  }

  /// The main number's Edit: pick a different number, or change how the card looks.
  Future<void> _editMain(HomeLensData l) async {
    final i = await showHomeChoices(
      context,
      icon: Icons.space_dashboard_rounded,
      title: 'Main number',
      about: 'The card at the top of Home.',
      choices: const [
        (icon: Icons.swap_horiz_rounded, label: 'Change the main number', hint: 'Pick what the top card shows'),
        (icon: Icons.tune_rounded, label: 'Card options', hint: 'Month, week or today, and what it shows'),
      ],
    );
    if (!mounted) return;
    if (i == 0) await _openMain(l);
    if (i == 1) await _editLens(l);
  }

  /// The "Home settings" pill while editing.
  Future<void> _homeSettings(DashboardData d, HomeLensData l, HomeStats s) async {
    final i = await showHomeChoices(
      context,
      icon: Icons.settings_rounded,
      title: 'Home settings',
      about: 'Lock Home when it looks right, so it stays as it is.',
      choices: const [
        (icon: Icons.lock_rounded, label: 'Lock Home layout', hint: 'Stops Home from being changed'),
        (icon: Icons.waving_hand_rounded, label: 'Greeting and Add expense', hint: 'Your name, the greeting and the buttons'),
        (icon: Icons.restart_alt_rounded, label: 'Start again with the setup', hint: 'Pick what Home is for, step by step'),
      ],
    );
    if (!mounted) return;
    if (i == 1) return _editBars(d);
    if (i == 0) {
      await HomeLayoutSync.setLocked(true);
      if (!mounted) return;
      _stopEditing();
      AppToast.success(context, 'Home is locked. Unlock it in Settings.');
    }
    if (i == 2) await _openSetup(d, l, s);
  }

  /// Top of Home while editing: Home settings on the left, Done on the right.
  Widget _editHeader(DashboardData d, HomeLensData l, HomeStats s) {
    Widget pill(String label, {required bool dark, required VoidCallback onTap, String? semantics}) =>
        Semantics(
          button: true,
          label: semantics ?? label,
          excludeSemantics: true,
          child: SpringPress(
            haptic: dark ? HapticKind.confirm : HapticKind.tap,
            onTap: onTap,
            child: Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 22),
              decoration: BoxDecoration(
                color: dark ? AppColors.dark : AppColors.card,
                borderRadius: BorderRadius.circular(22),
                boxShadow: dark ? null : AppShadows.soft,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: dark ? AppColors.accent : AppColors.text,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 14),
      child: Column(
        children: [
          Row(
            children: [
              Semantics(
                button: true,
                label: 'Home settings',
                excludeSemantics: true,
                child: SpringPress(
                  onTap: () => _homeSettings(d, l, s),
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(color: AppColors.card, shape: BoxShape.circle, boxShadow: AppShadows.soft),
                    child: const Icon(Icons.settings_rounded, size: 21, color: AppColors.dark),
                  ),
                ),
              ),
              const Spacer(),
              _undoRedo(),
              const Spacer(),
              pill('Done', dark: true, onTap: _stopEditing, semantics: 'Done editing Home'),
            ],
          ),
          const SizedBox(height: 18),
          const Text('Touch and hold to change order.', textAlign: TextAlign.center, style: AppText.rowSub),
        ],
      ),
    );
  }

  Widget? _toolbar() {
    final h = _hidden;
    if (!_editing || _dragging || h == null) return null;
    return HomeUndoBar(text: '${h.item.name} hidden', onUndo: _undoHide);
  }

  Future<void> _handleRefresh() async {
    await SyncService.syncAll();
    await _loadDashboard();
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) return _buildSkeleton();
    if (_data == null) return _buildEmpty();

    final d = _data!;
    final lens = _lensData(d);
    final stats = _stats(d, lens);
    final items = _layout.items;
    final lensCard = HomeLensCard(
      key: ValueKey('lens${_month.year}-${_month.month}-${_layout.opensOn}-${_layout.top.key}'),
      data: lens,
      onPickMonth: _pickMonth,
      onUsual: (i) => _addAgain(_again[i], d.currencySymbol),
      onDoneToday: () => _markDone(lens),
      initialLens: _layout.opensOn,
      config: _layout.top,
    );
    const side = EdgeInsets.symmetric(horizontal: 20);
    final toolbar = _toolbar();
    final inNav = NavScope.isIn(context);
    final bottom = MediaQuery.paddingOf(context).bottom + (inNav ? 88 : 12);

    return Stack(
      children: [
        RefreshIndicator(
          onRefresh: _handleRefresh,
          color: AppColors.dark,
          child: CustomScrollView(
            physics: const EspereScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
            slivers: [
              SliverPadding(
                padding: side,
                sliver: SliverList.list(
                  children: [
                    if (_editing) ...[
                      _editHeader(d, lens, stats),
                      HomeSelectFrame(
                        label: 'the main number',
                        radius: AppRadius.xxxl,
                        sizes: _topSizes,
                        size: _layout.simple ? 0 : 1,
                        onSize: (k) => _setLayout(_layout.withSimple(k == 0).copyWith(setUp: true)),
                        onEdit: () => _editMain(lens),
                        child: lensCard,
                      ),
                      const SizedBox(height: 6),
                      HomeSelectFrame(
                        label: 'the greeting and Add expense',
                        child: _actions(),
                      ),
                    ] else ...[
                      _header(d),
                      GestureDetector(
                        onLongPress: _layout.locked ? null : _startEditing,
                        child: RepaintBoundary(child: lensCard),
                      ),
                      const SizedBox(height: 12),
                      _actions(),
                      if (!_layout.setUp && !_layout.locked) ...[
                        const SizedBox(height: 12),
                        HomeSetupInvite(
                          onSetUp: () => _openSetup(d, lens, stats),
                          onKeep: () => _setLayout(_layout.copyWith(setUp: true)),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
              SliverPadding(
                padding: side,
                sliver: SliverToBoxAdapter(
                  child: HomeBoard(
                    items: items,
                    gap: _editing ? 12 : 10,
                    editing: _editing,
                    onLift: _layout.locked ? null : (_) => _startEditing(),
                    onMove: _layout.locked ? null : _moveTo,
                    onDragging: (on) => setState(() => _dragging = on),
                    liftBuilder: (it, i) => _item(d, lens, stats, it, preview: _editing),
                    builder:
                        (it, i) =>
                            _editing
                                ? HomeSelectFrame(
                                  label: it.name,
                                  handle:
                                      !it.isTile
                                          ? HomeHandle.bottom
                                          : it.size == 0
                                          ? HomeHandle.side
                                          : HomeHandle.corner,
                                  radius: it.isTile ? 22 : AppRadius.xxl,
                                  onRemove: () => _hide(i),
                                  onEdit: it.isTile ? null : () => _moreCard(i, d, lens),
                                  sizes: _sizesOf(it),
                                  size: it.size,
                                  onSize: (k) => _resize(i, k),
                                  actions: {
                                    if (i > 0) const CustomSemanticsAction(label: 'Move up'): () => _move(i, -1),
                                    if (i < items.length - 1)
                                      const CustomSemanticsAction(label: 'Move down'): () => _move(i, 1),
                                  },
                                  child: _item(d, lens, stats, it, preview: true),
                                )
                                // Each tile and card on its own layer: scrolling moves pictures
                                // already drawn, and one that animates repaints only itself.
                                : RepaintBoundary(child: _item(d, lens, stats, it)),
                  ),
                ),
              ),
              SliverPadding(
                padding: side,
                sliver: SliverList.list(
                  children: [
                    if (_editing) ...[
                      const SizedBox(height: 6),
                      Center(
                        child: Semantics(
                          button: true,
                          label: 'Add a tile or card',
                          excludeSemantics: true,
                          child: SpringPress(
                            onTap: () => _openGallery(d, lens, stats),
                            child: const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.add_circle_outline_rounded, size: 22, color: AppColors.text),
                                  SizedBox(width: 8),
                                  Text(
                                    'Add a tile or card',
                                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.text),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 120),
                    ] else if (_layout.locked)
                      Center(
                        child: Semantics(
                          button: true,
                          label: 'Home is locked. Unlock in Settings',
                          excludeSemantics: true,
                          child: SpringPress(
                            onTap: () async {
                              await Navigator.pushNamed(context, '/profile');
                              if (mounted) _reloadLayout();
                            },
                            child: const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.lock_rounded, size: 16, color: AppColors.muted),
                                  SizedBox(width: 6),
                                  Text('Home is locked · Unlock in Settings', style: AppText.rowSub),
                                ],
                              ),
                            ),
                          ),
                        ),
                      )
                    else
                      CustomiseHomeButton(onTap: _startEditing),
                    const NavBottomSpace(),
                  ],
                ),
              ),
            ],
          ),
        ),
        Positioned(
          left: 12,
          right: 12,
          bottom: bottom,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 240),
            switchInCurve: AppMotion.easeOut,
            switchOutCurve: AppMotion.easeOut,
            transitionBuilder:
                (child, a) => FadeTransition(
                  opacity: a,
                  child: SlideTransition(
                    position: Tween(begin: const Offset(0, 0.3), end: Offset.zero).animate(a),
                    child: child,
                  ),
                ),
            child:
                toolbar == null
                    ? const SizedBox.shrink()
                    : KeyedSubtree(key: ValueKey(_hidden?.item.id), child: toolbar),
          ),
        ),
      ],
    );
  }

  Widget _buildSkeleton() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 32),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [_shimmer(96, 12), const SizedBox(height: 8), _shimmer(192, 32)],
              ),
              _shimmer(48, 48, radius: AppRadius.xl),
            ],
          ),
          const SizedBox(height: 16),
          _shimmer(double.infinity, 200, radius: AppRadius.xxxl),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(child: _shimmer(double.infinity, 100, radius: AppRadius.xxl)),
              const SizedBox(width: 12),
              Expanded(child: _shimmer(double.infinity, 100, radius: AppRadius.xxl)),
              const SizedBox(width: 12),
              Expanded(child: _shimmer(double.infinity, 100, radius: AppRadius.xxl)),
            ],
          ),
          const SizedBox(height: 16),
          _shimmer(double.infinity, 220, radius: AppRadius.xxl),
          const SizedBox(height: 16),
          _shimmer(double.infinity, 200, radius: AppRadius.xxl),
          const SizedBox(height: 16),
          ...List.generate(
            3,
            (_) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _shimmer(double.infinity, 72, radius: AppRadius.xxl),
            ),
          ),
        ],
      ),
    );
  }

  Widget _shimmer(double width, double height, {double radius = 8}) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(radius)),
    );
  }

  Widget _buildEmpty() {
    return const Center(child: Text('No data available', style: TextStyle(color: AppColors.muted)));
  }
}

/// A frequent expense offered as a one-tap repeat on Home.
class _Again {
  final String label;
  final double amount;
  final String note;
  final CategoryModel? category;
  final int count;
  const _Again({
    required this.label,
    required this.amount,
    required this.note,
    required this.category,
    required this.count,
  });
}

/// Hero numbers for a month other than this one.
class _MonthView {
  final double spent;
  final double income;
  final double limit;
  final double avgDaily;
  final List<double> bars;
  final List<String> barLabels;
  final int highlight;
  final List<TransactionModel> recent;

  const _MonthView({
    required this.spent,
    required this.income,
    required this.limit,
    required this.avgDaily,
    required this.bars,
    required this.barLabels,
    required this.highlight,
    required this.recent,
  });

  static int _days(DateTime m) => DateTime(m.year, m.month + 1, 0).day;

  static (List<double>, List<String>) _weeks(DateTime m, List<double> daily) {
    final days = _days(m);
    final values = <double>[];
    final labels = <String>[];
    for (var start = 1; start <= days; start += 7) {
      final end = math.min(start + 6, days);
      var sum = 0.0;
      for (var d = start; d <= end; d++) {
        sum += daily[d - 1];
      }
      values.add(sum);
      labels.add('$start–$end');
    }
    return (values, labels);
  }

  static int _maxIndex(List<double> v) {
    var best = -1;
    var max = 0.0;
    for (var i = 0; i < v.length; i++) {
      if (v[i] > max) {
        max = v[i];
        best = i;
      }
    }
    return best;
  }

  /// From the transactions saved on this phone.
  factory _MonthView.fromTransactions(DateTime month, List<TransactionModel> txns) {
    final daily = List<double>.filled(_days(month), 0);
    var spent = 0.0, income = 0.0;
    for (final t in txns) {
      final v = double.tryParse(t.amount) ?? 0;
      if (t.isIncome) {
        income += v;
      } else {
        spent += v;
        daily[t.date.toLocal().day - 1] += v;
      }
    }
    final (bars, labels) = _weeks(month, daily);
    return _MonthView(
      spent: spent,
      income: income,
      limit: 0,
      avgDaily: spent / _days(month),
      bars: bars,
      barLabels: labels,
      highlight: _maxIndex(bars),
      recent: txns.take(5).toList(),
    );
  }

  /// From `/api/dashboard/?month=`, falling back to [local] for what the server leaves out.
  factory _MonthView.fromServer(DateTime month, DashboardData d, _MonthView local) {
    final spent = double.tryParse(d.monthlyExpenses.replaceAll(',', '')) ?? local.spent;
    final bars = d.weekValues.isNotEmpty ? d.weekValues : local.bars;
    return _MonthView(
      spent: spent,
      income: double.tryParse(d.monthlyIncome.replaceAll(',', '')) ?? local.income,
      limit: d.monthlyBudgetLimit,
      avgDaily: d.avgDaily ?? spent / _days(month),
      bars: bars,
      barLabels: d.weekLabels.length == bars.length ? d.weekLabels : local.barLabels,
      highlight: _maxIndex(bars),
      recent: d.recentTransactions.isNotEmpty ? d.recentTransactions : local.recent,
    );
  }
}
