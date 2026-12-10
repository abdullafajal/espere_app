/// Customising Home: the frame a card wears while editing, the card editor (style, what it
/// shows, how many rows, with a live preview), the "Add a card" gallery and the top card's
/// editor (tabs, colour, size, what each view shows) and the greeting / Add expense editor.
library;

import 'package:flutter/material.dart';

import '../services/home_layout.dart';
import '../theme/app_theme.dart';
import '../theme/motion.dart';
import 'ui_kit.dart';

/// What the card editor came back with.
class CardEditResult {
  final HomeCardConfig? config;
  final bool remove;
  const CardEditResult.save(HomeCardConfig this.config) : remove = false;
  const CardEditResult.remove() : config = null, remove = true;
}

/// A round tool button on the edit frame.
class _ToolButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color bg;
  final Color fg;
  final VoidCallback? onTap;
  const _ToolButton({required this.icon, required this.label, required this.bg, required this.fg, this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    child: SpringPress(
      onTap: onTap,
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
        child: Icon(icon, size: 18, color: fg),
      ),
    ),
  );
}

/// A card while Home is being edited: a bar on top with hide (−), its name, "Style & data"
/// and the drag handle; the card below can't be pressed, a tap opens the editor.
class HomeEditFrame extends StatelessWidget {
  final String name;
  final Widget child;
  final VoidCallback onEdit;
  final VoidCallback? onRemove;

  /// The drag handle, already wrapped in the list's drag listener (null for the top card).
  final Widget Function(Widget handle)? dragHandle;

  /// Whether the bar shows the card's name (off when the card has its own title).
  final bool showName;

  const HomeEditFrame({
    super.key,
    required this.name,
    required this.child,
    required this.onEdit,
    this.onRemove,
    this.dragHandle,
    this.showName = true,
  });

  @override
  Widget build(BuildContext context) {
    final handle = _ToolButton(
      icon: Icons.drag_indicator_rounded,
      label: 'Move $name',
      bg: AppColors.accent,
      fg: AppColors.dark,
    );
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onEdit,
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(AppRadius.xxxl),
            border: Border.all(color: KitColors.track, width: 1.5),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  if (onRemove != null)
                    _ToolButton(
                      icon: Icons.remove_rounded,
                      label: 'Hide $name',
                      bg: AppColors.dark,
                      fg: Colors.white,
                      onTap: onRemove,
                    )
                  else
                    const SizedBox(width: 4),
                  const SizedBox(width: 10),
                  Expanded(
                    child:
                        !showName
                            ? const SizedBox.shrink()
                            : Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                                color: AppColors.text,
                              ),
                            ),
                  ),
                  SpringPress(
                    onTap: onEdit,
                    child: Container(
                      height: 34,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(17)),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.tune_rounded, size: 16, color: AppColors.dark),
                          SizedBox(width: 5),
                          Text(
                            'Style & data',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.dark),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (dragHandle != null) ...[const SizedBox(width: 6), dragHandle!(handle)],
                ],
              ),
              IgnorePointer(child: child),
            ],
          ),
        ),
      ),
    );
  }
}

/// The outlined button at the bottom of Home that starts editing.
class CustomiseHomeButton extends StatelessWidget {
  final VoidCallback onTap;
  const CustomiseHomeButton({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 22),
    child: Semantics(
      button: true,
      label: 'Customise Home',
      excludeSemantics: true,
      child: SpringPress(
        onTap: onTap,
        child: Container(
          height: 50,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.xl),
            border: Border.all(color: KitColors.track, width: 1.5),
          ),
          child: const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.tune_rounded, size: 18, color: AppColors.muted),
              SizedBox(width: 8),
              Text(
                'Customise Home',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.muted),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// "Add a card", the dashed tile at the end of the list while editing.
class AddCardTile extends StatelessWidget {
  final VoidCallback onTap;
  const AddCardTile({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: SpringPress(
      onTap: onTap,
      child: CustomPaint(
        painter: _DashedBorder(),
        child: const SizedBox(
          height: 54,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.add_rounded, size: 20, color: AppColors.dark),
              SizedBox(width: 6),
              Text('Add a card', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.dark)),
            ],
          ),
        ),
      ),
    ),
  );
}

