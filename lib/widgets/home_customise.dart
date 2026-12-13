/// Customising Home: the first-time setup (what it's for, the main number, the tiles), the
/// "Add a tile" gallery, the edit toolbar, and the detailed editors behind "More": a card's
/// style and data, the top card (tabs, colour, what each view shows) and the greeting /
/// Add expense row.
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

/// The outlined button at the bottom of Home that starts editing.
class CustomiseHomeButton extends StatelessWidget {
  final VoidCallback onTap;
  const CustomiseHomeButton({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 22),
    child: Semantics(
      button: true,
      label: 'Edit Home',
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
              Text('Edit Home', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.muted)),
            ],
          ),
        ),
      ),
    ),
  );
}

/// "Add a tile", the dashed button at the end of the board while editing.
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
              Text(
                'Add a tile or card',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.dark),
              ),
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

Widget _sheetShell(
  BuildContext context, {
  required List<Widget> children,
  required Widget actions,
  ScrollController? controller,
}) {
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
              controller: controller,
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

// ─── The board: setup, gallery, main number, toolbar ───────────────────────

/// Draws a tile or card as Home would (for the gallery and the setup).
typedef HomeItemPreview = Widget Function(HomeItem item);

/// Draws the top card for a layout (for the main number picker).
typedef HomeMainPreview = Widget Function(HomeLayout layout);

/// The invite at the top of Home until the person sets it up or keeps it as it is.
class HomeSetupInvite extends StatelessWidget {
  final VoidCallback onSetUp;
  final VoidCallback onKeep;
  const HomeSetupInvite({super.key, required this.onSetUp, required this.onKeep});

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(color: AppColors.dark, borderRadius: BorderRadius.circular(AppRadius.xxl)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(color: AppColors.accent, shape: BoxShape.circle),
              child: const Icon(Icons.dashboard_customize_rounded, size: 19, color: AppColors.dark),
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'Make Home yours',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Colors.white),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        const Text(
          'Pick the numbers you care about, like what you spend a day or save a month. Three quick steps.',
          style: TextStyle(fontSize: 13, height: 1.45, color: AppColors.darkMuted),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: SpringPress(
                haptic: HapticKind.confirm,
                onTap: onSetUp,
                child: Container(
                  height: 46,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(AppRadius.lg)),
                  child: const Text(
                    'Set up Home',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.dark),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SpringPress(
              onTap: onKeep,
              child: Container(
                height: 46,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.darkCardRaised,
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                ),
                child: const Text(
                  'Keep this',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Colors.white),
                ),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

/// A row to pick: round icon, name and a few words; ink once picked.
Widget _choice(IconData icon, String name, String about, bool on, VoidCallback onTap) => Semantics(
  button: true,
  selected: on,
  label: '$name. $about',
  excludeSemantics: true,
  child: SpringPress(
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: AppMotion.easeOut,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: on ? AppColors.dark : AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.xl),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: on ? AppColors.accent : AppColors.card, shape: BoxShape.circle),
            child: Icon(icon, size: 20, color: AppColors.dark),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: on ? Colors.white : AppColors.text,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  about,
                  style: TextStyle(fontSize: 12, height: 1.35, color: on ? AppColors.darkMuted : AppColors.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  ),
);

/// What a main number says, as an example line in the picker.
String _mainAbout(String id) => switch (id) {
  'perday' => 'What you can spend each day from now, and still stay within your income.',
  'today' => 'What\'s still free today of your daily share.',
  'left' => 'What\'s left of this month\'s income.',
  'kept' => 'What you didn\'t spend of your daily share, added up.',
  'spent' => 'What you\'ve spent this month, of your income.',
  _ => '',
};

/// The main number and how much the top card shows, with a live preview.
class _MainPicker extends StatelessWidget {
  final HomeLayout layout;
  final ValueChanged<HomeLayout> onChanged;
  final HomeMainPreview preview;
  const _MainPicker({required this.layout, required this.onChanged, required this.preview});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _preview(Padding(padding: const EdgeInsets.only(top: 10), child: preview(layout))),
      _label('The big number'),
      for (final m in HomeLayout.mains)
        _choice(
          m.icon,
          m.name,
          _mainAbout(m.id),
          layout.top.number == m.id,
          () => onChanged(layout.copyWith(top: layout.top.copyWith(number: m.id))),
        ),
      _label('How much it shows'),
      SegmentTabs(
        labels: const ['Simple', 'Detailed'],
        icons: const [Icons.crop_7_5_rounded, Icons.view_agenda_rounded],
        index: layout.simple ? 0 : 1,
        onChanged: (i) => onChanged(layout.withSimple(i == 0)),
      ),
      const SizedBox(height: 8),
      Text(
        layout.simple
            ? 'The number, a line on it and one bar.'
            : 'Month, Week and Today tabs, with three small numbers under it.',
        style: AppText.rowSub.copyWith(height: 1.4),
      ),
    ],
  );
}

/// Every tile and card, by what it answers; a tap adds it to Home or takes it off.
class _Gallery extends StatefulWidget {
  final HomeLayout layout;
  final ValueChanged<HomeLayout> onChanged;
  final HomeItemPreview preview;
  const _Gallery({required this.layout, required this.onChanged, required this.preview});

  @override
  State<_Gallery> createState() => _GalleryState();
}

class _GalleryState extends State<_Gallery> {
  int _tab = 0;

  static const _blocks = ['recent', 'categories', 'insights', 'split', 'keep', 'pace', 'week', 'calendar'];

  Widget _badge(bool on) => AnimatedContainer(
    duration: const Duration(milliseconds: 180),
    curve: AppMotion.easeOut,
    width: 26,
    height: 26,
    decoration: BoxDecoration(color: on ? AppColors.dark : KitColors.track, shape: BoxShape.circle),
    child: Icon(on ? Icons.check_rounded : Icons.add_rounded, size: 16, color: on ? AppColors.accent : AppColors.dark),
  );

  Widget _pickable({
    required bool on,
    required String label,
    required VoidCallback onTap,
    required Widget child,
    bool badge = true,
  }) => Semantics(
    button: true,
    selected: on,
    label: on ? '$label, on Home' : 'Add $label',
    excludeSemantics: true,
    child: SpringPress(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: AppMotion.easeOut,
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: on ? AppColors.dark : AppColors.surface,
          borderRadius: BorderRadius.circular(26),
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [IgnorePointer(child: child), if (badge) Positioned(top: 6, right: 6, child: _badge(on))],
        ),
      ),
    ),
  );

  void _toggle(HomeItem item) {
    AppHaptics.tap();
    widget.onChanged(widget.layout.toggled(item));
  }

  @override
  Widget build(BuildContext context) {
    final groups = HomeLayout.groups;
    final lists = _tab == groups.length;
    final l = widget.layout;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentTabs(
          labels: [for (final g in groups) g.$1, 'Lists'],
          icons: [for (final g in groups) g.$3, Icons.view_agenda_rounded],
          index: _tab,
          onChanged: (i) => setState(() => _tab = i),
        ),
        const SizedBox(height: 12),
        Text(
          lists ? 'Bigger cards: your entries, categories, tips.' : groups[_tab].$2,
          style: AppText.rowTitle.copyWith(fontSize: 15),
        ),
        const SizedBox(height: 2),
        Text('Tap to add or take off. ${l.items.length} on Home.', style: AppText.rowSub),
        const SizedBox(height: 12),
        // A question's own cards (Places: Where you spent) come before its tiles.
        if (!lists)
          for (final id in HomeLayout.groupCards[groups[_tab].$1] ?? const <String>[]) _cardPick(id),
        if (!lists)
          LayoutBuilder(
            builder: (context, box) {
              final w = (box.maxWidth - 8) / 2;
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final t in HomeLayout.tiles.where((t) => t.group == groups[_tab].$1))
                    SizedBox(
                      width: w,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _pickable(
                            on: l.has(t.id),
                            label: t.name,
                            badge: false,
                            onTap: () => _toggle(HomeLayout.tile(t.id)),
                            child: widget.preview(HomeLayout.tile(t.id)),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(6, 5, 6, 0),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Text(t.question, style: AppText.rowSub.copyWith(fontSize: 11.5, height: 1.3)),
                                ),
                                const SizedBox(width: 6),
                                _badge(l.has(t.id)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              );
            },
          )
        else
          for (final id in _blocks) _cardPick(id),
      ],
    );
  }

  /// A card in the gallery: its name, what it is, and a real preview.
  Widget _cardPick(String id) {
    final l = widget.layout;
    return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _pickable(
                on: l.has(id),
                label: HomeLayout.spec(id)!.name,
                onTap: () => _toggle(HomeLayout.block(id)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 6, 40, 4),
                      child: Text(
                        HomeLayout.spec(id)!.name,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: l.has(id) ? Colors.white : AppColors.text,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 0, 40, 4),
                      child: Text(
                        HomeLayout.spec(id)!.about,
                        style: TextStyle(fontSize: 12, color: l.has(id) ? AppColors.darkMuted : AppColors.muted),
                      ),
                    ),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadius.xxl),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 220),
                        child: SingleChildScrollView(
                          physics: const NeverScrollableScrollPhysics(),
                          child: widget.preview(HomeLayout.block(id)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
  }
}

