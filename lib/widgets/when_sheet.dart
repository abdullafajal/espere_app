/// "When did you spend it?": a sheet with a strip of days you swipe through and three
/// wheels (hour, minutes, am/pm) you scroll, plus one-tap times (Morning, Lunch, Evening,
/// Night) and "Just now". Used by Quick Add's receipt.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../theme/app_theme.dart';
import '../theme/motion.dart';
import '../utils/pickers.dart';
import 'ui_kit.dart';

/// What the sheet gave back: [date] null means "now".
class WhenPick {
  final DateTime? date;
  const WhenPick(this.date);
}

/// Opens the sheet on [current] (null: now). Resolves to null when it was closed without
/// a choice.
Future<WhenPick?> showWhenSheet(BuildContext context, {DateTime? current, bool income = false}) {
  return showModalBottomSheet<WhenPick>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => WhenSheet(current: current, income: income),
  );
}

/// "Now · 1:42 pm", "Yesterday · 8:30 pm", "Fri 18 Dec · 7:00 pm".
String whenLabel(DateTime? date, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final d = date ?? n;
  final time = DateFormat('h:mm a').format(d).toLowerCase();
  if (date == null) return 'Now · $time';
  final day = DateUtils.dateOnly(d);
  final today = DateUtils.dateOnly(n);
  final diff = today.difference(day).inDays;
  final dayText = diff == 0
      ? 'Today'
      : diff == 1
          ? 'Yesterday'
          : d.year == n.year
              ? DateFormat('EEE d MMM').format(d)
              : DateFormat('d MMM yyyy').format(d);
  return '$dayText · $time';
}

class WhenSheet extends StatefulWidget {
  final DateTime? current;
  final bool income;
  const WhenSheet({super.key, this.current, this.income = false});

  @override
  State<WhenSheet> createState() => _WhenSheetState();
}

class _WhenSheetState extends State<WhenSheet> {
  static const _days = 60; // the strip goes this far back; "Earlier" opens the calendar
  static const _slots = [('Morning', 9, 0), ('Lunch', 13, 30), ('Evening', 19, 0), ('Night', 22, 0)];
  static const _extent = 44.0;

  late final DateTime _now = DateTime.now();
  late DateTime _day = DateUtils.dateOnly(widget.current ?? _now);
  late int _hour = (widget.current ?? _now).hour; // 0–23
  late int _minute = (widget.current ?? _now).minute;

  late final FixedExtentScrollController _h = FixedExtentScrollController(initialItem: 1200 + _hour12 - 1);
  late final FixedExtentScrollController _m = FixedExtentScrollController(initialItem: 6000 + _minute);
  late final FixedExtentScrollController _p = FixedExtentScrollController(initialItem: _hour < 12 ? 0 : 1);
  final _strip = ScrollController();

  int get _hour12 => _hour % 12 == 0 ? 12 : _hour % 12;
  bool _moving = false; // wheels moved by a time button: no tick per item

  @override
  void dispose() {
    _h.dispose();
    _m.dispose();
    _p.dispose();
    _strip.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    // An older day than the strip holds: show it as the first tile after "Earlier".
    WidgetsBinding.instance.addPostFrameCallback((_) => _showDay());
  }

  DateTime get _today => DateUtils.dateOnly(_now);
  int get _dayIndex => _today.difference(_day).inDays;

  DateTime get _picked {
    final d = DateTime(_day.year, _day.month, _day.day, _hour, _minute);
    return d.isAfter(_now) ? _now : d;
  }

  bool get _later => DateTime(_day.year, _day.month, _day.day, _hour, _minute).isAfter(_now);

  void _showDay() {
    if (!_strip.hasClients) return;
    const tile = 68.0; // width + gap
    final i = _dayIndex.clamp(0, _days - 1);
    final target = (i * tile - 120).clamp(0.0, _strip.position.maxScrollExtent);
    _strip.animateTo(target, duration: const Duration(milliseconds: 280), curve: AppMotion.easeInOut);
  }