class _DashedBorder extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(AppRadius.xl));
    final paint =
        Paint()
          ..color = KitColors.light(3)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8;
    for (final m in (Path()..addRRect(r)).computeMetrics()) {
      for (var t = 0.0; t < m.length; t += 10) {
        canvas.drawPath(m.extractPath(t, t + 5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder o) => false;
}

/// Ready-made layouts while editing: a row of tiles, the one in use in ink.
class PresetRow extends StatelessWidget {
  final HomeLayout current;
  final ValueChanged<HomePreset> onPick;
  const PresetRow({super.key, required this.current, required this.onPick});

  @override
  Widget build(BuildContext context) {
    final presets = HomeLayout.presets;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader('Start from a layout'),
        SizedBox(
          height: 112,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const EspereScrollPhysics(),
            clipBehavior: Clip.none,
            itemCount: presets.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final p = presets[i];
              final on = current.sameAs(p.layout);
              return SpringPress(
                onTap: () => onPick(p),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: AppMotion.easeOut,
                  width: 138,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: on ? AppColors.dark : AppColors.card,
                    borderRadius: BorderRadius.circular(AppRadius.xl),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(p.icon, size: 22, color: on ? AppColors.accent : AppColors.dark),
                      const SizedBox(height: 6),
                      Text(
                        p.name,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: on ? Colors.white : AppColors.text,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        p.about,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, height: 1.3, color: on ? AppColors.darkMuted : AppColors.muted),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

// ─── Sheets ────────────────────────────────────────────────────────────────

Widget _grab() => Center(
  child: Container(
    width: 40,
    height: 5,
    margin: const EdgeInsets.only(bottom: 14),
    decoration: BoxDecoration(color: KitColors.track, borderRadius: BorderRadius.circular(3)),
  ),
);

Widget _label(String t) => Padding(
  padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
  child: Text(t.toUpperCase(), style: AppText.label.copyWith(fontSize: 10.5, letterSpacing: 0.8)),
);

Widget _sheetShell(BuildContext context, {required List<Widget> children, required Widget actions}) {
  final h = MediaQuery.of(context).size.height;
  return Container(
    constraints: BoxConstraints(maxHeight: h * 0.9),
    decoration: const BoxDecoration(
      color: AppColors.card,
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xxxl)),
    ),
    child: SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: SingleChildScrollView(
              physics: const EspereScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
            ),
          ),
          Padding(padding: const EdgeInsets.fromLTRB(16, 6, 16, 14), child: actions),
        ],
      ),
    ),
  );
}

Widget _title(IconData icon, String name, String about) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    Row(
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: const BoxDecoration(color: AppColors.surface, shape: BoxShape.circle),
          child: Icon(icon, size: 19, color: AppColors.dark),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.text)),
        ),
      ],
    ),
    const SizedBox(height: 6),
    Text(about, style: AppText.rowSub.copyWith(height: 1.4)),
  ],
);

/// The live preview: the card itself, on the app's ground colour.
Widget _preview(Widget child) => Container(
  margin: const EdgeInsets.only(top: 14),
  padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
  decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(AppRadius.xxl)),
  child: IgnorePointer(child: child),
);

Widget _button(String label, VoidCallback onTap, {bool primary = true}) => SpringPress(
  haptic: primary ? HapticKind.confirm : HapticKind.tap,
  onTap: onTap,
  child: Container(
    height: 52,
    padding: const EdgeInsets.symmetric(horizontal: 18),
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: primary ? AppColors.dark : AppColors.surface,
      borderRadius: BorderRadius.circular(AppRadius.lg),
    ),
    child: Text(
      label,
      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: primary ? Colors.white : AppColors.text),
    ),
  ),
);

class _Pill extends StatelessWidget {
  final String text;
  final bool on;
  final VoidCallback onTap;
  final bool enabled;
  const _Pill(this.text, {required this.on, required this.onTap, this.enabled = true});

  @override
  Widget build(BuildContext context) => SpringPress(
    onTap: enabled ? onTap : null,
    child: AnimatedOpacity(
      duration: const Duration(milliseconds: 180),
      opacity: enabled ? 1 : 0.4,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: AppMotion.easeOut,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        decoration: BoxDecoration(
          color: on ? AppColors.dark : AppColors.surface,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(
          text,
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: on ? AppColors.accent : AppColors.text),
        ),
      ),
    ),
  );
}

