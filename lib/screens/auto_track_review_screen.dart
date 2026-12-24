/// "Added for you": payments Espere added from notifications, one receipt at a time.
///
/// To check: a stack of ink slips (the same paper as Quick Add). Swipe right or "Looks right"
/// stamps the slip CHECKED and the next one comes forward; swipe left puts it at the back.
/// Edit opens it in Quick Add. Payments Espere was not sure about are here too (NOT ADDED YET),
/// and so are entries that look like one the person also added by hand (Keep one / Keep both).
/// Checked: the last 60 days as one long white receipt. Nothing here leaves the phone except
/// the entries themselves.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:intl/intl.dart';

import '../models/category.dart';
import '../models/transaction.dart';
import '../services/auto_expense_service.dart';
import '../services/cache_service.dart';
import '../services/transaction_store.dart';
import '../theme/app_theme.dart';
import '../theme/motion.dart';
import '../utils/app_toast.dart';
import '../utils/icon_mapper.dart';
import '../widgets/auto_entries.dart';
import '../widgets/category_carousel.dart';
import '../widgets/espere_header.dart';
import '../widgets/slip_paint.dart';
import '../widgets/transaction_tile.dart';
import '../widgets/ui_kit.dart';
import 'quick_add_screen.dart';

class AutoTrackReviewScreen extends StatefulWidget {
  const AutoTrackReviewScreen({super.key});

  @override
  State<AutoTrackReviewScreen> createState() => _AutoTrackReviewScreenState();
}

/// One slip: an entry that was added, or a payment that is not added yet.
class _Slip {
  final AutoEntry? entry;
  final ReviewItem? item;
  const _Slip.added(AutoEntry this.entry) : item = null;
  const _Slip.unsure(ReviewItem this.item) : entry = null;

  String get key => entry != null ? 'e${entry!.txn.id}' : 'r${item!.id}';
  double get amount => entry != null ? double.tryParse(entry!.txn.amount) ?? 0 : item!.txn.amount;
  bool get income => (entry?.txn.type ?? item!.txn.type) == 'income';
  DateTime get when => (entry?.txn.date ?? item!.txn.time).toLocal();
  String get source => entry != null ? (entry!.source ?? '') : item!.txn.sourceApp;
  String get method => entry?.txn.paymentMethod ?? item!.txn.paymentMethod;
  TransactionModel? get twin => entry?.twin ?? item?.twin;
  int? get categoryId => entry != null ? entry!.txn.category.id : item!.txn.categoryId;
  String get name {
    final n = (entry?.txn.notes ?? item!.txn.payee ?? '').trim();
    return n.isNotEmpty ? n : 'Payment';
  }
}

class _AutoTrackReviewScreenState extends State<AutoTrackReviewScreen> with TickerProviderStateMixin {
  int _tab = 0;
  bool _loading = true;
  List<_Slip> _slips = const [];
  List<AutoEntry> _checked = const [];
  Map<int, CategoryModel> _categories = const {};
  String _symbol = '₹';

  /// Categories picked here for payments that are not added yet.
  final Map<String, int> _picked = {};

  /// Checked since the screen opened, for "3 payments, ₹1,208".
  int _done = 0;
  double _doneSum = 0;

  /// A slip is on its way out, or being edited: the list must not change under it.
  bool _busy = false;
  StreamSubscription<void>? _sub;