  void _pickDay(DateTime d) {
    AppHaptics.tap();
    setState(() => _day = DateUtils.dateOnly(d));
  }

  Future<void> _earlier() async {
    final d = await showDatePicker(
      context: context,
      builder: pickerBuilder,
      initialDate: _day,
      firstDate: DateTime(_now.year - 5),
      lastDate: _now,
    );
    if (d == null || !mounted) return;
    setState(() => _day = DateUtils.dateOnly(d));
    _showDay();
  }

  /// Moves a looping wheel the short way round to [value] (of [count]).
  void _spin(FixedExtentScrollController c, int value, int count) {
    final cur = c.selectedItem;
    var delta = (value - cur) % count;
    if (delta > count / 2) delta -= count;
    c.animateToItem(cur + delta, duration: const Duration(milliseconds: 300), curve: AppMotion.easeOut);
  }

  Future<void> _slot(int hour, int minute) async {
    AppHaptics.tap();
    setState(() {
      _hour = hour;
      _minute = minute;
      _moving = true;
    });
    _spin(_h, (hour % 12 == 0 ? 12 : hour % 12) - 1, 12);
    _spin(_m, minute, 60);
    _p.animateToItem(hour < 12 ? 0 : 1, duration: const Duration(milliseconds: 300), curve: AppMotion.easeOut);
    await Future<void>.delayed(const Duration(milliseconds: 320));
    if (mounted) setState(() => _moving = false);
  }