class _StyleTile extends StatelessWidget {
  final HomeCardStyle style;
  final bool on;
  final VoidCallback onTap;
  const _StyleTile(this.style, {required this.on, required this.onTap});

  @override
  Widget build(BuildContext context) => SpringPress(
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: AppMotion.easeOut,
      constraints: const BoxConstraints(minWidth: 96),
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
      decoration: BoxDecoration(
        color: on ? AppColors.dark : AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Column(
        children: [
          Icon(style.icon, size: 22, color: on ? AppColors.accent : AppColors.dark),
          const SizedBox(height: 5),
          Text(
            style.name,
            textAlign: TextAlign.center,
            maxLines: 1,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: on ? Colors.white : AppColors.text),
          ),
        ],
      ),
    ),
  );
}

/// An on/off switch in the app's colours: ink track with a lime knob when on.
class _Toggle extends StatelessWidget {
  final bool on;
  const _Toggle(this.on);

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: const Duration(milliseconds: 200),
    curve: AppMotion.easeOut,
    width: 44,
    height: 26,
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(color: on ? AppColors.dark : KitColors.light(3), borderRadius: BorderRadius.circular(13)),
    child: AnimatedAlign(
      duration: const Duration(milliseconds: 220),
      curve: AppMotion.easeOut,
      alignment: on ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        width: 20,
        height: 20,
        decoration: BoxDecoration(color: on ? AppColors.accent : Colors.white, shape: BoxShape.circle),
      ),
    ),
  );
}

class _CardEditor extends StatefulWidget {
  final HomeCardConfig config;
  final Widget Function(HomeCardConfig) preview;
  final bool isNew;
  const _CardEditor({required this.config, required this.preview, required this.isNew});

  @override
  State<_CardEditor> createState() => _CardEditorState();
}

class _CardEditorState extends State<_CardEditor> {
  late HomeCardConfig _c = widget.config;

  void _set(HomeCardConfig c) {
    AppHaptics.tap();
    setState(() => _c = c);
  }