/// The steps along the top of the setup.
Widget _steps(int at, int of) => Row(
  children: [
    for (var i = 0; i < of; i++) ...[
      if (i > 0) const SizedBox(width: 6),
      Expanded(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 240),
          curve: AppMotion.easeInOut,
          height: 6,
          decoration: BoxDecoration(
            color: i <= at ? AppColors.dark : KitColors.track,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
      ),
    ],
  ],
);

class _Setup extends StatefulWidget {
  final HomeLayout current;
  final HomeMainPreview mainPreview;
  final HomeItemPreview itemPreview;
  const _Setup({required this.current, required this.mainPreview, required this.itemPreview});

  @override
  State<_Setup> createState() => _SetupState();
}

class _SetupState extends State<_Setup> {
  int _step = 0;

  /// Each step opens at its top, wherever the last one was scrolled to.
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _go(int step) {
    setState(() => _step = step);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  String? _pack;
  late HomeLayout _draft = widget.current;

  void _pick(HomePack p) {
    AppHaptics.tap();
    setState(() {
      _pack = p.id;
      _draft = p.layout.copyWith(bars: widget.current.bars);
    });
  }

  @override
  Widget build(BuildContext context) {
    final titles = [
      ('What do you want Espere for?', 'Pick one. You can change everything later.'),
      ('Your main number', 'The big number at the top of Home.'),
      ('Pick your numbers', 'Small tiles that each answer one question.'),
    ];
    return _sheetShell(
      context,
      controller: _scroll,
      children: [
        _grab(),
        _steps(_step, 3),
        const SizedBox(height: 14),
        Text('Step ${_step + 1} of 3', style: AppText.label.copyWith(fontSize: 11)),
        const SizedBox(height: 4),
        Text(
          titles[_step].$1,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.text),
        ),
        const SizedBox(height: 4),
        Text(titles[_step].$2, style: AppText.rowSub.copyWith(height: 1.4)),
        const SizedBox(height: 14),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          switchInCurve: AppMotion.easeOut,
          switchOutCurve: AppMotion.easeOut,
          transitionBuilder:
              (child, a) => FadeTransition(
                opacity: a,
                child: ScaleTransition(scale: Tween(begin: 0.97, end: 1.0).animate(a), child: child),
              ),
          child: KeyedSubtree(
            key: ValueKey(_step),
            child: switch (_step) {
              0 => Column(
                children: [
                  for (final p in HomeLayout.packs) _choice(p.icon, p.name, p.about, _pack == p.id, () => _pick(p)),
                ],
              ),
              1 => _MainPicker(
                layout: _draft,
                onChanged: (l) => setState(() => _draft = l),
                preview: widget.mainPreview,
              ),
              _ => _Gallery(layout: _draft, onChanged: (l) => setState(() => _draft = l), preview: widget.itemPreview),
            },
          ),
        ),
      ],
      actions: Row(
        children: [
          if (_step > 0) ...[_button('Back', () => _go(_step - 1), primary: false), const SizedBox(width: 8)],
          Expanded(
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 180),
              opacity: _step == 0 && _pack == null ? 0.4 : 1,
              child: _button(_step < 2 ? 'Next' : 'Done', () {
                if (_step == 0 && _pack == null) return;
                if (_step < 2) {
                  _go(_step + 1);
                } else {
                  Navigator.pop(context, _draft.copyWith(setUp: true));
                }
              }),
            ),
          ),
        ],
      ),
    );
  }
}

