/// Quick add, drawn as a live receipt: the amount prints on a paper slip as it is typed,
/// with the category, when (a sheet with a day strip and scroll wheels), how it was paid,
/// the place and a note. Categories scroll in a row of circles under it (most used first),
/// with "Usual ₹…" and +₹50 / +₹100 / +₹500 above the keypad. Save stamps the slip SAVED,
/// tears it off and prints a fresh one for the next entry ("Added · Undo").
/// "Scan" reads a photo or screenshot of a bill and fills the slip in place.
///
/// The same screen edits a transaction ([QuickAddScreen.edit]) and checks what was read
/// from a receipt ([QuickAddScreen.prefilled]): then Save stores the change and closes.
library;

import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/category.dart';
import '../models/transaction.dart';
import '../services/cache_service.dart';
import '../services/places.dart';
import '../services/receipt_service.dart';
import '../services/transaction_store.dart';
import '../theme/app_theme.dart';
import '../theme/motion.dart';
import '../utils/app_toast.dart';
import '../utils/icon_mapper.dart';
import '../services/budget_service.dart';
import '../widgets/keep_more_cards.dart';
import '../widgets/place_picker.dart';
import '../widgets/ui_kit.dart';
import '../services/auto_expense_service.dart';
import '../widgets/auto_entries.dart';
import '../widgets/slip_paint.dart';
import '../widgets/when_sheet.dart';
import '../widgets/added_flight.dart';
import 'package:flutter/rendering.dart';

class QuickAddScreen extends StatefulWidget {
  /// 'expense' (default) or 'income'.
  final String type;

  /// Transaction being edited (by id; looked up in the cache).
  final int? editId;

  /// Values read from a receipt, to check and save.
  final TransactionPrefill? prefill;

  /// After saving an edit the slip flies back onto its row; off where there is no row
  /// (the "Added for you" screen).
  final bool flight;

  const QuickAddScreen({super.key, this.type = 'expense', this.editId, this.prefill, this.flight = true});

  /// Opens Quick add full screen. Resolves to true when something was added.
  static Future<bool> open(BuildContext context, {String type = 'expense'}) async {
    final added = await Navigator.of(context).push<bool>(_QuickAddRoute((_) => QuickAddScreen(type: type)));
    return added == true;
  }

  /// Opens the transaction [id] for editing. Resolves to true when it was saved or deleted.
  static Future<bool> edit(BuildContext context, int id, {bool flight = true}) async {
    final saved = await Navigator.of(context).push<bool>(
      _QuickAddRoute((_) => QuickAddScreen(editId: id, flight: flight)),
    );
    return saved == true;
  }

  /// Opens with values read from a receipt. Resolves to true when it was saved.
  static Future<bool> prefilled(BuildContext context, TransactionPrefill prefill) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => QuickAddScreen(type: prefill.type, prefill: prefill),
        fullscreenDialog: true,
      ),
    );
    return saved == true;
  }

  @override
  State<QuickAddScreen> createState() => _QuickAddScreenState();
}

class _QuickAddScreenState extends State<QuickAddScreen> with TickerProviderStateMixin {
  static const _kMethod = 'quick_add_payment_method';
  static const _methods = [
    ('upi', 'UPI', Icons.account_balance_wallet_rounded),
    ('cash', 'Cash', Icons.payments_rounded),
    ('card', 'Card', Icons.credit_card_rounded),
    ('bank', 'Bank', Icons.account_balance_rounded),
    ('other', 'Other', Icons.more_horiz_rounded),
  ];

  late String _type = widget.type;
  String _amount = '';
  DateTime? _date; // null = now
  String _method = 'upi';
  String _note = '';
  String _symbol = '₹';

  List<CategoryModel> _categories = const [];

  /// This month's category budgets, to show what is left under each category.
  Map<int, BudgetInfo> _budgets = const {};
  bool _loading = true;

  _Saved? _saved;
  Timer? _savedTimer;
  bool _addedAny = false;
  bool _busy = false;

  /// Edit / receipt mode: a category tap selects, Save stores.
  bool get _formMode => widget.editId != null || widget.prefill != null;
  bool get _isEdit => widget.editId != null;
  TransactionModel? _old;
  int? _categoryId;

  /// The person picked the category (it did not just start on the most used one).
  bool _categoryPicked = false;

  /// Editing an entry Espere added by itself that was not checked yet.
  bool _autoAdded = false;

  /// Where this expense is being added ("Save where I spend"), shown as a banner under the
  /// chips. [_placeTouched]: the person took it off (or an edit changed it).
  PlaceFix? _place;
  /// The place's name is still being looked up.
  bool _naming = false;
  bool _placeTouched = false;

  /// "Add current location" or "Change" was tapped: what is found takes the old place's spot.
  bool _placeAsked = false;

  /// Editing: where the phone is now, and whether that has been looked at (or took too long).
  /// "Use current" shows only when the entry's place is somewhere else.
  PlaceFix? _nowAt;
  bool _nowChecked = false;

  bool get _atCurrent {
    final p = _place, now = _nowAt;
    if (p == null || now == null) return false;
    final within = now.approximate ? 2.0 : (now.accuracy ?? 0).clamp(100, 250) / 1000;
    return Places.distanceKm(p.latitude, p.longitude, now.latitude, now.longitude) <= within;
  }

  /// Quietly sees where the phone is (nothing shows, the entry isn't touched). After 1.5 s the
  /// button shows anyway, and goes again if the phone turns out to be at the entry's place.
  Future<void> _checkNow() async {
    Future<void> look() async {
      if (!await Places.canLocate()) return;
      final p = await Places.locate();
      if (mounted && p != null) setState(() => _nowAt = p);
    }

    await Future.any([look(), Future<void>.delayed(const Duration(milliseconds: 1500))]);
    if (mounted) setState(() => _nowChecked = true);
  }

  /// "Save where I spend" is on: an entry without a place offers "Add current location" when edited.
  bool _placesOn = false;


  /// The slip was filled from a bill ("FROM A BILL" on it).
  bool _fromBill = false;
  bool _scanning = false;