  @override
  Widget build(BuildContext context) {
    final s = _c.spec;
    return _sheetShell(
      context,
      children: [
        _grab(),
        _title(
          s.icon,
          s.name,
          widget.isNew ? '${s.about}. Set it up, then add it.' : '${s.about}. Changes show here as you make them.',
        ),
        _preview(widget.preview(_c)),
        if (s.styles.length > 1) ...[
          _label('Style'),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const EspereScrollPhysics(),
            clipBehavior: Clip.none,
            child: Row(
              children: [
                for (final st in s.styles) ...[
                  _StyleTile(st, on: _c.style == st.id, onTap: () => _set(_c.copyWith(style: st.id))),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
        ],
        if (s.counts.isNotEmpty) ...[
          _label('How many'),
          Wrap(
            spacing: 8,
            children: [
              for (final n in s.counts) _Pill('$n', on: _c.count == n, onTap: () => _set(_c.copyWith(count: n))),
            ],
          ),
        ],
        if (s.fields.isNotEmpty) ...[
          _label('Show in this card'),
          _toggles([for (final f in s.fields) _toggleRow(f.name, f.about, _c.on(f.id), () => _set(_c.toggled(f.id)))]),
        ],
        if (s.styles.length <= 1 && s.fields.isEmpty && s.counts.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Text(
              'Nothing to set here: it picks what matters most for you right now.',
              style: AppText.rowSub.copyWith(height: 1.4),
            ),
          ),
      ],
      actions: Row(
        children: [
          _button(
            widget.isNew ? 'Cancel' : 'Hide card',
            () => Navigator.pop(context, widget.isNew ? null : const CardEditResult.remove()),
            primary: false,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _button(
              widget.isNew ? 'Add to Home' : 'Save',
              () => Navigator.pop(context, CardEditResult.save(_c)),
            ),
          ),
        ],
      ),
    );
  }
}

/// Opens the card editor; [preview] draws the card for a config.
Future<CardEditResult?> showCardEditor(
  BuildContext context, {
  required HomeCardConfig config,
  required Widget Function(HomeCardConfig) preview,
  bool isNew = false,
}) => showModalBottomSheet<CardEditResult>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  builder: (_) => _CardEditor(config: config, preview: preview, isNew: isNew),
);

/// The gallery of cards; returns the id picked (cards already on Home can't be picked).
Future<String?> showAddCardSheet(BuildContext context, HomeLayout layout) => showModalBottomSheet<String>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  builder:
      (ctx) => _sheetShell(
        ctx,
        children: [
          _grab(),
          _title(
            Icons.add_rounded,
            'Add a card',
            'Everything Home can show. Pick one, then choose its style and data.',
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, box) {
              final w = (box.maxWidth - 8) / 2;
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in HomeLayout.specs)
                    Builder(
                      builder: (_) {
                        final has = layout.has(s.id);
                        return SpringPress(
                          onTap: has ? null : () => Navigator.pop(ctx, s.id),
                          child: Opacity(
                            opacity: has ? 0.45 : 1,
                            child: Container(
                              width: w,
                              height: 132,
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: AppColors.surface,
                                borderRadius: BorderRadius.circular(AppRadius.xl),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(s.icon, size: 22, color: AppColors.dark),
                                  const SizedBox(height: 6),
                                  Text(s.name, style: AppText.rowTitle.copyWith(fontSize: 13.5)),
                                  const SizedBox(height: 2),
                                  Expanded(
                                    child: Text(
                                      s.about,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppText.rowSub.copyWith(fontSize: 11.5, height: 1.3),
                                    ),
                                  ),
                                  Text(
                                    has
                                        ? 'On Home'
                                        : [
                                          if (s.styles.length > 1) '${s.styles.length} styles',
                                          if (s.fields.isNotEmpty) '${s.fields.length} things to show',
                                        ].join(' · '),
                                    style: const TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.text,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                ],
              );
            },
          ),
        ],
        actions: SizedBox(width: double.infinity, child: _button('Close', () => Navigator.pop(ctx), primary: false)),
      ),
);

/// An on/off row: name, a few words, the switch.
Widget _toggleRow(String name, String about, bool on, VoidCallback onTap) => Semantics(
  toggled: on,
  label: name,
  child: GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: AppText.rowTitle.copyWith(fontSize: 13.5)),
                const SizedBox(height: 2),
                Text(about, style: AppText.rowSub.copyWith(fontSize: 11.5)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          _Toggle(on),
        ],
      ),
    ),
  ),
);

/// A panel of on/off rows.
Widget _toggles(List<Widget> rows) => Container(
  padding: const EdgeInsets.symmetric(horizontal: 14),
  decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(AppRadius.xl)),
  child: Column(
    children: [
      for (var i = 0; i < rows.length; i++) ...[if (i > 0) const Divider(height: 1, color: KitColors.track), rows[i]],
    ],
  ),
);

/// A row of style tiles that scrolls sideways.
Widget _tiles(List<HomeCardStyle> styles, String on, ValueChanged<String> pick) => SingleChildScrollView(
  scrollDirection: Axis.horizontal,
  physics: const EspereScrollPhysics(),
  clipBehavior: Clip.none,
  child: Row(
    children: [
      for (final st in styles) ...[_StyleTile(st, on: on == st.id, onTap: () => pick(st.id)), const SizedBox(width: 8)],
    ],
  ),
);

/// The live preview pinned above the options: the whole card, shrunk to fit.
class _PinnedPreview extends StatelessWidget {
  final Widget child;
  final double maxHeight;
  const _PinnedPreview({required this.child, this.maxHeight = 250});

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.of(context).size.width - 32 - 20;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(AppRadius.xxl)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.topCenter,
          child: SizedBox(width: w, child: IgnorePointer(child: child)),
        ),
      ),
    );
  }
}

/// What the top card editor came back with: the card's settings and the tab it opens on.
typedef TopCardEdit = ({HomeTopConfig top, int lens});

class _TopEditor extends StatefulWidget {
  final HomeTopConfig top;
  final int lens;
  final Widget Function(HomeTopConfig top, int view) preview;
  const _TopEditor({required this.top, required this.lens, required this.preview});

