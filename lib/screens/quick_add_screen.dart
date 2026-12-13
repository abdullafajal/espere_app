/// Quick add: type the amount on the keypad, tap a category, done.
///
/// Tapping a category saves at once (no separate Save button) and shows "Added · Undo".
/// Time, payment method and note have sensible defaults (now, the last method used, empty)
/// and can be changed with the chips under the amount. "Scan" reads a receipt screenshot;
/// "New" opens Categories.
///
/// The same screen edits a transaction ([QuickAddScreen.edit]) and checks what was read
/// from a receipt ([QuickAddScreen.prefilled]): then tapping a category only selects it,
/// and the lime Save button stores the change.
library;

import 'dart:async';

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
import '../utils/pickers.dart';
import '../theme/motion.dart';
import '../utils/app_toast.dart';
import '../utils/icon_mapper.dart';
import '../services/budget_service.dart';
import '../widgets/keep_more_cards.dart';
import '../widgets/category_carousel.dart';

class QuickAddScreen extends StatefulWidget {
  /// 'expense' (default) or 'income'.
  final String type;

  /// Transaction being edited (by id; looked up in the cache).
  final int? editId;

  /// Values read from a receipt, to check and save.
  final TransactionPrefill? prefill;

  const QuickAddScreen({super.key, this.type = 'expense', this.editId, this.prefill});

  /// Opens Quick add full screen. Resolves to true when something was added.
  static Future<bool> open(BuildContext context, {String type = 'expense'}) async {
    final added = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => QuickAddScreen(type: type), fullscreenDialog: true),
    );
    return added == true;
  }

  /// Opens the transaction [id] for editing. Resolves to true when it was saved or deleted.
  static Future<bool> edit(BuildContext context, int id) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => QuickAddScreen(editId: id), fullscreenDialog: true),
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

class _QuickAddScreenState extends State<QuickAddScreen> {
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

  /// Where this expense is being added ("Save where I spend"), shown as a banner under the
  /// chips. [_placeTouched]: the person took it off (or an edit changed it).
  PlaceFix? _place;
  /// The place's name is still being looked up.
  bool _naming = false;
  bool _placeTouched = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _savedTimer?.cancel();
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
    setState(() {
      _method = prefs.getString(_kMethod) ?? 'upi';
      final p = widget.prefill;
      if (old != null) {
        _old = old;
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
    if (old == null) _findPlace();
    final budgets = await BudgetService.byCategory();
    if (mounted) setState(() => _budgets = budgets);
  }

  /// Reads where the phone is, when "Save where I spend" is on (nothing otherwise).
  Future<void> _findPlace() async {
    // The spot first (GPS works without internet), so the banner shows at once; its name
    // follows when the phone's geocoder answers. Saved before that, the entry is named later
    // (Places.fillNames).
    final p = await Places.locate();
    if (!mounted || _placeTouched || p == null) return;
    setState(() {
      _place = p;
      _naming = p.name.isEmpty;
    });
    if (p.name.isNotEmpty) return;
    final name = await Places.nameOf(p.latitude, p.longitude);
    if (!mounted) return;
    setState(() {
      _naming = false;
      if (!_placeTouched && identical(_place, p) && name.isNotEmpty) _place = p.named(name);
    });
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
              : _placeTouched
              ? (_place?.toJson() ?? PlaceFix.none)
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
      AppToast.success(context, _old != null ? 'Saved' : 'Added');
      Navigator.of(context).pop(true);
    } finally {
      _busy = false;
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
  }

  /// Date, then time (the two standard pickers).
  Future<void> _pickDate() async {
    final now = DateTime.now();
    final base = _date ?? now;
    final day = await showDatePicker(
      context: context,
      builder: pickerBuilder,
      initialDate: base,
      firstDate: DateTime(now.year - 5),
      lastDate: now,
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      builder: pickerBuilder,
      initialTime: TimeOfDay.fromDateTime(base),
    );
    if (!mounted) return;
    final t = time ?? TimeOfDay.fromDateTime(base);
    setState(() => _date = DateTime(day.year, day.month, day.day, t.hour, t.minute));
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

  Future<void> _editNote() async {
    final controller = TextEditingController(text: _note);
    final note = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Note'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'e.g. Lunch with team'),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, controller.text), child: const Text('Done')),
        ],
      ),
    );
    if (note != null && mounted) setState(() => _note = note);
  }