/// The first-time setup: what Home is for, the main number, then the tiles. Returns the
/// new layout, or null when closed.
Future<HomeLayout?> showHomeSetup(
  BuildContext context, {
  required HomeLayout current,
  required HomeMainPreview mainPreview,
  required HomeItemPreview itemPreview,
}) => showModalBottomSheet<HomeLayout>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  builder: (_) => _Setup(current: current, mainPreview: mainPreview, itemPreview: itemPreview),
);

class _Sheet extends StatefulWidget {
  final HomeLayout layout;
  final Widget Function(HomeLayout layout, ValueChanged<HomeLayout> set) body;
  final String title;
  final String about;
  final IconData icon;
  const _Sheet({
    required this.layout,
    required this.body,
    required this.title,
    required this.about,
    required this.icon,
  });

  @override
  State<_Sheet> createState() => _SheetState();
}

class _SheetState extends State<_Sheet> {
  late HomeLayout _l = widget.layout;

  @override
  Widget build(BuildContext context) => _sheetShell(
    context,
    children: [
      _grab(),
      _title(widget.icon, widget.title, widget.about),
      const SizedBox(height: 14),
      widget.body(_l, (l) => setState(() => _l = l)),
    ],
    actions: Row(
      children: [
        _button('Cancel', () => Navigator.pop(context), primary: false),
        const SizedBox(width: 8),
        Expanded(child: _button('Save', () => Navigator.pop(context, _l))),
      ],
    ),
  );
}