  void _tick() {
    if (!_moving) AppHaptics.tap();
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).padding.bottom;
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xxxl)),
      ),
      padding: EdgeInsets.fromLTRB(16, 10, 16, 16 + bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 5,
              decoration: BoxDecoration(color: KitColors.track, borderRadius: BorderRadius.circular(3)),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.income ? 'When did you get it?' : 'When did you spend it?',
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -0.3),
                ),
              ),
              SpringPress(
                onTap: () => Navigator.pop(context, const WhenPick(null)),
                child: Container(
                  height: 34,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(17)),
                  child: const Text('Just now', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Text('DAY', style: AppText.label),
          const SizedBox(height: 8),
          SizedBox(
            height: 64,
            child: ListView.separated(
              controller: _strip,
              scrollDirection: Axis.horizontal,
              physics: const EspereScrollPhysics(),
              clipBehavior: Clip.none,
              itemCount: _days + 1,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                if (i == _days) return _earlierTile();
                // A day older than the strip, picked from the calendar, takes the last tile.
                final d = i == _days - 1 && _dayIndex >= _days ? _day : _today.subtract(Duration(days: i));
                return _dayTile(d, i);
              },
            ),
          ),
          const SizedBox(height: 16),
          const Text('TIME', style: AppText.label),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final s in _slots) ...[
                if (s != _slots.first) const SizedBox(width: 6),
                Expanded(child: _slotTile(s.$1, s.$2, s.$3)),
              ],
            ],
          ),
          const SizedBox(height: 10),
          _wheels(),
          const SizedBox(height: 14),
          Semantics(
            button: true,
            child: SpringPress(
              haptic: HapticKind.confirm,
              onTap: () => Navigator.pop(context, WhenPick(_picked)),
              child: Container(
                height: 56,
                width: double.infinity,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: AppColors.dark, borderRadius: BorderRadius.circular(28)),
                child: Text(
                  _later ? 'That is later today · use now' : 'Use ${whenLabel(_picked, now: _now).replaceFirst('Today', 'today')}',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.accent),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _dayTile(DateTime d, int i) {
    final on = DateUtils.isSameDay(d, _day);
    final top = i == 0 ? 'Today' : (i == 1 ? 'Yesterday' : DateFormat('EEE').format(d));
    final big = DateFormat('d').format(d);
    final month = d.month != _now.month ? DateFormat('MMM').format(d) : null;
    return Semantics(
      selected: on,
      button: true,
      label: DateFormat('EEEE d MMMM').format(d),
      excludeSemantics: true,
      child: SpringPress(
        haptic: HapticKind.none,
        onTap: () => _pickDay(d),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: AppMotion.easeOut,
          constraints: const BoxConstraints(minWidth: 60),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: on ? AppColors.dark : AppColors.card,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(top,
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: on ? AppColors.darkFaint : AppColors.muted)),
              const SizedBox(height: 2),
              Text(
                month == null ? big : '$big $month',
                style: TextStyle(
                  fontSize: month == null ? 20 : 15,
                  fontWeight: FontWeight.w800,
                  color: on ? AppColors.accent : AppColors.dark,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _earlierTile() => Semantics(
        button: true,
        label: 'Pick an earlier day',
        excludeSemantics: true,
        child: SpringPress(
          onTap: _earlier,
          child: Container(
            width: 72,
            decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(18)),
            child: const Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.calendar_month_rounded, size: 20, color: AppColors.dark),
                SizedBox(height: 3),
                Text('Earlier', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.muted)),
              ],
            ),
          ),
        ),
      );

  Widget _slotTile(String name, int hour, int minute) {
    final on = _hour == hour && _minute == minute;
    final time = DateFormat('h:mm a').format(DateTime(2000, 1, 1, hour, minute)).toLowerCase();
    return Semantics(
      button: true,
      selected: on,
      label: '$name, $time',
      excludeSemantics: true,
      child: SpringPress(
        haptic: HapticKind.none,
        onTap: () => _slot(hour, minute),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: AppMotion.easeOut,
          height: 52,
          decoration: BoxDecoration(
            color: on ? AppColors.accent : AppColors.card,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(name, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.dark)),
              ),
              const SizedBox(height: 1),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(time,
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: on ? AppColors.dark : AppColors.muted)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _wheels() {
    return Container(
      height: _extent * 3 + 16,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(22)),
      child: Stack(
        alignment: Alignment.center,
        children: [
          // The band the picked row sits in.
          Container(
            height: _extent,
            decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(14)),
          ),
          Row(
            children: [
              Expanded(
                child: _wheel(
                  label: 'Hour',
                  controller: _h,
                  count: 12,
                  looping: true,
                  text: (i) => '${i % 12 + 1}',
                  onChanged: (i) {
                    final h12 = i % 12 + 1;
                    setState(() => _hour = (h12 % 12) + (_hour >= 12 ? 12 : 0));
                  },
                ),
              ),
              const Text(':', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: AppColors.mutedLight)),
              Expanded(
                child: _wheel(
                  label: 'Minutes',
                  controller: _m,
                  count: 60,
                  looping: true,
                  text: (i) => (i % 60).toString().padLeft(2, '0'),
                  onChanged: (i) => setState(() => _minute = i % 60),
                ),
              ),
              Expanded(
                child: _wheel(
                  label: 'Morning or afternoon',
                  controller: _p,
                  count: 2,
                  looping: false,
                  text: (i) => i == 0 ? 'am' : 'pm',
                  onChanged: (i) => setState(() => _hour = _hour % 12 + (i == 1 ? 12 : 0)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _wheel({
    required String label,
    required FixedExtentScrollController controller,
    required int count,
    required bool looping,
    required String Function(int) text,
    required ValueChanged<int> onChanged,
  }) {
    Widget item(int i) => Center(
          child: Text(
            text(i),
            style: const TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w800,
              color: AppColors.dark,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        );
    return Semantics(
      label: label,
      child: ListWheelScrollView.useDelegate(
        controller: controller,
        itemExtent: _extent,
        diameterRatio: 1.5,
        perspective: 0.004,
        overAndUnderCenterOpacity: 0.35,
        physics: const FixedExtentScrollPhysics(),
        onSelectedItemChanged: (i) {
          _tick();
          onChanged(i);
        },
        childDelegate: looping
            ? ListWheelChildLoopingListDelegate(children: [for (var i = 0; i < count; i++) item(i)])
            : ListWheelChildBuilderDelegate(childCount: count, builder: (_, i) => item(i)),
      ),
    );
  }
}