  Future<void> _scan() async {
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (picked == null || !mounted) return;
    final scan = await ReceiptService.recognize(picked.path);
    if (!mounted) return;
    if (scan == null) {
      AppToast.error(context, 'Could not read text from this image.');
      return;
    }
    await ReceiptService.openForm(context, scan: scan);
  }

  Future<void> _newCategory() async {
    await Navigator.of(context).pushNamed('/categories');
    final cats = await TransactionStore.categoriesByUse(_type);
    if (mounted) setState(() => _categories = cats);
  }

  void _close() => Navigator.of(context).pop(_formMode ? false : _addedAny);

  // ─── UI ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: AppColors.dark,
          body: Stack(
            children: [
              Column(
                children: [
                  SafeArea(bottom: false, child: _top()),
                  Expanded(child: _sheet()),
                ],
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
        child: SpringPress(
          onTap: onTap,
          child: Container(
            width: 44,
            height: 44,
            decoration: const BoxDecoration(color: AppColors.darkCard, shape: BoxShape.circle),
            child: Icon(icon, size: 22, color: Colors.white),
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
          duration: const Duration(milliseconds: 180),
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? AppColors.accent : Colors.transparent,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Text(
            label,
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: on ? AppColors.dark : AppColors.darkMuted),
          ),
        ),
      ),
    );
  }

  Widget _chip(IconData icon, String label, VoidCallback onTap) => SpringPress(
        onTap: onTap,
        child: Container(
          height: 36,
          padding: const EdgeInsets.only(left: 10, right: 12),
          decoration: BoxDecoration(color: AppColors.darkCard, borderRadius: BorderRadius.circular(18)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 17, color: Colors.white),
              const SizedBox(width: 5),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 110),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      );