/// "Add a tile": every tile and card by what it answers. Returns the new layout.
Future<HomeLayout?> showTileGallery(
  BuildContext context, {
  required HomeLayout layout,
  required HomeItemPreview preview,
}) => showModalBottomSheet<HomeLayout>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  builder:
      (_) => _Sheet(
        layout: layout,
        icon: Icons.add_rounded,
        title: 'Add a tile',
        about: 'Each tile answers one question. Tap to add it to Home, tap again to take it off.',
        body: (l, set) => _Gallery(layout: l, onChanged: set, preview: preview),
      ),
);

/// The main number and Simple / Detailed. Returns the new layout.
Future<HomeLayout?> showMainPicker(
  BuildContext context, {
  required HomeLayout layout,
  required HomeMainPreview preview,
}) => showModalBottomSheet<HomeLayout>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  builder:
      (_) => _Sheet(
        layout: layout,
        icon: Icons.looks_one_rounded,
        title: 'Main number',
        about: 'The big number at the top of Home.',
        body: (l, set) => _MainPicker(layout: l, onChanged: set, preview: preview),
      ),
);

/// One button on the edit toolbar.
class HomeToolButton extends StatelessWidget {
  final IconData icon;
  final String? label;
  final String semantics;
  final VoidCallback? onTap;
  final bool on;
  const HomeToolButton({
    super.key,
    required this.icon,
    this.label,
    required this.semantics,
    this.onTap,
    this.on = false,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: on,
    enabled: onTap != null,
    label: semantics,
    excludeSemantics: true,
    child: SpringPress(
      onTap: onTap,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 160),
        opacity: onTap == null ? 0.35 : 1,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: AppMotion.easeOut,
          height: 44,
          constraints: const BoxConstraints(minWidth: 44),
          padding: EdgeInsets.symmetric(horizontal: label == null ? 0 : 6),
          decoration: BoxDecoration(
            color: on ? AppColors.accent : AppColors.darkCardRaised,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18, color: on ? AppColors.dark : Colors.white),
              if (label != null) ...[
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    label!,
                    maxLines: 1,
                    overflow: TextOverflow.fade,
                    softWrap: false,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: on ? AppColors.dark : Colors.white,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

/// The ink bar at the bottom while a tile or card is picked: its name and what can be done.
class HomeEditToolbar extends StatelessWidget {
  final String title;
  final String hint;
  final List<Widget> buttons;
  const HomeEditToolbar({super.key, required this.title, required this.hint, required this.buttons});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(8),
    decoration: BoxDecoration(
      color: AppColors.dark,
      borderRadius: BorderRadius.circular(26),
      boxShadow: AppShadows.soft,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Colors.white),
                ),
              ),
              Text(hint, style: const TextStyle(fontSize: 12, color: AppColors.darkMuted)),
            ],
          ),
        ),
        Row(
          children: [
            for (var i = 0; i < buttons.length; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              buttons[i] is HomeToolButton && (buttons[i] as HomeToolButton).label != null
                  ? Expanded(child: buttons[i])
                  : buttons[i],
            ],
          ],
        ),
      ],
    ),
  );
}