  late final AnimationController _dx = AnimationController.unbounded(vsync: this);
  late final AnimationController _stamp =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 260));
  String _stampText = 'CHECKED';
  bool _passed = false;
  double _width = 340;

  @override
  void initState() {
    super.initState();
    _sub = AutoExpenseService.changes.listen((_) => _load());
    _load();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _dx.dispose();
    _stamp.dispose();
    super.dispose();
  }

  /// Payments whose place was read when Espere opened, long after paying.
  Set<int> _latePlaces = const {};

  Future<void> _load() async {
    if (_busy) return;
    final cats = await CacheService.getCachedCategories();
    final all = await AutoExpenseService.entries();
    final late = await AutoExpenseService.latePlaces();
    if (!mounted || _busy) return;
    _latePlaces = late;
    final fresh = [
      for (final e in all.toCheck) _Slip.added(e),
      for (final r in all.unsure) _Slip.unsure(r),
    ];
    // Keep the order the person left it in (slips put at the back); new ones come after.
    final order = {for (final (i, s) in _slips.indexed) s.key: i};
    final at = {for (final (i, s) in fresh.indexed) s.key: order[s.key] ?? order.length + i};
    fresh.sort((a, b) => at[a.key]!.compareTo(at[b.key]!));
    setState(() {
      _slips = fresh;
      _checked = all.checked;
      _categories = {
        for (final c in ((cats?['categories'] as List?) ?? const []).whereType<Map>())
          if (c['id'] is int) c['id'] as int: CategoryModel.fromJson(Map<String, dynamic>.from(c)),
      };
      _symbol = (cats?['currency_symbol'] ?? '₹').toString();
      _loading = false;
    });
  }

  CategoryModel? _categoryOf(_Slip s) =>
      _categories[_picked[s.key] ?? s.categoryId] ?? s.entry?.txn.category;

  // ─── What happens to a slip ───────────────────────────────────────────────

  /// Runs [work] while the front slip is stamped (when [stamp] is set) and leaves to the right,
  /// or to the left when it is not kept.
  /// True when it worked.
  Future<bool> _finish(_Slip s, Future<void> Function() work,
      {String? stamp, double velocity = 0, bool count = true}) async {
    if (_busy) return false;
    _busy = true;
    var ok = false;
    try {
      if (stamp != null) {
        AppHaptics.confirm();
        setState(() => _stampText = stamp);
        await _stamp.forward(from: 0);
        await Future<void>.delayed(const Duration(milliseconds: 140));
      } else {
        AppHaptics.press();
      }
      await work();
      ok = true;
      if (!mounted) return ok;
      await _fly(stamp != null ? 1 : -1, velocity);
      if (!mounted) return ok;
      setState(() {
        _slips = _slips.where((x) => x.key != s.key).toList();
        if (count) {
          _done++;
          if (!s.income) _doneSum += s.amount;
        }
        _dx.value = 0;
        _stamp.value = 0;
      });
      AppHaptics.land();
    } catch (_) {
      if (mounted) {
        _dx.value = 0;
        _stamp.value = 0;
        AppToast.error(context, 'That did not work. Try again.');
      }
    } finally {
      _busy = false;
    }
    if (mounted) await _load();
    return ok;
  }

  Future<void> _fly(int dir, [double velocity = 0]) async {
    final target = dir * _width * 1.35;
    final speed = math.max(velocity.abs(), 1500.0);
    final ms = ((target - _dx.value).abs() / speed * 1000).clamp(140, 300).round();
    await _dx.animateTo(target, duration: Duration(milliseconds: ms), curve: Curves.easeOutCubic);
  }

  /// The main button, or a swipe to the right.
  Future<void> _yes(_Slip s, [double velocity = 0]) {
    final item = s.item;
    if (item != null) {
      return _finish(
        s,
        () => AutoExpenseService.confirmReview(item, categoryId: _picked[s.key] ?? item.txn.categoryId),
        stamp: 'ADDED',
        velocity: velocity,
      );
    }
    return _finish(s, () => AutoExpenseService.markChecked([s.entry!.txn.id]), stamp: 'CHECKED', velocity: velocity);
  }

  /// "Not mine": a payment that is not added yet is dropped.
  Future<void> _no(_Slip s) =>
      _finish(s, () => AutoExpenseService.discardReview(s.item!), count: false);

  /// Added by hand as well: keep the person's own entry, take the automatic one out.
  Future<void> _keepOne(_Slip s) async {
    final id = s.entry!.txn.id;
    final ok = await _finish(s, () => TransactionStore.remove(id), count: false);
    if (ok && mounted) AppToast.success(context, 'Kept the one you added');
  }

  /// Swipe left: look at it later.
  Future<void> _later(double velocity) async {
    if (_busy) return;
    _busy = true;
    await _fly(-1, velocity);
    if (!mounted) return;
    setState(() {
      _slips = [..._slips.skip(1), _slips.first];
      _dx.value = 0;
    });
    _busy = false;
  }

  Future<void> _edit(_Slip s) async {
    if (_busy) return;
    _busy = true;
    final id = s.entry!.txn.id;
    final saved = await QuickAddScreen.edit(context, id, flight: false);
    if (!mounted) return;
    if (!saved) {
      _busy = false;
      return _load();
    }
    final txn = await TransactionStore.find(id);
    if (!mounted) return;
    if (txn == null) {
      // Deleted there.
      setState(() => _slips = _slips.where((x) => x.key != s.key).toList());
      _busy = false;
      return _load();
    }
    final changed = _Slip.added(AutoEntry(txn, source: s.entry!.source));
    setState(() => _slips = [for (final x in _slips) x.key == s.key ? changed : x]);
    // Let Quick Add close, so the new words are seen on the slip before the stamp.
    await Future<void>.delayed(const Duration(milliseconds: 520));
    _busy = false;
    if (mounted) await _yes(changed);
  }

  Future<void> _pickCategory(_Slip s) async {
    if (s.entry != null) return _edit(s);
    final list = await TransactionStore.categoriesByUse(s.income ? 'income' : 'expense');
    if (!mounted || list.isEmpty) return;
    final i = await showCategoryList(
      context,
      [for (final c in list) CarouselCategory(label: c.name, icon: IconMapper.map(c.icon))],
      list.indexWhere((c) => c.id == (_picked[s.key] ?? s.categoryId)),
    );
    if (i != null && mounted) setState(() => _picked[s.key] = list[i].id);
  }

  /// Every entry that is already added; ones that look doubled or are not added yet stay.
  List<_Slip> get _plain => _slips.where((s) => s.entry != null && s.twin == null).toList();

  Future<void> _allRight() async {
    if (_busy) return;
    final plain = _plain;
    // A plain slip on top gets the stamp for all of them.
    setState(() => _slips = [...plain, ..._slips.where((s) => !plain.contains(s))]);
    final rest = plain.skip(1).toList();
    await _finish(plain.first, () async {
      await AutoExpenseService.markChecked([for (final s in plain) s.entry!.txn.id]);
      if (!mounted) return;
      setState(() {
        _slips = _slips.where((s) => !rest.contains(s)).toList();
        _done += rest.length;
        _doneSum += rest.where((s) => !s.income).fold(0.0, (a, s) => a + s.amount);
      });
    }, stamp: 'CHECKED');
  }

  void _dragUpdate(DragUpdateDetails d) {
    if (_busy) return;
    _dx.stop();
    // Nothing behind it to look at first: it only gives a little to the left.
    final stuck = _slips.length < 2 && _dx.value + d.delta.dx < 0;
    _dx.value += stuck ? d.delta.dx * 0.25 : d.delta.dx;
    final past = _dx.value.abs() > _width * 0.28;
    if (past != _passed) {
      _passed = past;
      if (past) AppHaptics.tap();
    }
  }

  void _dragEnd(DragEndDetails d) {
    if (_busy) return;
    final v = d.primaryVelocity ?? 0;
    final x = _dx.value;
    _passed = false;
    final far = x.abs() > _width * 0.28 || (v.abs() > 700 && v.sign == x.sign);
    if (far && x > 0) {
      // Doubled: right means keep both, the same as its main button.
      _yes(_slips.first, v);
    } else if (far && _slips.length > 1) {
      _later(v);
    } else {
      _dx.animateWith(SpringSimulation(AppMotion.move, x, 0, v));
    }
  }

  // ─── Checked tab ──────────────────────────────────────────────────────────

  Future<void> _editChecked(TransactionModel t) async {
    await QuickAddScreen.edit(context, t.id, flight: false);
    if (mounted) await _load();
  }

  Future<void> _deleteChecked(TransactionModel t) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this entry?'),
        content: Text('${t.notes.trim().isNotEmpty ? t.notes.trim() : t.category.name} '
            '(${TransactionTile.amountText(t, _symbol)}) will be removed.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    AppHaptics.confirm();
    await TransactionStore.remove(t.id);
    if (mounted) await _load();
  }

  // ─── Drawing ──────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              EspereHeader(title: 'Added for you', onBack: () => Navigator.pop(context)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: SegmentTabs(
                  labels: const ['To check', 'Checked'],
                  icons: const [Icons.bolt_rounded, Icons.done_all_rounded],
                  index: _tab,
                  onChanged: (i) => setState(() => _tab = i),
                ),
              ),
              Expanded(
                child: _loading
                    ? const SizedBox.shrink()
                    : _tab == 1
                        ? _checkedList()
                        : _slips.isEmpty
                            ? _allDone()
                            : _deck(),
              ),
            ],
          ),
        ),
      );

  Widget _deck() {
    final front = _slips.first;
    final item = front.item != null;
    final twin = front.twin != null;
    final plain = _plain.length;
    return ListView(
      padding: EdgeInsets.fromLTRB(20, 54, 20, 20 + MediaQuery.paddingOf(context).bottom),
      children: [
        LayoutBuilder(builder: (context, box) {
          _width = box.maxWidth;
          return GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragUpdate: _dragUpdate,
            onHorizontalDragEnd: _dragEnd,
            child: AnimatedBuilder(
              animation: _dx,
              builder: (context, _) {
                final x = _dx.value;
                final t = (x.abs() / (_width * 0.9)).clamp(0.0, 1.0);
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    for (var k = math.min(2, _slips.length - 1); k >= 1; k--)
                      Positioned.fill(child: _behind(_slips[k], k - t)),
                    Transform.translate(
                      key: ValueKey(front.key),
                      offset: Offset(x, x.abs() * 0.05),
                      child: Transform.rotate(
                        angle: x / (_width * 5),
                        child: RepaintBoundary(child: _paper(front, front: true)),
                      ),
                    ),
                  ],
                );
              },
            ),
          );
        }),
        const SizedBox(height: 22),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.swipe_rounded, size: 17, color: AppColors.muted),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                '${item ? 'Swipe right to add it' : twin ? 'Swipe right to keep both' : 'Swipe right if it’s right'}'
                '${_slips.length > 1 ? ', left for later' : ''}',
                textAlign: TextAlign.center,
                style: AppText.rowSub,
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            if (item)
              _button('Not mine', () => _no(front))
            else if (twin)
              _button('Keep both', () => _yes(front))
            else
              _button('Edit', () => _edit(front)),
            const SizedBox(width: 10),
            Expanded(
              child: item
                  ? _button('Add it', () => _yes(front), main: true)
                  : twin
                      ? _button('Keep one', () => _keepOne(front), main: true)
                      : _button('Looks right', () => _yes(front), main: true),
            ),
          ],
        ),
        if (plain > 1)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: SpringPress(
              haptic: HapticKind.none,
              onTap: _allRight,
              child: Container(
                height: 48,
                alignment: Alignment.center,
                color: Colors.transparent,
                child: Text(plain == _slips.length ? 'All $plain are right' : 'The $plain added ones are right',
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.dark)),
              ),
            ),
          ),
      ],
    );
  }

  Widget _button(String label, VoidCallback onTap, {bool main = false}) => Semantics(
        button: true,
        child: SpringPress(
          haptic: HapticKind.none, // the slip gives it, with the stamp
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 60),
            padding: const EdgeInsets.symmetric(horizontal: 24),
            decoration: BoxDecoration(
              color: main ? AppColors.accent : AppColors.card,
              borderRadius: BorderRadius.circular(30),
              boxShadow: main ? AppShadows.accent : AppShadows.soft,
            ),
            child: Center(
              widthFactor: main ? null : 1,
              heightFactor: 1,
              child: Text(label,
                  style: TextStyle(fontSize: main ? 16 : 15.5, fontWeight: FontWeight.w800, color: AppColors.dark)),
            ),
          ),
        ),
      );

  /// Depth 1 and 2 peek behind the front slip: higher, smaller, washed with the page colour.
  Widget _behind(_Slip s, double depth) {
    final d = depth.clamp(0.0, 2.0);
    final wash = d <= 1 ? 0.74 * d : 0.74 + 0.14 * (d - 1);
    return ExcludeSemantics(
      child: IgnorePointer(
        child: Transform.translate(
          offset: Offset(0, -15 * d),
          child: Transform.scale(
            scale: 1 - 0.06 * d,
            alignment: Alignment.topCenter,
            child: Stack(
              fit: StackFit.expand,
              children: [
                _paper(s),
                ColoredBox(color: AppColors.background.withValues(alpha: wash)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static const _small = TextStyle(
    fontSize: 10,
    fontWeight: FontWeight.w700,
    letterSpacing: 1.2,
    color: AppColors.darkFaint,
  );

  Widget _paper(_Slip s, {bool front = false}) {
    final cat = _categoryOf(s);
    final amount = autoMoney(s.amount, '');
    final twin = s.twin;
    final words = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(s.item != null ? Icons.help_rounded : Icons.bolt_rounded, size: 14, color: AppColors.accent),
            const SizedBox(width: 4),
            Text(s.item != null ? 'NOT ADDED YET' : (twin != null ? 'ADDED TWICE?' : 'ADDED FOR YOU'),
                style: _small.copyWith(color: AppColors.accent)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(s.source.isEmpty ? '' : 'FROM ${s.source.toUpperCase()}',
                  maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.end, style: _small),
            ),
          ],
        ),
        const SizedBox(height: 22),
        Text(s.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppColors.darkMuted)),
        SizedBox(
          height: 80,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              children: [
                Text('${s.income ? '+' : '−'}$_symbol',
                    style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w700, color: AppColors.darkFaint)),
                const SizedBox(width: 2),
                Text(amount,
                    style: const TextStyle(
                        fontSize: 62,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -2,
                        color: Colors.white,
                        fontFeatures: [FontFeature.tabularFigures()])),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        const SizedBox(height: 2, child: CustomPaint(painter: SlipDots())),
        _line(
          cat == null ? Icons.more_horiz_rounded : IconMapper.map(cat.icon),
          cat?.name ?? 'Pick a category',
          'Change',
          onTap: front ? () => _pickCategory(s) : null,
          label: 'Category: ${cat?.name ?? 'none'}. Change',
        ),
        Container(height: 1, color: AppColors.darkCard),
        _line(Icons.schedule_rounded, _when(s.when), switch (s.method) {
          'upi' => 'UPI',
          'card' => 'Card',
          'bank' => 'Bank',
          'cash' => 'Cash',
          _ => '',
        }),
        if ((s.entry?.txn.place ?? '').trim().isNotEmpty) ...[
          Container(height: 1, color: AppColors.darkCard),
          _line(Icons.place_rounded, s.entry!.txn.place.trim(),
              _latePlaces.contains(s.entry!.txn.date.millisecondsSinceEpoch) ? 'Opened here' : ''),
        ],
        if (twin != null) ...[
          Container(height: 1, color: AppColors.darkCard),
          _line(s.item != null ? Icons.done_rounded : Icons.edit_rounded,
              s.item != null ? 'Already added' : 'Also added by hand',
              '${twin.category.name} · ${DateFormat('h:mm a').format(twin.date.toLocal())}'),
        ],
      ],
    );
    const pad = EdgeInsets.fromLTRB(20, 18, 20, 10);
    const shape = BoxDecoration(
      color: AppColors.dark,
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    );
    const edge = SizedBox(height: 12, width: double.infinity, child: CustomPaint(painter: SlipEdge()));
    if (!front) {
      // As tall as the front slip, whatever is written on it.
      return Column(
        children: [
          Expanded(
            child: Container(
              decoration: shape,
              child: SingleChildScrollView(
                physics: const NeverScrollableScrollPhysics(),
                padding: pad,
                child: words,
              ),
            ),
          ),
          edge,
        ],
      );
    }
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(decoration: shape, padding: pad, child: words),
            edge,
          ],
        ),
        Positioned(
          right: 18,
          top: 74,
          child: IgnorePointer(child: SlipStamp(_stampText, animation: _stamp)),
        ),
      ],
    );
  }

  static String _when(DateTime t) {
    final now = DateTime.now();
    final days = DateUtils.dateOnly(now).difference(DateUtils.dateOnly(t)).inDays;
    final day = days == 0
        ? 'Today'
        : days == 1
            ? 'Yesterday'
            : DateFormat('EEE d MMM').format(t);
    return '$day · ${DateFormat('h:mm a').format(t).toLowerCase()}';
  }

  Widget _line(IconData icon, String text, String end, {VoidCallback? onTap, String? label}) {
    final row = Container(
      constraints: const BoxConstraints(minHeight: 54),
      color: Colors.transparent,
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: const BoxDecoration(color: AppColors.darkCard, shape: BoxShape.circle),
            child: Icon(icon, size: 16, color: Colors.white),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: Colors.white)),
          ),
          const SizedBox(width: 8),
          Text(end, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.darkMuted)),
          if (label != null) const Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.darkFaint),
        ],
      ),
    );
    if (onTap == null) return row;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: SpringPress(scale: 0.98, onTap: onTap, child: row),
    );
  }

  Widget _allDone() => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(32, 0, 32, 80),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_done > 0 || _checked.isNotEmpty) ...[
                // Lands once, when the last slip has gone.
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: const Duration(milliseconds: 300),
                  builder: (_, t, __) => SlipStamp('ALL CHECKED', animation: AlwaysStoppedAnimation(t), fontSize: 24),
                ),
                const SizedBox(height: 44),
              ] else ...[
                Container(
                  width: 64,
                  height: 64,
                  decoration: const BoxDecoration(color: AppColors.card, shape: BoxShape.circle),
                  child: const Icon(Icons.bolt_rounded, size: 30, color: AppColors.dark),
                ),
                const SizedBox(height: 18),
              ],
              Text(
                _done > 0
                    ? '$_done payment${_done == 1 ? '' : 's'}${_doneSum > 0 ? ', ${autoMoney(_doneSum, _symbol)}' : ''}'
                    : 'Nothing to check',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.text),
              ),
              const SizedBox(height: 6),
              const Text('New payments show up here by themselves.',
                  textAlign: TextAlign.center, style: AppText.rowSub),
            ],
          ),
        ),
      );

  Widget _checkedList() {
    if (_checked.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.fromLTRB(40, 0, 40, 80),
          child: Text('Payments you have checked show up here for 60 days.',
              textAlign: TextAlign.center, style: AppText.rowSub),
        ),
      );
    }
    final days = <DateTime, List<TransactionModel>>{};
    for (final e in _checked) {
      (days[DateUtils.dateOnly(e.txn.date.toLocal())] ??= []).add(e.txn);
    }
    double spent(Iterable<TransactionModel> t) =>
        t.where((x) => x.isExpense).fold(0.0, (a, x) => a + (double.tryParse(x.amount) ?? 0));
    final total = spent(_checked.map((e) => e.txn));
    final n = _checked.length;
    final keys = days.keys.toList();
    const dots = Padding(
      padding: EdgeInsets.symmetric(horizontal: 18),
      child: SizedBox(
          height: 2, width: double.infinity, child: CustomPaint(painter: SlipDots(color: AppColors.mutedLight))),
    );
    return ListView.builder(
      padding: EdgeInsets.fromLTRB(20, 18, 20, 24 + MediaQuery.paddingOf(context).bottom),
      itemCount: keys.length + 2,
      itemBuilder: (context, i) {
        if (i == 0) {
          return Container(
            padding: const EdgeInsets.fromLTRB(18, 20, 18, 14),
            decoration: const BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Expanded(child: Text('CHECKED BY YOU', style: _small)),
                    Text('LAST 60 DAYS', style: _small),
                  ],
                ),
                const SizedBox(height: 8),
                Text('$n payment${n == 1 ? '' : 's'}${total > 0 ? ', ${autoMoney(total, _symbol)} spent' : ''}',
                    style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: AppColors.text)),
              ],
            ),
          );
        }
        if (i == keys.length + 1) {
          return const SizedBox(
              height: 12, width: double.infinity, child: CustomPaint(painter: SlipEdge(color: AppColors.card)));
        }
        final day = keys[i - 1];
        final list = days[day]!;
        final out = spent(list);
        return ColoredBox(
          color: AppColors.card,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              dots,
              DayHeader(_day(day), total: out > 0 ? '−${autoMoney(out, _symbol)}' : null),
              for (final t in list)
                TransactionTile(
                  key: ValueKey('checked${t.id}'),
                  transaction: t,
                  currencySymbol: _symbol,
                  card: false,
                  timeOnly: true,
                  showActions: true,
                  onTap: () => _editChecked(t),
                  onEdit: () => _editChecked(t),
                  onDelete: () => _deleteChecked(t),
                ),
              const SizedBox(height: 6),
            ],
          ),
        );
      },
    );
  }

  static String _day(DateTime d) {
    final days = DateUtils.dateOnly(DateTime.now()).difference(d).inDays;
    return days == 0
        ? 'Today'
        : days == 1
            ? 'Yesterday'
            : DateFormat('EEE, d MMM').format(d);
  }
}