  @override
  State<_TopEditor> createState() => _TopEditorState();
}

class _TopEditorState extends State<_TopEditor> {
  late HomeTopConfig _c = widget.top;
  late int _opens = widget.top.views.contains(widget.lens) ? widget.lens : widget.top.views.first;
  late int _view = _opens;

  static const _names = ['Month', 'Week', 'Today'];

  void _set(HomeTopConfig c) {
    AppHaptics.tap();
    setState(() {
      _c = c;
      if (!_c.views.contains(_opens)) _opens = _c.views.first;
    });
  }

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.of(context).size.height;
    final on = _c.views.contains(_view);
    // The preview shows the view being changed, even while its tab is off.
    final shown = on ? _c : _c.withView(_view, true);
    final children = <Widget>[
      _label('Change'),
      SegmentTabs(
        labels: _names,
        icons: const [Icons.calendar_month_rounded, Icons.view_week_rounded, Icons.today_rounded],
        index: _view,
        height: 52,
        onChanged: (i) => setState(() => _view = i),
      ),
      if (!on)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(
            '${_names[_view]} is off on the card. Turn it on under Tabs to see it on Home.',
            style: AppText.rowSub.copyWith(height: 1.4),
          ),
        ),
      // This view.
      ...switch (_view) {
        1 => [
          _label('Week as'),
          _tiles(HomeTopConfig.weekStyles, _c.weekStyle, (v) => _set(_c.copyWith(weekStyle: v))),
          _label('Show'),
          _toggles([
            _toggleRow(
              'Daily share',
              'The line each day is measured against',
              _c.weekShare,
              () => _set(_c.copyWith(weekShare: !_c.weekShare)),
            ),
            _toggleRow(
              'The week\'s bar',
              'The week against seven days of your share',
              _c.weekBar,
              () => _set(_c.copyWith(weekBar: !_c.weekBar)),
            ),
            _toggleRow(
              'Against the week before',
              'More or less than the 7 days before',
              _c.weekVs,
              () => _set(_c.copyWith(weekVs: !_c.weekVs)),
            ),
          ]),
        ],
        2 => [
          _label('Show'),
          _toggles([
            _toggleRow(
              'Today\'s bar',
              'Today against today\'s share, with how much of the day has gone',
              _c.todayBar,
              () => _set(_c.copyWith(todayBar: !_c.todayBar)),
            ),
            _toggleRow(
              'The day\'s timeline',
              'Each buy as a dot at its time',
              _c.todayLine,
              () => _set(_c.copyWith(todayLine: !_c.todayLine)),
            ),
            _toggleRow(
              'Done for today',
              'Stop here and keep the rest',
              _c.todayDone,
              () => _set(_c.copyWith(todayDone: !_c.todayDone)),
            ),
          ]),
        ],
        _ => [
          _label('Big number'),
          _tiles(HomeTopConfig.numbers, _c.number, (v) => _set(_c.copyWith(number: v))),
          _label('Picture'),
          _tiles(HomeTopConfig.pictures, _c.picture, (v) => _set(_c.copyWith(picture: v))),
          if (_c.compact)
            Padding(
              padding: const EdgeInsets.only(top: 8, left: 4),
              child: Text(
                'Compact shows only the bar. Pick Full for a picture and tiles.',
                style: AppText.rowSub.copyWith(fontSize: 11.5),
              ),
            ),
          _label('Tiles · up to ${HomeTopConfig.maxTiles}'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final t in HomeTopConfig.tileChoices)
                _Pill(
                  t.name,
                  on: _c.tiles.contains(t.id),
                  enabled: _c.tiles.contains(t.id) || _c.tiles.length < HomeTopConfig.maxTiles,
                  onTap: () => _set(_c.withTile(t.id)),
                ),
            ],
          ),
          _label('Show'),
          _toggles([
            _toggleRow(
              'Left of income',
              'What\'s left of the month\'s income',
              _c.leftChip,
              () => _set(_c.copyWith(leftChip: !_c.leftChip)),
            ),
            _toggleRow(
              'Under or over pace',
              'How far from an even pace you are',
              _c.paceChip,
              () => _set(_c.copyWith(paceChip: !_c.paceChip)),
            ),
          ]),
        ],
      },
      // The whole card.
      _label('Colour'),
      _tiles(HomeTopConfig.colors, _c.color, (v) => _set(_c.copyWith(color: v))),
      _label('Size'),
      _tiles(HomeTopConfig.sizes, _c.size, (v) => _set(_c.copyWith(size: v))),
      _label('Tabs'),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (var i = 0; i < 3; i++)
            _Pill(
              _names[i],
              on: _c.views.contains(i),
              enabled: !(_c.views.contains(i) && _c.views.length == 1),
              onTap: () {
                _set(_c.withView(i, !_c.views.contains(i)));
                if (_c.views.contains(i)) setState(() => _view = i);
              },
            ),
        ],
      ),
      if (_c.views.length > 1) ...[
        _label('Opens on'),
        Wrap(
          spacing: 8,
          children: [
            for (final i in _c.views)
              _Pill(
                _names[i],
                on: _opens == i,
                onTap: () {
                  AppHaptics.tap();
                  setState(() => _opens = _view = i);
                },
              ),
          ],
        ),
      ],
      const SizedBox(height: 8),
    ];
    return Container(
      constraints: BoxConstraints(maxHeight: h * 0.92),
      decoration: const BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xxxl)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _grab(),
                  _title(
                    Icons.star_rounded,
                    'Top card',
                    'Always first on Home. Pick a part, change it, and watch it here.',
                  ),
                  _PinnedPreview(maxHeight: h * 0.3, child: widget.preview(shown, _view)),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                physics: const EspereScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
              child: Row(
                children: [
                  _button('Reset', () => _set(const HomeTopConfig()), primary: false),
                  const SizedBox(width: 8),
                  Expanded(child: _button('Save', () => Navigator.pop(context, (top: _c, lens: _opens)))),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The top card editor: tabs, colour, size, and for each view what it shows, with a live
/// preview. [preview] draws the card for a config, opened on a view.
Future<TopCardEdit?> showTopCardEditor(
  BuildContext context, {
  required HomeTopConfig top,
  required int lens,
  required Widget Function(HomeTopConfig top, int view) preview,
}) => showModalBottomSheet<TopCardEdit>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  builder: (_) => _TopEditor(top: top, lens: lens, preview: preview),
);

class _BarsEditor extends StatefulWidget {
  final HomeBarsConfig bars;
  final Widget Function(HomeBarsConfig) preview;
  const _BarsEditor({required this.bars, required this.preview});

  @override
  State<_BarsEditor> createState() => _BarsEditorState();
}

class _BarsEditorState extends State<_BarsEditor> {
  late HomeBarsConfig _b = widget.bars;

  void _set(HomeBarsConfig b) {
    AppHaptics.tap();
    setState(() => _b = b);
  }

  @override
  Widget build(BuildContext context) => _sheetShell(
    context,
    children: [
      _grab(),
      _title(Icons.waving_hand_rounded, 'Greeting & Add expense', 'The top of Home. The bell always stays.'),
      _PinnedPreview(child: widget.preview(_b)),
      _label('Greeting'),
      _toggles([
        _toggleRow(
          'Greeting',
          'Good morning or Good evening, above your name',
          _b.greeting,
          () => _set(_b.copyWith(greeting: !_b.greeting)),
        ),
      ]),
      _label('Name'),
      _tiles(HomeBarsConfig.names, _b.name, (v) => _set(_b.copyWith(name: v))),
      _label('Add expense'),
      _tiles(HomeBarsConfig.adds, _b.add, (v) => _set(_b.copyWith(add: v))),
    ],
    actions: Row(
      children: [
        _button('Reset', () => _set(const HomeBarsConfig()), primary: false),
        const SizedBox(width: 8),
        Expanded(child: _button('Save', () => Navigator.pop(context, _b))),
      ],
    ),
  );
}

/// The greeting and Add expense editor, with a live preview.
Future<HomeBarsConfig?> showBarsEditor(
  BuildContext context, {
  required HomeBarsConfig bars,
  required Widget Function(HomeBarsConfig) preview,
}) => showModalBottomSheet<HomeBarsConfig>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  builder: (_) => _BarsEditor(bars: bars, preview: preview),
);