/// The ink bar after something is hidden: what went, and Undo to bring it back.
class HomeUndoBar extends StatelessWidget {
  final String text;
  final VoidCallback onUndo;
  const HomeUndoBar({super.key, required this.text, required this.onUndo});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(18, 8, 8, 8),
    decoration: BoxDecoration(
      color: AppColors.dark,
      borderRadius: BorderRadius.circular(26),
      boxShadow: AppShadows.soft,
    ),
    child: Row(
      children: [
        const Icon(Icons.visibility_off_rounded, size: 18, color: AppColors.darkMuted),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: Colors.white),
          ),
        ),
        HomeToolButton(icon: Icons.undo_rounded, label: 'Undo', semantics: 'Undo, show it again', on: true, onTap: onUndo),
      ],
    ),
  );
}

// ─── Edit mode: small choice sheets ─────────────────────────────────────────

/// One row in a [showHomeChoices] sheet.
typedef HomeChoice = ({IconData icon, String label, String hint});

/// A short list of choices (Home settings, the main number's Edit). Returns the picked
/// index, or null when closed.
Future<int?> showHomeChoices(
  BuildContext context, {
  required IconData icon,
  required String title,
  required String about,
  required List<HomeChoice> choices,
}) => showModalBottomSheet<int>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  builder:
      (c) => _sheetShell(
        c,
        children: [
          _grab(),
          _title(icon, title, about),
          const SizedBox(height: 14),
          for (var i = 0; i < choices.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Semantics(
                button: true,
                label: choices[i].label,
                excludeSemantics: true,
                child: SpringPress(
                  onTap: () => Navigator.pop(c, i),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
                    decoration: BoxDecoration(
                      color: AppColors.background,
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: const BoxDecoration(color: AppColors.surface, shape: BoxShape.circle),
                          child: Icon(choices[i].icon, size: 19, color: AppColors.dark),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(choices[i].label, style: AppText.rowTitle),
                              const SizedBox(height: 2),
                              Text(choices[i].hint, style: AppText.rowSub),
                            ],
                          ),
                        ),
                        const Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.muted),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
        actions: _button('Close', () => Navigator.pop(c), primary: false),
      ),
);