  Widget _top() {
    final method = _methods.firstWhere((m) => m.$1 == _method, orElse: () => _methods.first);
    final dateLabel = _date == null
        ? 'Now'
        : (DateUtils.isSameDay(_date, DateTime.now())
            ? DateFormat('h:mm a').format(_date!)
            : DateFormat('d MMM, h:mm a').format(_date!));
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 20),
      child: Column(
        children: [
          Row(
            children: [
              _circle(Icons.close_rounded, 'Close', _close),
              const Spacer(),
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(color: AppColors.darkCard, borderRadius: BorderRadius.circular(22)),
                child: Row(children: [_typeButton('expense', 'Expense'), _typeButton('income', 'Income')]),
              ),
              const Spacer(),
              if (_isEdit)
                _circle(Icons.delete_outline_rounded, 'Delete', _delete)
              else if (_formMode)
                const SizedBox(width: 44)
              else
                _circle(Icons.document_scanner_rounded, 'Scan receipt', _scan),
            ],
          ),
          const SizedBox(height: 18),
          Semantics(
            liveRegion: true,
            label: 'Amount $_symbol$_amountLabel',
            excludeSemantics: true,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Text(_symbol, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700, color: AppColors.darkFaint)),
                  const SizedBox(width: 6),
                  Text(
                    _amountLabel,
                    style: TextStyle(
                      fontSize: 56,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -2,
                      height: 1.05,
                      color: _amount.isEmpty ? const Color(0xFF5E635A) : Colors.white,
                    ),
                  ),
                  const SizedBox(width: 4),
                  const _Cursor(),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _formMode
                ? (_isEdit ? 'Change anything, then Save' : 'Check the details, then Save')
                : (_hasAmount ? 'Swipe to change the category, then Add' : 'Type the amount'),
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: _hasAmount ? AppColors.accent : AppColors.darkFaint,
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              _chip(Icons.schedule_rounded, dateLabel, _pickDate),
              _chip(method.$3, method.$2, _pickMethod),
              _chip(Icons.edit_note_rounded, _note.trim().isEmpty ? 'Note' : _note.trim(), _editNote),
            ],
          ),
          _placeBanner(),
        ],
      ),
    );
  }

  /// "📍 Cyber Hub, Gurugram  ✕" under the chips: the place this expense will be saved
  /// with. ✕ leaves it out. Nothing shows when "Save where I spend" is off.
  Widget _placeBanner() {
    final p = _type == 'expense' ? _place : null;
    return AnimatedSize(
      duration: const Duration(milliseconds: 220),
      curve: AppMotion.easeOut,
      alignment: Alignment.topCenter,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        switchInCurve: AppMotion.easeOut,
        switchOutCurve: AppMotion.easeOut,
        transitionBuilder: (child, a) => FadeTransition(
          opacity: a,
          child: ScaleTransition(scale: Tween(begin: 0.95, end: 1.0).animate(a), child: child),
        ),
        child: p == null
            ? const SizedBox(key: ValueKey('no-place'), width: double.infinity)
            : Padding(
                key: const ValueKey('place'),
                padding: const EdgeInsets.only(top: 10),
                child: Semantics(
                  label: 'Saved at ${p.name}',
                  child: Container(
                    height: 38,
                    padding: const EdgeInsets.only(left: 12, right: 5),
                    decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(19)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.place_rounded, size: 17, color: AppColors.dark),
                        const SizedBox(width: 5),
                        Semantics(
                          button: true,
                          hint: 'Change the place',
                          child: SpringPress(
                            haptic: HapticKind.none,
                            onTap: _editPlace,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 230),
                              child: Text(
                                p.name.isEmpty
                                    ? (_naming ? 'Finding the name…' : 'Pinned place')
                                    : p.approximate
                                        ? 'Near ${p.name}'
                                        : p.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.dark),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Semantics(
                          button: true,
                          label: "Don't save the place",
                          excludeSemantics: true,
                          child: SpringPress(
                            haptic: HapticKind.none,
                            onTap: _removePlace,
                            child: Container(
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                color: AppColors.dark.withValues(alpha: 0.12),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.close_rounded, size: 16, color: AppColors.dark),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _sheet() {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xxxl)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 12, 22, 2),
            child: Row(
              children: [
                Expanded(
                  child: const Text('Category', style: AppText.section),
                ),
                Text(
                  _categories.isEmpty ? '' : '${_carouselIndex + 1} of ${_categories.length}',
                  style: AppText.rowSub,
                ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
                // Shrinks on very short screens instead of overflowing.
                // The carousel fits its cards to the room it gets; it only shrinks as a
                // whole on very short screens.
                : LayoutBuilder(
                    builder: (context, box) => Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: SizedBox(
                          width: MediaQuery.sizeOf(context).width,
                          child: CategoryCarousel(
                            items: _carouselItems,
                            index: _carouselIndex,
                            onChanged: _pickIndex,
                            onNew: _newCategory,
                            maxHeight: box.maxHeight,
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
          _budgetNote(),
          _saveBar(),
          _keypad(),
        ],
      ),
    );
  }

  /// The carousel's cards: the categories (most used first) with their budget left,
  /// then "New". With no categories yet, "Other".
  List<CarouselCategory> get _carouselItems => [
        if (_categories.isEmpty) const CarouselCategory(label: 'Other', icon: Icons.more_horiz_rounded),
        for (final c in _categories)
          CarouselCategory(
            label: c.name,
            icon: IconMapper.map(c.icon),
            note: _budgetLine(c.id),
            used: _type != 'expense' || _budgets[c.id] == null || _budgets[c.id]!.limit <= 0
                ? null
                : _budgets[c.id]!.fraction,
          ),
        const CarouselCategory(label: 'New', icon: Icons.add_rounded, isNew: true),
      ];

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
    if (i >= _categories.length) return; // "New" (or "Other") card
    setState(() => _categoryId = _categories[i].id);
  }

  String _moneyShort(double v) =>
      '$_symbol${NumberFormat.decimalPatternDigits(locale: 'en_IN', decimalDigits: 0).format(v.round())}';

  /// Above the Add button: how full the picked category's budget gets with this entry,
  /// once that reaches 80%.
  Widget _budgetNote() {
    final after = _after(_categoryId);
    if (after == null || after.fraction < 0.8 || !_hasAmount) return const SizedBox.shrink();
    final over = after.spent > after.limit;
    final text = over
        ? 'After this, ${after.name} will be ${_moneyShort(after.spent - after.limit)} over budget'
        : 'After this, ${after.name} will be ${after.percent}% used · ${_moneyShort(after.left)} left';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(color: AppColors.dark, borderRadius: BorderRadius.circular(14)),
        child: Row(
          children: [
            Icon(Icons.warning_amber_rounded, size: 18, color: AppColors.accent),
            const SizedBox(width: 8),
            Expanded(
              child: Text(text,
                  maxLines: 2, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _saveBar() {
    final cat = _categories.where((c) => c.id == _categoryId).firstOrNull;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: SizedBox(
        width: double.infinity,
        height: 54,
        child: FilledButton(
          onPressed: _commit,
          child: Text(
            '${_isEdit ? 'Save' : 'Add'} ${_type == 'income' ? '+' : '−'}$_symbol$_amountLabel'
            '${cat != null ? ' · ${cat.name}' : ''}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }

  Widget _keypad() {
    const keys = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '.', '0', 'back'];
    return Container(
      color: AppColors.background,
      padding: EdgeInsets.fromLTRB(12, 10, 12, 10 + MediaQuery.of(context).padding.bottom),
      child: GridView.count(
        crossAxisCount: 3,
        shrinkWrap: true,
        // Without this the grid adds the status-bar and gesture-bar insets again, which
        // left a large gap between the Save button and the keys.
        padding: EdgeInsets.zero,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 2.55,
        children: [
          for (final k in keys)
            Semantics(
              button: true,
              label: k == 'back' ? 'Delete digit' : k,
              excludeSemantics: true,
              child: SpringPress(
                haptic: HapticKind.none, // _press gives the key tick
                scale: 0.92,
                onTap: () => _press(k),
                onLongPress: k == 'back' ? () => setState(() => _amount = '') : null,
                child: Container(
                  decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(16)),
                  alignment: Alignment.center,
                  child: k == 'back'
                      ? const Icon(Icons.backspace_outlined, size: 24, color: AppColors.dark)
                      : Text(k, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600, color: AppColors.dark)),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _savedBanner(_Saved s) {
    return Positioned(
      left: 16,
      right: 16,
      top: MediaQuery.of(context).padding.top + 236,
      child: Semantics(
        liveRegion: true,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
          decoration: BoxDecoration(
            color: AppColors.accent,
            borderRadius: BorderRadius.circular(AppRadius.xl),
            boxShadow: AppShadows.elevated,
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: const BoxDecoration(color: AppColors.dark, shape: BoxShape.circle),
                child: Icon(Icons.check_rounded, size: 20, color: AppColors.accent),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  s.text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.dark),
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
                  decoration: BoxDecoration(color: AppColors.dark, borderRadius: BorderRadius.circular(18)),
                  child: const Text('Undo', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white)),
                ),
              ),
            ],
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

/// Blinking lime caret next to the amount.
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
        height: 46,
        decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(2)),
      ),
    );
  }
}