  /// SAVED stamp on the slip, then the slip tears off and a fresh one prints.
  bool _stamped = false;
  late final AnimationController _stampC =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 380));
  late final AnimationController _tearC =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 260));
  late final AnimationController _printC =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 340), value: 1);
  late final AnimationController _scanC =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));
  final _strip = ScrollController();
  final _slipKey = GlobalKey();

  /// The place is being looked for ("Finding location…" with a light sweeping the chip), or
  /// could not be found ("Couldn't find the place · Try again").
  bool _locating = false;
  bool _placeFailed = false;
  late final AnimationController _locC =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1300));

  /// The note is typed right on the slip (no dialog). While it is open the keyboard takes the
  /// bottom of the screen and only the slip shows above it.
  bool _noteOpen = false;
  final _noteC = TextEditingController();
  late final FocusNode _noteFocus = FocusNode()..addListener(_noteFocusChanged);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _savedTimer?.cancel();
    _stampC.dispose();
    _tearC.dispose();
    _printC.dispose();
    _scanC.dispose();
    _strip.dispose();
    _locC.dispose();
    _noteC.dispose();
    _noteFocus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final cached = await CacheService.getCachedCategories();
    TransactionModel? old;
    if (_isEdit) {
      old = await TransactionStore.find(widget.editId!);
      if (old != null) _type = old.type;
    }
    final cats = await TransactionStore.categoriesByUse(_type);
    if (!mounted) return;
    if (_isEdit && old == null) {
      AppToast.error(context, 'This transaction is not on this phone yet. Pull to refresh and try again.');
      Navigator.of(context).pop(false);
      return;
    }
    final placesOn = await Places.isOn();
    if (!mounted) return;
    setState(() {
      _placesOn = placesOn;
      _method = prefs.getString(_kMethod) ?? 'upi';
      final p = widget.prefill;
      if (old != null) {
        _old = old;
        _autoAdded = AutoExpenseService.tagged.value.contains(old.id);
        _amount = _trim(double.tryParse(old.amount) ?? 0);
        _date = old.date.toLocal();
        _method = old.paymentMethod;
        _note = old.notes;
        _categoryId = old.category.id == 0 ? null : old.category.id;
        _place = PlaceFix.of(old);
      } else if (p != null) {
        if (p.amount != null) _amount = _trim(p.amount!);
        _date = p.date;
        _method = p.paymentMethod;
        _note = p.notes ?? '';
        _categoryId = p.categoryId;
      }
      _symbol = cached?['currency_symbol'] as String? ?? '₹';
      _categories = cats;
      // A new entry starts on the most used category (the list is sorted by use).
      if (_categoryId == null && cats.isNotEmpty) _categoryId = cats.first.id;
      _loading = false;
    });
    // A payment added by itself a few minutes ago: the phone is still where it was made.
    if (old == null || await AutoExpenseService.wantsPlace(old)) {
      _findPlace();
    } else if (_place != null) {
      _checkNow();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealCategory(animate: false));
    final budgets = await BudgetService.byCategory();
    if (mounted) setState(() => _budgets = budgets);
  }

  /// Reads where the phone is, when "Save where I spend" is on (nothing otherwise).
  Future<void> _findPlace() async {
    // The spot first (GPS works without internet), so the banner shows at once; its name
    // follows when the phone's geocoder answers. Saved before that, the entry is named later
    // (Places.fillNames).
    if (!await Places.canLocate() || !mounted || _placeTouched) return;
    setState(() {
      _locating = true;
      _placeFailed = false;
    });
    _locC.repeat();
    final p = await Places.locate();
    if (!mounted) return;
    if (_placeTouched) {
      setState(() => _locating = false);
      _stopLoader();
      return;
    }
    if (p == null) {
      setState(() {
        _locating = false;
        _placeFailed = true;
      });
      _stopLoader();
      return;
    }
    setState(() {
      _locating = false;
      _place = p;
      _nowAt = p;
      _naming = p.name.isEmpty;
    });
    if (p.name.isEmpty) {
      _locC.repeat();
    } else {
      _stopLoader();
    }
    if (p.name.isNotEmpty) return;
    final name = await Places.nameOf(p.latitude, p.longitude);
    if (!mounted) return;
    setState(() {
      _naming = false;
      if (!_placeTouched && identical(_place, p) && name.isNotEmpty) _place = p.named(name);
    });
    _stopLoader();
  }

  void _stopLoader() {
    if (!_locating && !_naming) _locC.stop();
  }

  /// "Couldn't find the place · Try again".
  void _retryPlace() {
    AppHaptics.tap();
    _placeTouched = false;
    _findPlace();
  }

  /// "Add current location" and "Change" when editing: straight to where the phone is now, no list
  /// (the owner's choice). Nothing found: the place it had stays.
  Future<void> _useHere() async {
    if (_locating) return;
    AppHaptics.tap();
    if (!await Places.canLocate()) {
      final why = await Places.ask();
      if (!mounted) return;
      if (why != null) {
        AppToast.info(context, why == PlaceDenied.off
            ? 'Turn on Location on your phone, then try again.'
            : "Allow location for Espere in your phone's settings, then try again.");
        if (why == PlaceDenied.forever) Places.openSettings();
        return;
      }
    }
    _placeTouched = false;
    _placeAsked = true;
    final had = _place;
    await _findPlace();
    if (!mounted || !_placeFailed || had == null) return;
    setState(() => _placeFailed = false);
    AppToast.info(context, "Couldn't find where you are. The place is not changed.");
  }

  /// Tap on the place's name when editing: rename it, or a place spent at before.
  Future<void> _pickPlace() async {
    AppHaptics.tap();
    final had = _place;
    final p = await showPlacePicker(context, current: had);
    if (p == null || !mounted) return;
    if (p.off) return _removePlace();
    setState(() {
      _place = p.place;
      _placeFailed = false;
      _locating = false;
      _naming = false;
      _placeTouched = true;
    });
    _stopLoader();
  }

  /// Tap on the place: change its name (the phone's geocoder can pick a nearby area), or read
  /// the location again.
  Future<void> _editPlace() async {
    final p = _place;
    if (p == null) return;
    AppHaptics.tap();
    final controller = TextEditingController(text: p.name);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Place'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: controller,
              autofocus: true,
              maxLength: 120,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(hintText: 'e.g. North Ghonda, Delhi', counterText: ''),
              onSubmitted: (v) => Navigator.pop(ctx, v),
            ),
            if (p.accuracy != null && !p.approximate) ...[
              const SizedBox(height: 12),
              Text('Found within about ${p.accuracy!.round()} m. If the name is off, change it here; '
                  'Espere uses your name the next time you spend near this spot.', style: AppText.rowSub),
            ],
            if (p.approximate) ...[
              const SizedBox(height: 12),
              Text(
                'Your phone shares only an approximate location with Espere, so this can be a few km off. '
                'Choose Precise location for Espere in Settings to get the exact place.',
                style: AppText.rowSub,
              ),
            ],
          ],
        ),
        actions: [
          if (p.approximate)
            TextButton(onPressed: () => Navigator.pop(ctx, '\u0000settings'), child: const Text('Settings')),
          TextButton(onPressed: () => Navigator.pop(ctx, '\u0000again'), child: const Text('Find again')),
          TextButton(onPressed: () => Navigator.pop(ctx, controller.text), child: const Text('Done')),
        ],
      ),
    );
    if (result == null || !mounted) return;
    if (result == '\u0000settings') {
      Places.openSettings();
    } else if (result == '\u0000again') {
      final again = await Places.here();
      if (!mounted) return;
      if (again == null) {
        AppToast.info(context, 'Could not find where you are. Check that Location is on.');
      } else {
        setState(() {
          _place = again;
          _placeTouched = true;
        });
      }
    } else if (result.trim().isNotEmpty && result.trim() != p.name) {
      final named = p.named(result.trim());
      setState(() {
        _place = named;
        _placeTouched = true;
      });
      // The next expense here gets this name too.
      Places.remember(named);
    }
  }

  void _removePlace() {
    AppHaptics.tap();
    setState(() {
      _place = null;
      _placeFailed = false;
      _locating = false;
      _placeTouched = true;
    });
  }

  /// How full [categoryId]'s budget would be with this entry (counting an edited entry once).
  /// Null when the category has no budget or this is income.
  BudgetInfo? _after(int? categoryId) {
    if (_type != 'expense' || categoryId == null) return null;
    final b = _budgets[categoryId];
    if (b == null || b.limit <= 0) return null;
    final old = _old;
    var spent = b.spent;
    if (old != null && !old.isIncome && old.category.id == categoryId && old.date.toLocal().month == DateTime.now().month) {
      spent -= double.tryParse(old.amount) ?? 0;
    }
    return BudgetInfo(name: b.name, limit: b.limit, spent: spent + _value);
  }

  Future<void> _setType(String type) async {
    if (type == _type) return;
    AppHaptics.tap();
    setState(() {
      _type = type;
      _categoryId = null;
    });
    final cats = await TransactionStore.categoriesByUse(type);
    if (mounted) {
      setState(() {
        _categories = cats;
        _categoryId = cats.isEmpty ? null : cats.first.id;
      });
      _revealCategory();
    }
  }

  static String _trim(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

  double get _value => double.tryParse(_amount) ?? 0;
  bool get _hasAmount => _value > 0;

  void _press(String key) {
    AppHaptics.press();
    var a = _amount;
    if (key == 'back') {
      if (a.isEmpty) return;
      a = a.substring(0, a.length - 1);
    } else if (key == '.') {
      if (a.contains('.')) return;
      a = a.isEmpty ? '0.' : '$a.';
    } else {
      if (a.contains('.') && a.split('.')[1].length >= 2) return;
      if (a.replaceAll('.', '').length >= 8) return;
      a = (a == '0' ? '' : a) + key;
    }
    setState(() {
      _amount = a;
      if (_saved != null) _dismissSaved();
    });
  }

  String get _amountLabel {
    if (_amount.isEmpty) return '0';
    final parts = _amount.split('.');
    final whole = NumberFormat.decimalPattern('en_IN').format(int.tryParse(parts[0]) ?? 0);
    return parts.length > 1 ? '$whole.${parts[1]}' : whole;
  }

  /// Edit / receipt mode: store the values.
  Future<void> _commit() async {
    if (_busy) return;
    if (!_hasAmount) {
      AppHaptics.warn();
      AppToast.info(context, 'Type the amount first');
      return;
    }
    if (_old == null && _type == 'expense') {
      _busy = true;
      final go = await confirmSpendAfterDone(context, amount: _value, symbol: _symbol, date: _date);
      _busy = false;
      if (!go || !mounted) return;
    }
    _busy = true;
    AppHaptics.confirm();
    final category = _categories.where((c) => c.id == _categoryId).firstOrNull;
    try {
      if (_old != null) {
        await TransactionStore.update(
          old: _old!,
          amount: _value,
          type: _type,
          category: category,
          date: _date ?? DateTime.now(),
          paymentMethod: _method,
          notes: _note.trim(),
          place: _type != 'expense'
              ? (_old!.hasPlace ? PlaceFix.none : null)
              : _placeTouched || _placeAsked
              ? (_place?.toJson() ?? PlaceFix.none)
              : !_old!.hasPlace
              ? _place?.toJson() // found just now
              : null,
        );
      } else {
        await TransactionStore.create(
          amount: _value,
          type: _type,
          category: category,
          date: _date,
          paymentMethod: _method,
          notes: _note.trim(),
          place: _type == 'expense' ? _place : null,
        );
        (await SharedPreferences.getInstance()).setString(_kMethod, _method);
      }
      if (!mounted) return;
      await _stamp(hold: const Duration(milliseconds: 300));
      if (!mounted) return;
      // The slip flies back onto its row (Home / Activity), then the changed words dust in.
      final from = widget.flight ? _slipRect() : null;
      if (from != null) {
        AddedFlight.start(
          context,
          picture: _slipPicture(),
          from: from,
          amount: _value,
          notes: _note.trim(),
          when: _date ?? DateTime.now(),
          editedId: _old?.id,
        );
      }
      final route = ModalRoute.of(context);
      if (route is _QuickAddRoute) route.fadeOut = true;
      Navigator.of(context).pop(true);
    } finally {
      _busy = false;
    }
  }

  /// A new entry: store it, stamp the slip, tear it off and print a fresh one.
  Future<void> _addAndNext() async {
    if (_busy) return;
    if (!_hasAmount) {
      AppHaptics.warn();
      AppToast.info(context, 'Type the amount first');
      return;
    }
    _busy = true;
    final same = await askIfDouble(context, amount: _value, type: _type, when: _date, symbol: _symbol);
    _busy = false;
    if (!mounted || same.cancelled) return;
    if (same.keep != null) return _keepOne(same.keep!);
    if (_type == 'expense') {
      _busy = true;
      final go = await confirmSpendAfterDone(context, amount: _value, symbol: _symbol, date: _date);
      _busy = false;
      if (!go || !mounted) return;
    }
    _busy = true;
    AppHaptics.confirm();
    final category = _categories.where((c) => c.id == _categoryId).firstOrNull;
    try {
      await TransactionStore.create(
        amount: _value,
        type: _type,
        category: category,
        date: _date,
        paymentMethod: _method,
        notes: _note.trim(),
        place: _type == 'expense' ? _place : null,
      );
      (await SharedPreferences.getInstance()).setString(_kMethod, _method);
      _addedAny = true;
      if (!mounted) return;
      await _stamp(hold: const Duration(milliseconds: 300));
      if (!mounted) return;
      // The slip flies to its row on Home (AddedFlight); this screen fades instead of sliding.
      final from = _slipRect();
      if (from != null) {
        AddedFlight.start(
          context,
          picture: _slipPicture(),
          from: from,
          amount: _value,
          notes: _note.trim(),
          when: _date ?? DateTime.now(),
        );
      }
      final route = ModalRoute.of(context);
      if (route is _QuickAddRoute) route.fadeOut = true;
      Navigator.of(context).pop(true);
    } finally {
      _busy = false;
    }
  }

  /// "Same payment, keep one": what was typed here goes onto the entry Espere already added.
  Future<void> _keepOne(TransactionModel entry) async {
    _busy = true;
    AppHaptics.confirm();
    try {
      final note = _note.trim();
      final picked = _categoryPicked ? _categories.where((c) => c.id == _categoryId).firstOrNull : null;
      final category = picked ?? (entry.category.id == 0 ? null : entry.category);
      final place = _type == 'expense' && _place != null && !entry.hasPlace ? _place!.toJson() : null;
      if (note.isNotEmpty || picked != null || place != null) {
        await TransactionStore.update(
          old: entry,
          amount: double.tryParse(entry.amount) ?? _value,
          type: entry.type,
          category: category,
          date: entry.date,
          paymentMethod: entry.paymentMethod,
          notes: note.isNotEmpty ? note : entry.notes,
          place: place,
        );
      }
      await AutoExpenseService.markChecked([entry.id]);
      if (!mounted) return;
      await _stamp(hold: const Duration(milliseconds: 300));
      if (!mounted) return;
      AppToast.success(context, 'Kept as one entry');
      Navigator.of(context).pop(true);
    } finally {
      _busy = false;
    }
  }

  /// SAVED lands on the slip and stays a moment.
  Future<void> _stamp({Duration hold = const Duration(milliseconds: 420)}) async {
    setState(() => _stamped = true);
    await _stampC.forward(from: 0);
    await Future<void>.delayed(hold);
  }

  /// Where the slip is on screen, for the flight to Home.
  Rect? _slipRect() {
    final box = _slipKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  /// A picture of the slip as it is now (with SAVED on it), for the flight.
  ui.Image? _slipPicture() {
    try {
      final b = _slipKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (b == null || b.debugNeedsPaint) return null;
      return b.toImageSync(pixelRatio: MediaQuery.devicePixelRatioOf(context));
    } catch (_) {
      return null;
    }
  }

  Future<void> _delete() async {
    final old = _old;
    if (old == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this entry?'),
        content: Text('${old.isIncome ? '+' : '−'}$_symbol$_amountLabel will be removed.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    AppHaptics.confirm();
    await TransactionStore.remove(old.id);
    if (!mounted) return;
    AppToast.success(context, 'Deleted');
    Navigator.of(context).pop(true);
  }

  void _dismissSaved() {
    _savedTimer?.cancel();
    if (mounted && _saved != null) setState(() => _saved = null);
  }

  Future<void> _undo() async {
    final s = _saved;
    if (s == null) return;
    AppHaptics.confirm();
    _savedTimer?.cancel();
    setState(() {
      _saved = null;
      _amount = s.amount;
    });
    await TransactionStore.remove(s.id);
    if (mounted) AppToast.info(context, 'Taken out. Change it and save again.');
    final budgets = await BudgetService.byCategory();
    if (mounted) setState(() => _budgets = budgets);
  }

  /// The when sheet: a strip of days and scroll wheels for the time.
  Future<void> _pickWhen() async {
    if (_busy) return;
    AppHaptics.tap();
    final pick = await showWhenSheet(context, current: _date, income: _type == 'income');
    if (pick == null || !mounted) return;
    setState(() => _date = pick.date);
  }

  /// Tap on the payment chip: the next way to pay (hold for the full list).
  void _nextMethod() {
    AppHaptics.tap();
    final i = _methods.indexWhere((m) => m.$1 == _method);
    setState(() => _method = _methods[(i + 1) % _methods.length].$1);
  }

  Future<void> _pickMethod() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Paid with', style: AppText.section),
              const SizedBox(height: 8),
              for (final m in _methods)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Container(
                    width: 40,
                    height: 40,
                    decoration: const BoxDecoration(color: AppColors.surface, shape: BoxShape.circle),
                    child: Icon(m.$3, size: 20, color: AppColors.dark),
                  ),
                  title: Text(m.$2, style: AppText.rowTitle),
                  trailing: m.$1 == _method ? const Icon(Icons.check_rounded, color: AppColors.dark) : null,
                  onTap: () => Navigator.pop(ctx, m.$1),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked != null && mounted) setState(() => _method = picked);
  }

  void _openNote() {
    if (_busy) return;
    AppHaptics.tap();
    _noteC.text = _note;
    _noteC.selection = TextSelection.collapsed(offset: _noteC.text.length);
    setState(() {
      _noteOpen = true;
      if (_saved != null) _dismissSaved();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _noteOpen) _noteFocus.requestFocus();
    });
  }

  /// Done, the keyboard's Done, back, or the keyboard closed: keep what was typed.
  void _closeNote() {
    if (!_noteOpen) return;
    setState(() {
      _note = _noteC.text.trim();
      _noteOpen = false;
    });
    if (_noteFocus.hasFocus) _noteFocus.unfocus();
  }

  void _noteFocusChanged() {
    if (!_noteFocus.hasFocus && _noteOpen) _closeNote();
  }

  /// Scan: a photo of a bill or a payment screenshot fills the slip in place.
  Future<void> _scan() async {
    if (_busy || _scanning) return;
    AppHaptics.tap();
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: const BoxDecoration(
          color: AppColors.background,
          borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xxxl)),
        ),
        padding: EdgeInsets.fromLTRB(16, 20, 16, 16 + MediaQuery.of(ctx).padding.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Scan a bill', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            const Text('Espere reads the amount, the shop and the time, and fills them in.', style: AppText.rowSub),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(child: _scanOption(ctx, Icons.photo_camera_rounded, 'Take a photo', 'Of a paper bill', ImageSource.camera)),
                const SizedBox(width: 10),
                Expanded(child: _scanOption(ctx, Icons.image_rounded, 'Pick a picture', 'A screenshot of a payment', ImageSource.gallery)),
              ],
            ),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
    final picked = await ImagePicker().pickImage(source: source, imageQuality: 90, maxWidth: 2400);
    if (picked == null || !mounted) return;
    setState(() => _scanning = true);
    _scanC.repeat();
    try {
      final scan = await ReceiptService.recognize(picked.path);
      if (!mounted) return;
      if (scan == null) {
        AppToast.error(context, 'Could not read text from this picture.');
        return;
      }
      final data = ReceiptService.read(scan: scan);
      if (data.notCompleted) {
        AppToast.error(context, 'This payment failed or is still pending, so nothing was filled in.');
        return;
      }
      if (data.amount != null && await ReceiptService.probablyAdded(data)) {
        if (!mounted) return;
        final go = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Already added?'),
            content: Text('A ${data.type} of $_symbol${_trim(data.amount!)} around this time is already in your '
                'transactions. Fill it in again?'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
              TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Fill in')),
            ],
          ),
        );
        if (go != true) return;
      }
      final prefill = await ReceiptService.prefillFrom(data, sourceText: scan.text);
      if (!mounted) return;
      if (prefill.type != _type) await _setType(prefill.type);
      if (!mounted) return;
      AppHaptics.confirm();
      setState(() {
        if (prefill.amount != null) _amount = _trim(prefill.amount!);
        if (prefill.date != null) _date = prefill.date;
        if ((prefill.notes ?? '').trim().isNotEmpty) _note = prefill.notes!.trim();
        final id = prefill.categoryId;
        if (id != null && _categories.any((c) => c.id == id)) _categoryId = id;
        _fromBill = true;
        if (_saved != null) _dismissSaved();
      });
      _revealCategory();
      AppToast.info(context, prefill.amount == null
          ? 'Could not find the amount. Type it in.'
          : 'Filled from the bill. Check and save.');
    } finally {
      _scanC.stop();
      if (mounted) setState(() => _scanning = false);
    }
  }

  Widget _scanOption(BuildContext ctx, IconData icon, String title, String sub, ImageSource source) => Semantics(
        button: true,
        child: SpringPress(
          onTap: () => Navigator.pop(ctx, source),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(AppRadius.xl)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: AppColors.accent, shape: BoxShape.circle),
                  child: Icon(icon, size: 20, color: AppColors.dark),
                ),
                const SizedBox(height: 12),
                Text(title, style: AppText.rowTitle),
                const SizedBox(height: 2),
                Text(sub, style: AppText.rowSub),
              ],
            ),
          ),
        ),
      );

  Future<void> _newCategory() async {
    await Navigator.of(context).pushNamed('/categories');
    final cats = await TransactionStore.categoriesByUse(_type);
    if (mounted) setState(() => _categories = cats);
  }

  void _close() => Navigator.of(context).pop(_formMode ? false : _addedAny);


  // ─── UI ─────────────────────────────────────────────────────────────────

  static const double _catItem = 64; // a category's width in the strip
  static const double _catGap = 6;

  /// Keys never get shorter than this (at normal text size); a little less on short phones.
  static const double _minKey = 56;
  static const double _minKeyCompact = 50;

  /// A short phone: the slip and the category circles are drawn a little tighter.
  bool _compact = false;

  double _stripHeight(BuildContext context, {required bool compact}) =>
      (compact ? 18.0 : 20.0) + (compact ? 6 : 8) + (compact ? 56 : 64) + MediaQuery.textScalerOf(context).scale(12) * 1.4;

  /// Scrolls the category row so the picked one sits in the middle.
  void _revealCategory({bool animate = true}) {
    if (!_strip.hasClients) return;
    final i = _carouselIndex;
    final view = _strip.position.viewportDimension;
    final target = (16 + i * (_catItem + _catGap) + _catItem / 2 - view / 2)
        .clamp(0.0, _strip.position.maxScrollExtent);
    if (animate) {
      _strip.animateTo(target, duration: const Duration(milliseconds: 300), curve: AppMotion.easeOut);
    } else {
      _strip.jumpTo(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).padding.bottom;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_noteOpen) {
          _closeNote();
        } else {
          _close();
        }
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.dark,
        child: Scaffold(
          backgroundColor: AppColors.background,
          // The keyboard covers the bottom (the keypad); nothing moves. The note it types is at
          // the top of the slip, so it is always above the keyboard.
          resizeToAvoidBottomInset: false,
          body: Stack(
            children: [
              SafeArea(
                bottom: false,
                // Keys stay big (at least [_minKey]). On a shorter phone the slip and the
                // category circles get tighter first; only if that is still not enough does
                // the slip scroll (the categories and keys never squeeze).
                child: LayoutBuilder(
                  builder: (context, box) {
                    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.4);
                    const top = 52.0; // close / type / scan row
                    final where = _showWhere ? 43 : 0; // its own line when editing
                    final fullNeed = top + (285 + where) * scale + 12 + _stripHeight(context, compact: false) + 8 +
                        _minKey * scale * 4 + 18 + 76 + bottom;
                    _compact = box.maxHeight < fullNeed;
                    final keys = (_compact ? _minKeyCompact : _minKey) * scale * 4 + 18;
                    final below = (_compact ? 8.0 : 12.0) + _stripHeight(context, compact: _compact) +
                        (_compact ? 8 : 12) + keys + (_compact ? 52 : 56) + 8 + (_compact ? 8 : 12) + bottom;
                    final room = (box.maxHeight - top - below).clamp(80.0, double.infinity);
                    return Column(
                      children: [
                        _top(),
                        ConstrainedBox(
                          constraints: BoxConstraints(maxHeight: room),
                          child: SingleChildScrollView(
                            physics: const EspereScrollPhysics(),
                            padding: EdgeInsets.fromLTRB(20, _compact ? 8 : 12, 20, 0),
                            child: RepaintBoundary(key: _slipKey, child: _slip()),
                          ),
                        ),
                        SizedBox(height: _compact ? 8 : 12),
                        _categoryStrip(),
                        SizedBox(height: _compact ? 8 : 12),
                        Expanded(child: _keypad()),
                        Padding(
                          padding: EdgeInsets.fromLTRB(16, 8, 16, (_compact ? 8 : 12) + bottom),
                          child: _saveBar(),
                        ),
                      ],
                    );
                  },
                ),
              ),
              if (_saved != null) _savedBanner(_saved!),
            ],
          ),
        ),
      ),
    );
  }

  Widget _circle(IconData icon, String label, VoidCallback onTap) => Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: SpringPress(
          onTap: onTap,
          child: Container(
            width: 44,
            height: 44,
            decoration: const BoxDecoration(color: AppColors.card, shape: BoxShape.circle),
            child: Icon(icon, size: 22, color: AppColors.dark),
          ),
        ),
      );

  Widget _typeButton(String type, String label) {
    final on = _type == type;
    return Semantics(
      selected: on,
      button: true,
      child: SpringPress(
        haptic: HapticKind.none,
        onTap: () => _setType(type),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: AppMotion.easeOut,
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? AppColors.accent : Colors.transparent,
            borderRadius: BorderRadius.circular(17),
          ),
          child: Text(
            label,
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: on ? AppColors.dark : AppColors.muted),
          ),
        ),
      ),
    );
  }

  Widget _top() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
      child: Row(
        children: [
          _circle(Icons.close_rounded, 'Close', _close),
          const Spacer(),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(21)),
            child: Row(children: [_typeButton('expense', 'Expense'), _typeButton('income', 'Income')]),
          ),
          const Spacer(),
          if (_isEdit)
            _circle(Icons.delete_outline_rounded, 'Delete', _delete)
          else
            Semantics(
              button: true,
              label: 'Scan a bill',
              excludeSemantics: true,
              child: SpringPress(
                onTap: _scan,
                child: Container(
                  height: 44,
                  padding: const EdgeInsets.only(left: 12, right: 14),
                  decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(22)),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.document_scanner_rounded, size: 19, color: AppColors.dark),
                      const SizedBox(width: 6),
                      const Text('Scan', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.dark)),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ─── The slip ───────────────────────────────────────────────────────────

  Widget _slip() {
    final tag = _scanning
        ? 'READING THE BILL…'
        : _fromBill
            ? 'FROM A BILL'
            : _isEdit
                ? (_autoAdded ? 'ADDED FOR YOU' : 'EDITING')
                : widget.prefill != null
                    ? 'CHECK AND SAVE'
                    : 'NEW ENTRY';
    final day = DateFormat('EEE d MMM').format(_date ?? DateTime.now()).toUpperCase();
    final paper = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          decoration: const BoxDecoration(
            color: AppColors.dark,
            borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
          ),
          padding: EdgeInsets.fromLTRB(18, _compact ? 10 : 14, 18, _compact ? 4 : 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // The place sits on the slip's top line (where "ESPERE · NEW ENTRY" is otherwise),
              // so the payment and note chips below always fit.
              if (_type == 'expense' && _old == null && (_place != null || _locating || _placeFailed))
                SizedBox(
                  height: 30,
                  child: Row(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 260),
                            switchInCurve: AppMotion.easeOut,
                            switchOutCurve: AppMotion.easeOut,
                            layoutBuilder: (current, previous) =>
                                Stack(alignment: Alignment.centerLeft, children: [...previous, if (current != null) current]),
                            transitionBuilder: (child, a) => FadeTransition(
                              opacity: a,
                              child: SlideTransition(
                                position: Tween(begin: const Offset(0, 0.25), end: Offset.zero).animate(a),
                                child: ScaleTransition(scale: Tween(begin: 0.96, end: 1.0).animate(a), child: child),
                              ),
                            ),
                            child: _locating
                                ? KeyedSubtree(key: const ValueKey('finding'), child: _findingChip('Finding location…'))
                                    : _place == null
                                    ? KeyedSubtree(key: const ValueKey('failed'), child: _failedChip())
                                    : _naming && _place!.name.isEmpty
                                        ? KeyedSubtree(key: const ValueKey('naming'), child: _findingChip('Finding the name…'))
                                        : KeyedSubtree(key: const ValueKey('place'), child: _placeChip(_place!)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(tag == 'NEW ENTRY' ? day : '$tag · $day', style: _slipLabel),
                    ],
                  ),
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: Text('ESPERE · $tag', maxLines: 1, overflow: TextOverflow.ellipsis, style: _slipLabel),
                    ),
                    Text(day, style: _slipLabel),
                  ],
                ),
              SizedBox(height: _compact ? 4 : 8),
              _amountLine(),
              const SizedBox(height: 8),
              const SizedBox(height: 2, child: CustomPaint(painter: SlipDots())),
              _categoryLine(),
              Container(height: 1, color: AppColors.darkCard),
              _whenLine(),
              if (_showWhere) ...[
                Container(height: 1, color: AppColors.darkCard),
                _whereLine(),
              ],
              const SizedBox(height: 4),
              _chips(),
            ],
          ),
        ),
        const SizedBox(height: 12, width: double.infinity, child: CustomPaint(painter: SlipEdge())),
      ],
    );
    return AnimatedBuilder(
      animation: Listenable.merge([_tearC, _printC]),
      builder: (context, child) {
        final tear = AppMotion.easeOut.transform(_tearC.value);
        final print = AppMotion.easeOut.transform(_printC.value);
        return Transform.translate(
          offset: Offset(0, -60 * tear - 18 * (1 - print)),
          child: Transform.rotate(
            angle: -0.05 * tear,
            child: Transform.scale(
              scale: 0.97 + 0.03 * print,
              child: FadeTransition(opacity: AlwaysStoppedAnimation((1 - tear) * print), child: child),
            ),
          ),
        );
      },
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          paper,
          if (_scanning) Positioned.fill(bottom: 12, child: _scanLine()),
          if (_stamped)
            Positioned(
              right: 16,
              top: 40,
              child: SlipStamp('SAVED', animation: _stampC),
            ),
        ],
      ),
    );
  }

  static const _slipLabel = TextStyle(
    fontSize: 10,
    fontWeight: FontWeight.w700,
    letterSpacing: 1.2,
    color: AppColors.darkFaint,
  );

  Widget _scanLine() => IgnorePointer(
        child: AnimatedBuilder(
          animation: _scanC,
          builder: (context, _) {
            final t = _scanC.value;
            final y = t < 0.5 ? t * 2 : (1 - t) * 2;
            return Align(
              alignment: Alignment(0, -0.9 + 1.8 * AppMotion.easeInOut.transform(y)),
              child: Container(
                height: 3,
                margin: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: AppColors.accent,
                  borderRadius: BorderRadius.circular(2),
                  boxShadow: [BoxShadow(color: AppColors.accent, blurRadius: 14)],
                ),
              ),
            );
          },
        ),
      );

  Widget _amountLine() {
    final sign = _type == 'income' ? '+' : '−';
    return Semantics(
      liveRegion: true,
      label: 'Amount $sign$_symbol$_amountLabel',
      excludeSemantics: true,
      child: SizedBox(
        height: _compact ? 50 : 66,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text('$sign$_symbol',
                  style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700, color: AppColors.darkFaint)),
              const SizedBox(width: 4),
              Text(
                _amountLabel,
                style: TextStyle(
                  fontSize: _compact ? 46 : 60,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -2.4,
                  height: 1.05,
                  color: _amount.isEmpty ? AppColors.darkCardRaised : Colors.white,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 4),
              const _Cursor(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _slipIcon(IconData icon) => Container(
        width: 28,
        height: 28,
        decoration: const BoxDecoration(color: AppColors.darkCard, shape: BoxShape.circle),
        child: Icon(icon, size: 15, color: Colors.white),
      );

  Widget _categoryLine() {
    final cat = _categories.where((c) => c.id == _categoryId).firstOrNull;
    final line = _type == 'expense' && _categoryId != null ? _budgetLine(_categoryId!) : null;
    final after = _after(_categoryId);
    final over = after != null && after.spent > after.limit;
    return SizedBox(
      height: _compact ? 36 : 42,
      child: Row(
        children: [
          _slipIcon(cat == null ? Icons.more_horiz_rounded : IconMapper.map(cat.icon)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(cat?.name ?? 'Other',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Colors.white)),
          ),
          if (line != null)
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: AppMotion.easeOut,
              padding: EdgeInsets.symmetric(horizontal: over ? 8 : 0, vertical: over ? 4 : 0),
              decoration: BoxDecoration(
                color: over ? AppColors.accent : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                line,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: over ? FontWeight.w800 : FontWeight.w600,
                  color: over ? AppColors.dark : AppColors.darkMuted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _whenLine() => Semantics(
        button: true,
        label: 'When: ${whenLabel(_date)}. Change',
        excludeSemantics: true,
        child: SpringPress(
          haptic: HapticKind.none,
          scale: 0.98,
          onTap: _pickWhen,
          child: Container(
            height: _compact ? 36 : 42,
            color: Colors.transparent,
            child: Row(
              children: [
                _slipIcon(Icons.schedule_rounded),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    whenLabel(_date),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Colors.white, fontFeatures: [FontFeature.tabularFigures()]),
                  ),
                ),
                const Text('Change', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.darkMuted)),
                const Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.darkFaint),
              ],
            ),
          ),
        ),
      );

  /// Editing: where it was spent is a line of its own, like When.
  bool get _showWhere =>
      _old != null && _type == 'expense' && (_place != null || _locating || _placeFailed || _placesOn);

  Widget _whereLine() {
    final looking = _locating || (_naming && (_place?.name.isEmpty ?? false));
    final has = _place != null;
    final full = _place?.name ?? '';
    final cut = full.lastIndexOf(', ');
    // The area on top and the city small under it, so a long name fits beside the buttons.
    final area = cut < 0 ? full : full.substring(0, cut);
    final city = cut < 0 ? '' : full.substring(cut + 2);
    return SizedBox(
      height: _compact ? 36 : 42,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 260),
        switchInCurve: AppMotion.easeOut,
        switchOutCurve: AppMotion.easeOut,
        child: looking
            ? Align(
                key: ValueKey('finding $_locating'),
                alignment: Alignment.centerLeft,
                child: _findingChip(_locating ? 'Finding location…' : 'Finding the name…'),
              )
            : Row(
                key: ValueKey('where $has $_placeFailed'),
                children: [
                  Expanded(
                    child: Semantics(
                      button: true,
                      label: has ? 'Where: ${_place!.name}. Rename' : null,
                      excludeSemantics: has,
                      child: SpringPress(
                        haptic: HapticKind.none,
                        scale: 0.98,
                        onTap: has ? _pickPlace : _useHere,
                        child: Container(
                          color: Colors.transparent,
                          alignment: Alignment.centerLeft,
                          child: Row(
                            children: [
                              _slipIcon(has ? Icons.place_rounded : Icons.my_location_rounded),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      has
                                          ? (full.isEmpty
                                              ? 'Pinned place'
                                              : _place!.approximate
                                                  ? 'Near $area'
                                                  : area)
                                          : _placeFailed
                                              ? 'Not found · Try again'
                                              : 'Add current location',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 14, height: 1.2, fontWeight: FontWeight.w800, color: Colors.white),
                                    ),
                                    if (has && city.isNotEmpty)
                                      Text(
                                        city,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 11, height: 1.25, fontWeight: FontWeight.w600, color: AppColors.darkMuted),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (has) ...[
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      switchInCurve: AppMotion.easeOut,
                      switchOutCurve: AppMotion.easeOut,
                      child: _atCurrent || !(_nowChecked || _placeTouched || _placeAsked)
                          ? const SizedBox.shrink()
                          : Padding(
                              padding: const EdgeInsets.only(left: 8),
                              child: _slipChip(
                                icon: Icons.my_location_rounded,
                                label: 'Use current',
                                semantics: 'Change to where you are now',
                                onTap: _useHere,
                              ),
                            ),
                    ),
                    Semantics(
                      button: true,
                      label: "Don't save the place",
                      excludeSemantics: true,
                      child: SpringPress(
                        haptic: HapticKind.none,
                        onTap: _removePlace,
                        child: Container(
                          color: Colors.transparent,
                          padding: const EdgeInsets.only(left: 6),
                          height: double.infinity,
                          child: Container(
                            width: 28,
                            height: 28,
                            decoration: const BoxDecoration(color: AppColors.darkCard, shape: BoxShape.circle),
                            child: const Icon(Icons.close_rounded, size: 14, color: Colors.white),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
      ),
    );
  }

  Widget _slipChip({
    required IconData? icon,
    required String label,
    required VoidCallback onTap,
    VoidCallback? onLongPress,
    VoidCallback? onRemove,
    String? semantics,
    bool faint = false,
    double maxWidth = 130,
  }) {
    return Semantics(
      button: true,
      label: semantics,
      child: SpringPress(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Container(
          height: 32,
          padding: EdgeInsets.only(left: 10, right: onRemove != null ? 4 : 11),
          decoration: BoxDecoration(color: AppColors.darkCard, borderRadius: BorderRadius.circular(16)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 14, color: faint ? AppColors.darkMuted : Colors.white),
                const SizedBox(width: 5),
              ],
              Flexible(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxWidth),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: faint ? AppColors.darkMuted : Colors.white),
                  ),
                ),
              ),
              if (onRemove != null) ...[
                const SizedBox(width: 4),
                Semantics(
                  button: true,
                  label: "Don't save the place",
                  excludeSemantics: true,
                  child: SpringPress(
                    haptic: HapticKind.none,
                    onTap: onRemove,
                    child: Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(color: AppColors.darkCardRaised, shape: BoxShape.circle),
                      child: const Icon(Icons.close_rounded, size: 14, color: Colors.white),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// The note being typed, in place of the chips: a line on the slip and Done.
  Widget _noteEditor() {
    return Padding(
      padding: EdgeInsets.zero,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: TextField(
              controller: _noteC,
              focusNode: _noteFocus,
              maxLength: 120,
              maxLines: 1,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _closeNote(),
              cursorColor: AppColors.accent,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white),
              decoration: InputDecoration(
                hintText: 'What was it? e.g. Lunch with team',
                hintStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: AppColors.darkFaint),
                counterText: '',
                isDense: true,
                filled: false,
                contentPadding: EdgeInsets.symmetric(vertical: 6),
                border: const UnderlineInputBorder(borderSide: BorderSide(color: AppColors.darkMuted, width: 1.5)),
                enabledBorder: const UnderlineInputBorder(borderSide: BorderSide(color: AppColors.darkMuted, width: 1.5)),
                focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: AppColors.accent, width: 2)),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Semantics(
            button: true,
            label: 'Done with the note',
            excludeSemantics: true,
            child: SpringPress(
              onTap: _closeNote,
              child: Container(
                height: 30,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(15)),
                child: Text('Done', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.dark)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// While the place is looked for: a light sweeps across the chip and a compass turns.
  Widget _findingChip(String label) {
    return Semantics(
      liveRegion: true,
      label: label,
      excludeSemantics: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Container(
          height: 32,
          color: AppColors.darkCard,
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              Positioned.fill(
                child: AnimatedBuilder(
                  animation: _locC,
                  builder: (context, _) => FractionalTranslation(
                    translation: Offset(-1 + 3.5 * AppMotion.easeInOut.transform(_locC.value), 0),
                    child: FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: 0.4,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(colors: [
                            AppColors.accent.withValues(alpha: 0),
                            AppColors.accent.withValues(alpha: 0.45),
                            AppColors.accent.withValues(alpha: 0),
                          ]),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 10, right: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    RotationTransition(
                      turns: _locC,
                      child: const Icon(Icons.explore_rounded, size: 15, color: Colors.white),
                    ),
                    const SizedBox(width: 6),
                    Text(label,
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.darkMuted)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// No place came back (indoors, GPS off): try again, or ✕ to leave it out.
  Widget _failedChip() => _slipChip(
        icon: Icons.location_searching_rounded,
        label: "Couldn't find the place · Try again",
        semantics: "Couldn't find the place. Try again",
        faint: true,
        onTap: _retryPlace,
        onRemove: _removePlace,
        maxWidth: 220,
      );

  /// The place on the slip's top line: pin, name (tap to change), ✕ to leave it out.
  Widget _placeChip(PlaceFix p) => _slipChip(
        icon: Icons.place_rounded,
        label: p.name.isEmpty
            ? (_naming ? 'Finding the name…' : 'Pinned place')
            : p.approximate
                ? 'Near ${p.name}'
                : p.name,
        semantics: 'Saved at ${p.name}. Change the place',
        onTap: _editPlace,
        onRemove: _removePlace,
        maxWidth: 190,
      );

  Widget _chips() {
    if (_noteOpen) return SizedBox(height: 36, child: _noteEditor());
    final method = _methods.firstWhere((m) => m.$1 == _method, orElse: () => _methods.first);
    final note = _note.trim();
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          _slipChip(
            icon: method.$3,
            label: method.$2,
            semantics: 'Paid with ${method.$2}. Tap for the next, hold for all',
            onTap: _nextMethod,
            onLongPress: _pickMethod,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: _slipChip(
              icon: note.isEmpty ? Icons.add_rounded : Icons.edit_note_rounded,
              label: note.isEmpty ? 'Note' : note,
              semantics: note.isEmpty ? 'Add a note' : 'Note: $note. Change it',
              faint: note.isEmpty,
              onTap: _openNote,
              maxWidth: 220,
            ),
          ),
        ],
      ),
    );
  }

  // ─── Under the slip ─────────────────────────────────────────────────────

  /// What the category's budget will say after this entry ("₹2,203 left after this"),
  /// or what is left now while no amount is typed. Null without a budget.
  String? _budgetLine(int id) {
    final b = _budgets[id];
    if (_type != 'expense' || b == null || b.limit <= 0) return null;
    if (!_hasAmount) {
      return b.spent > b.limit ? '${_moneyShort(b.spent - b.limit)} over' : '${_moneyShort(b.left)} left';
    }
    final after = _after(id) ?? b;
    return after.spent > after.limit
        ? '${_moneyShort(after.spent - after.limit)} over after this'
        : '${_moneyShort(after.left)} left after this';
  }

  int get _carouselIndex {
    final i = _categories.indexWhere((c) => c.id == _categoryId);
    return i < 0 ? 0 : i;
  }

  void _pickIndex(int i) {
    if (i >= _categories.length || _busy) return;
    AppHaptics.tap();
    setState(() {
      _categoryId = _categories[i].id;
      _categoryPicked = true;
      if (_saved != null) _dismissSaved();
    });
    _revealCategory();
  }

  String _moneyShort(double v) =>
      '$_symbol${NumberFormat.decimalPatternDigits(locale: 'en_IN', decimalDigits: 0).format(v.round())}';

  /// The categories in a row of circles you scroll sideways (most used first), then "New".
  Widget _categoryStrip() {
    final count = _categories.length;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Row(
            children: [
              const Text('Category', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.dark)),
              const SizedBox(width: 8),
              if (count > 0)
                Text('${_carouselIndex + 1} of $count',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.muted)),
              const Spacer(),
              const Icon(Icons.swipe_rounded, size: 15, color: AppColors.muted),
              const SizedBox(width: 4),
              const Text('Swipe', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.muted)),
            ],
          ),
        ),
        SizedBox(height: _compact ? 6 : 8),
        SizedBox(
          // The circle, then one line of name at the reader's text size.
          height: (_compact ? 56 : 64) + MediaQuery.textScalerOf(context).scale(12) * 1.4,
          child: _loading
              ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
              : ListView.separated(
                  controller: _strip,
                  scrollDirection: Axis.horizontal,
                  physics: const EspereScrollPhysics(),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: count + 1,
                  separatorBuilder: (_, __) => const SizedBox(width: _catGap),
                  itemBuilder: (_, i) => i == count
                      ? _categoryItem(icon: Icons.add_rounded, label: 'New', on: false, onTap: _newCategory)
                      : _categoryItem(
                          icon: IconMapper.map(_categories[i].icon),
                          label: _categories[i].name,
                          on: _categories[i].id == _categoryId,
                          onTap: () => _pickIndex(i),
                        ),
                ),
        ),
      ],
    );
  }

  Widget _categoryItem({required IconData icon, required String label, required bool on, required VoidCallback onTap}) {
    return Semantics(
      button: true,
      selected: on,
      label: label,
      excludeSemantics: true,
      child: SpringPress(
        haptic: HapticKind.none,
        onTap: onTap,
        child: SizedBox(
          width: _catItem,
          child: Column(
            children: [
              SizedBox(
                height: _compact ? 50 : 58,
                child: Center(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 240),
                    curve: AppMotion.easeOut,
                    width: _compact ? (on ? 50 : 42) : (on ? 58 : 48),
                    height: _compact ? (on ? 50 : 42) : (on ? 58 : 48),
                    decoration: BoxDecoration(color: on ? AppColors.accent : AppColors.card, shape: BoxShape.circle),
                    child: Icon(icon, size: _compact ? (on ? 22 : 19) : (on ? 25 : 21), color: AppColors.dark),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: on ? FontWeight.w800 : FontWeight.w600,
                  color: on ? AppColors.dark : AppColors.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _keypad() {
    const rows = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
      ['.', '0', 'back'],
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: [
          for (final row in rows) ...[
            if (row != rows.first) const SizedBox(height: 6),
            Expanded(
              child: Row(
                children: [
                  for (final k in row) ...[
                    if (k != row.first) const SizedBox(width: 6),
                    Expanded(child: _key(k)),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _key(String k) => Semantics(
        button: true,
        label: k == 'back' ? 'Delete digit' : k,
        excludeSemantics: true,
        child: SpringPress(
          haptic: HapticKind.none, // _press gives the key tick
          scale: 0.92,
          onTap: _busy ? null : () => _press(k),
          onLongPress: k == 'back' ? () => setState(() => _amount = '') : null,
          child: Container(
            decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(16)),
            alignment: Alignment.center,
            child: k == 'back'
                ? const Icon(Icons.backspace_outlined, size: 22, color: AppColors.dark)
                : Text(k, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: AppColors.dark)),
          ),
        ),
      );

  Widget _saveBar() {
    final cat = _categories.where((c) => c.id == _categoryId).firstOrNull;
    final ready = _hasAmount || _stamped;
    final label = _stamped
        ? 'Saved'
        : !_hasAmount
            ? 'Type the amount'
            : 'Save ${_type == 'income' ? '+' : '−'}$_symbol$_amountLabel'
                '${cat != null ? ' · ${cat.name}' : ''}';
    return Semantics(
      button: true,
      child: SpringPress(
        haptic: HapticKind.none,
        onTap: _formMode ? _commit : _addAndNext,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: AppMotion.easeOut,
          height: _compact ? 52 : 56,
          width: double.infinity,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: ready ? AppColors.accent : KitColors.track,
            borderRadius: BorderRadius.circular(28),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: ready ? AppColors.dark : AppColors.muted,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
  }

  Widget _savedBanner(_Saved s) {
    return Positioned(
      left: 16,
      right: 16,
      top: MediaQuery.of(context).padding.top + 62,
      child: Semantics(
        liveRegion: true,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 240),
          curve: AppMotion.easeOut,
          builder: (context, t, child) => Transform.translate(
            offset: Offset(0, -8 * (1 - t)),
            child: Transform.scale(scale: 0.95 + 0.05 * t, child: child),
          ),
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
            decoration: BoxDecoration(
              color: AppColors.dark,
              borderRadius: BorderRadius.circular(AppRadius.xl),
              boxShadow: AppShadows.elevated,
            ),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: AppColors.accent, shape: BoxShape.circle),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    s.text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Colors.white),
                  ),
                ),
                const SizedBox(width: 8),
                SpringPress(
                  haptic: HapticKind.none,
                  onTap: _undo,
                  child: Container(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(18)),
                    child: const Text('Undo', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.dark)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Saved {
  final int id;
  final String amount;
  final String text;
  const _Saved({required this.id, required this.amount, required this.text});
}

/// Blinking caret next to the amount.
class _Cursor extends StatefulWidget {
  const _Cursor();

  @override
  State<_Cursor> createState() => _CursorState();
}

class _CursorState extends State<_Cursor> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1000))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _c,
      child: Container(
        width: 3,
        height: 48,
        decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(2)),
      ),
    );
  }
}


/// Quick Add's route: comes in like any full-screen page; after a Save it fades out quickly
/// instead, so the slip's flight to Home is what the eye follows.
class _QuickAddRoute extends MaterialPageRoute<bool> {
  _QuickAddRoute(WidgetBuilder builder) : super(builder: builder, fullscreenDialog: true);

  bool fadeOut = false;

  @override
  Duration get reverseTransitionDuration => fadeOut ? const Duration(milliseconds: 320) : super.reverseTransitionDuration;

  @override
  Widget buildTransitions(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) {
    if (fadeOut && animation.status == AnimationStatus.reverse) {
      return FadeTransition(opacity: CurvedAnimation(parent: animation, curve: AppMotion.easeOut), child: child);
    }
    return super.buildTransitions(context, animation, secondaryAnimation, child);
  }
}
