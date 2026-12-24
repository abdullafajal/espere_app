/// "Save where I spend" on screen: the map of places (a small one in Activity, a full one
/// behind it), a place's entries, and the sheet that turns it on.
library;

import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart' show DateFormat, NumberFormat;
import 'package:latlong2/latlong.dart';

import '../models/transaction.dart';
import '../screens/transaction_form_screen.dart';
import '../services/home_layout.dart';
import '../services/places.dart';
import '../utils/app_toast.dart';
import '../theme/app_theme.dart';
import '../theme/motion.dart';
import 'espere_header.dart';
import 'home_cards.dart';
import 'transaction_tile.dart';
import 'ui_kit.dart';

String _money(double v, String symbol) =>
    '$symbol${NumberFormat.decimalPatternDigits(locale: 'en_IN', decimalDigits: 0).format(v.round())}';

/// The map of [groups], fitted so every place shows. Pins: one entry in the accent colour,
/// several at one place in ink with their count.
class SpendMap extends StatelessWidget {
  final List<PlaceGroup> groups;
  final String symbol;
  final bool interactive;
  final ValueChanged<PlaceGroup>? onPlace;
  final EdgeInsets fitPadding;

  const SpendMap({
    super.key,
    required this.groups,
    required this.symbol,
    this.interactive = false,
    this.onPlace,
    this.fitPadding = const EdgeInsets.fromLTRB(48, 36, 48, 30),
  });

  /// Map pictures come from OpenStreetMap's own tile server (free, no key; CARTO's light map
  /// now asks for one). One place to change the provider. Left out in tests (no network there).
  static const tiles = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

  /// OpenStreetMap's colours, calmed to sit under the pins: mostly grey, lifted toward white.
  static final ColorFilter calm = ColorFilter.matrix(_calm(saturation: 0.25, lift: 0.22));

  static List<double> _calm({required double saturation, required double lift}) {
    const lr = 0.2126, lg = 0.7152, lb = 0.0722;
    final s = saturation, k = 1 - lift, w = 255 * lift;
    List<double> row(double r, double g, double b, int i) =>
        [k * ((1 - s) * r + (i == 0 ? s : 0)), k * ((1 - s) * g + (i == 1 ? s : 0)), k * ((1 - s) * b + (i == 2 ? s : 0)), 0, w];
    return [...row(lr, lg, lb, 0), ...row(lr, lg, lb, 1), ...row(lr, lg, lb, 2), 0, 0, 0, 1, 0];
  }
  static bool showTiles = kIsWeb || !Platform.environment.containsKey('FLUTTER_TEST');

  @override
  Widget build(BuildContext context) {
    final points = [for (final g in groups) LatLng(g.latitude, g.longitude)];
    final one = points.length == 1 ||
        (points.isNotEmpty && points.every((p) => (p.latitude - points.first.latitude).abs() < 1e-4 && (p.longitude - points.first.longitude).abs() < 1e-4));
    return FlutterMap(
      // The camera is fitted when the map is made, so a new set of places (more came in, or the
      // card shows a different number) makes a new map that fits them all.
      key: ValueKey(Object.hashAll([for (final p in points) Object.hash(p.latitude, p.longitude)])),
      options: MapOptions(
        backgroundColor: AppColors.border,
        initialCenter: points.isEmpty ? const LatLng(22.5, 79) : points.first,
        initialZoom: points.isEmpty ? 4 : 14,
        initialCameraFit: points.isEmpty || one
            ? null
            : CameraFit.coordinates(coordinates: points, padding: fitPadding, maxZoom: 15),
        interactionOptions: InteractionOptions(
          flags: interactive ? InteractiveFlag.all & ~InteractiveFlag.rotate : InteractiveFlag.none,
        ),
      ),
      children: [
        // One colour filter over all the tiles (not one per tile: each is a layer of its own).
        if (showTiles)
          ColorFiltered(
            colorFilter: calm,
            child: TileLayer(
              urlTemplate: tiles,
              userAgentPackageName: 'in.espere.app',
              maxNativeZoom: 19,
            ),
          ),
        _PinLayer(groups: groups, symbol: symbol, onPlace: onPlace),
        Align(
          alignment: Alignment.bottomRight,
          child: Container(
            margin: const EdgeInsets.all(6),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(color: AppColors.card.withValues(alpha: 0.8), borderRadius: BorderRadius.circular(6)),
            child: const Text('© OpenStreetMap contributors', style: TextStyle(fontSize: 9, color: AppColors.muted)),
          ),
        ),
      ],
    );
  }
}

/// The pins, placed where they are on screen. Pins that would cover each other join the
/// biggest one ("5 · ₹4,420"): tapping that zooms in to them on the full map; zoomed in far
/// enough they come apart again.
class _PinLayer extends StatelessWidget {
  final List<PlaceGroup> groups;
  final String symbol;
  final ValueChanged<PlaceGroup>? onPlace;
  const _PinLayer({required this.groups, required this.symbol, this.onPlace});

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    final placed = <(Offset, List<PlaceGroup>)>[];
    Rect rectOf(Offset at, List<PlaceGroup> gs) =>
        Rect.fromCenter(center: at, width: PlacePin.widthOf(PlaceGroup.merge(gs), symbol), height: 30);
    for (final g in groups) {
      final at = camera.latLngToScreenOffset(LatLng(g.latitude, g.longitude));
      final i = placed.indexWhere((p) => rectOf(p.$1, p.$2).inflate(3).overlaps(rectOf(at, [g])));
      if (i < 0) {
        placed.add((at, [g]));
      } else {
        placed[i].$2.add(g);
      }
    }
    return Stack(
      clipBehavior: Clip.none,
      children: [
        // Smallest first, so the biggest sit on top.
        for (final (at, gs) in placed.reversed)
          Builder(builder: (context) {
            final pin = PlaceGroup.merge(gs);
            final w = PlacePin.widthOf(pin, symbol);
            return Positioned(
              left: at.dx - w / 2,
              top: at.dy - 17,
              width: w,
              height: 34,
              child: PlacePin(
                group: pin,
                symbol: symbol,
                onTap: onPlace == null
                    ? null
                    : gs.length == 1
                    ? () => onPlace!(gs.first)
                    : () {
                        AppHaptics.tap();
                        MapController.of(context).fitCamera(
                          CameraFit.coordinates(
                            coordinates: [for (final g in gs) LatLng(g.latitude, g.longitude)],
                            padding: const EdgeInsets.all(72),
                            maxZoom: 17,
                          ),
                        );
                      },
              ),
            );
          }),
      ],
    );
  }
}

/// A pin on the map: "₹640" in the accent colour, or "4 · ₹2,980" in ink for a place with
/// several entries.
class PlacePin extends StatelessWidget {
  final PlaceGroup group;
  final String symbol;
  final VoidCallback? onTap;
  const PlacePin({super.key, required this.group, required this.symbol, this.onTap});

  static const _style = TextStyle(
    fontFamily: AppTheme.fontFamily,
    fontSize: 12.5,
    fontWeight: FontWeight.w700,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static double widthOf(PlaceGroup g, String symbol) {
    final tp = TextPainter(text: TextSpan(text: _money(g.total, symbol), style: _style), textDirection: TextDirection.ltr)
      ..layout();
    return tp.width + (g.count > 1 ? 4 + 24 + 6 + 11 : 22) + 6;
  }

  @override
  Widget build(BuildContext context) {
    final many = group.count > 1;
    final pin = Container(
      height: 28,
      padding: EdgeInsets.only(left: many ? 3 : 10, right: 10),
      decoration: BoxDecoration(
        color: many ? AppColors.dark : AppColors.accent,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [BoxShadow(color: AppColors.dark.withValues(alpha: 0.18), blurRadius: 10, offset: const Offset(0, 3))],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (many) ...[
            Container(
              width: 22,
              height: 22,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: AppColors.accent, shape: BoxShape.circle),
              child: Text('${group.count}', style: _style.copyWith(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.dark)),
            ),
            const SizedBox(width: 6),
          ],
          Text(_money(group.total, symbol), style: _style.copyWith(color: many ? AppColors.accent : AppColors.dark)),
        ],
      ),
    );
    return Center(
      child: Semantics(
        button: onTap != null,
        label: '${group.name}, ${group.count} ${group.count == 1 ? 'entry' : 'entries'}, ${_money(group.total, symbol)} spent',
        excludeSemantics: true,
        child: onTap == null ? pin : SpringPress(onTap: onTap, child: pin),
      ),
    );
  }
}

/// The round map button beside Activity's All / Spent / Received tabs: opens the full map
/// of the entries the list shows. Same height and dark track as the tabs.
class SpendMapButton extends StatelessWidget {
  final List<TransactionModel> entries;
  final String symbol;
  final String period;
  final double size;
  const SpendMapButton({super.key, required this.entries, required this.symbol, required this.period, this.size = 56});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Where you spent: open the map',
      excludeSemantics: true,
      child: SpringPress(
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => SpendMapScreen(entries: entries, symbol: symbol, period: period)),
          );
        },
        child: Container(
          width: size,
          height: size,
          decoration: const BoxDecoration(color: AppColors.dark, shape: BoxShape.circle),
          child: Icon(Icons.map_rounded, size: 24, color: AppColors.accent),
        ),
      ),
    );
  }
}

/// Home's "Where you spent" card (Customise Home → Places): the places of this month's
/// expenses as a small map (how it comes), a list, or the one place most was spent at. Tap
/// it for the full map. With "Save where I spend" off it offers to turn it on.
class PlacesHomeCard extends StatelessWidget {
  /// The month's entries (expenses with a place are used; income never has one).
  final List<TransactionModel> entries;
  final String symbol;

  /// "December", for the full map's title line.
  final String period;
  final HomeCardConfig config;

  /// "Save where I spend" is on.
  final bool on;
  final VoidCallback? onTurnOn;

  /// The editor's and gallery's copy: nothing opens.
  final bool preview;

  const PlacesHomeCard({
    super.key,
    required this.entries,
    required this.symbol,
    required this.period,
    required this.config,
    required this.on,
    this.onTurnOn,
    this.preview = false,
  });

  /// "Delhi, Gurugram and Noida": the cities of the places, biggest first.
  static String areas(List<PlaceGroup> groups) {
    final cities = <String>[];
    for (final g in groups) {
      final c = g.name.contains(',') ? g.name.split(',').last.trim() : g.name;
      if (c.isNotEmpty && !cities.contains(c)) cities.add(c);
    }
    if (cities.length > 3) return '${cities.take(3).join(', ')} and more';
    if (cities.length < 2) return cities.join();
    return '${cities.take(cities.length - 1).join(', ')} and ${cities.last}';
  }

  void _open(BuildContext context) {
    if (preview) return;
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => SpendMapScreen(entries: entries, symbol: symbol, period: period)),
    );
  }

  /// "4 times · Food, Fun" (what the person turned on).
  String _sub(PlaceGroup g, double all) {
    final cats = <String>[];
    for (final t in g.entries) {
      if (!cats.contains(t.category.name)) cats.add(t.category.name);
    }
    return [
      if (config.on('times')) g.count == 1 ? 'Once' : '${g.count} times',
      if (config.on('share') && all > 0) '${(g.total / all * 100).round()}%',
      cats.take(2).join(', '),
    ].where((s) => s.isNotEmpty).join(' · ');
  }

  Widget _row(PlaceGroup g, double all, double top) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: const BoxDecoration(color: AppColors.surface, shape: BoxShape.circle),
          child: const Icon(Icons.place_rounded, size: 18, color: AppColors.dark),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(g.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.rowTitle),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '−${_money(g.total, symbol)}',
                    style: AppText.rowTitle.copyWith(
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              // Its share of the biggest place (the top one fills the bar).
              MiniBar(fraction: top > 0 ? g.total / top : 0),
              Text(_sub(g, all), maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.rowSub),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _off(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SectionHeader('Where you spent'),
      HomeCardBody(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: const BoxDecoration(color: AppColors.surface, shape: BoxShape.circle),
                  child: const Icon(Icons.place_rounded, size: 20, color: AppColors.dark),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('See where your money goes', style: AppText.rowTitle.copyWith(fontSize: 16)),
                      const SizedBox(height: 4),
                      Text(
                        'Save the place with each expense and this card shows them on a map. '
                        'Only with Espere on your screen, never in the background.',
                        style: AppText.rowSub.copyWith(height: 1.45),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            CardAction(label: 'Turn on Save where I spend', onTap: preview ? null : onTurnOn),
          ],
        ),
      ),
    ],
  );

  Widget _map(List<PlaceGroup> groups, double height, {Widget? empty}) => ClipRRect(
    borderRadius: BorderRadius.circular(20),
    child: SizedBox(
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(child: ExcludeSemantics(child: SpendMap(groups: groups, symbol: symbol))),
          if (empty != null) Center(child: empty),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final groups = PlaceGroup.of(entries);
    if (groups.isEmpty && !on) return _off(context);
    final all = groups.fold<double>(0, (a, g) => a + g.total);
    final count = config.count ?? 3;
    final open = groups.isEmpty ? null : () => _open(context);
    final header = SectionHeader(
      'Where you spent',
      count: groups.isEmpty ? null : groups.length,
      action: groups.isEmpty ? null : 'See map',
      onAction: open,
    );

    if (groups.isEmpty) {
      final noPlace = entries.where((t) => t.isExpense).length;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          header,
          HomeCardBody(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _map(
                  const [],
                  120,
                  empty: Container(
                    height: 32,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: AppColors.card,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: AppShadows.soft,
                    ),
                    alignment: Alignment.center,
                    child: Text('Your first place shows here', style: AppText.rowSub.copyWith(color: AppColors.text)),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
                  child: Text(
                    noPlace == 0
                        ? 'Add an expense and the place is saved with it.'
                        : 'Add an expense and the place is saved with it. '
                            '$noPlace ${noPlace == 1 ? 'expense' : 'expenses'} this month had no place.',
                    style: AppText.rowSub.copyWith(height: 1.45),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    if (config.style == 'one') {
      final g = groups.first;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          header,
          Semantics(
            button: !preview,
            label: 'You spend most at ${g.name}, ${_money(g.total, symbol)}. Open the map',
            excludeSemantics: true,
            child: SpringPress(
              onTap: preview ? null : open,
              child: HomeCardBody(
                dark: true,
                child: Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(color: AppColors.accent, shape: BoxShape.circle),
                      child: const Icon(Icons.place_rounded, size: 22, color: AppColors.dark),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('You spend most at', style: TextStyle(fontSize: 12, color: AppColors.darkMuted)),
                          const SizedBox(height: 2),
                          Text(
                            g.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Colors.white),
                          ),
                          const SizedBox(height: 2),
                          Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: '−${_money(g.total, symbol)}',
                                  style: TextStyle(color: AppColors.accent, fontWeight: FontWeight.w800),
                                ),
                                TextSpan(text: ' · ${_sub(g, all)}'),
                              ],
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.darkMuted,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    }

    final rows = groups.take(count).toList();
    final top = rows.first.total;
    if (config.style == 'list') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          header,
          HomeCardBody(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final g in rows) _row(g, all, top),
                const SizedBox(height: 6),
                CardAction(
                  label: groups.length > rows.length ? 'See all ${groups.length} on the map' : 'Open the map',
                  onTap: preview ? null : open,
                ),
              ],
            ),
          ),
        ],
      );
    }

    // Map (how it comes): the map, then the top places when "Places under the map" is on.
    final list = config.on('list');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        header,
        HomeCardBody(
          padding: const EdgeInsets.all(8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                button: !preview,
                label: 'Map of where you spent: ${groups.length} ${groups.length == 1 ? 'place' : 'places'}. Open the map',
                excludeSemantics: true,
                child: SpringPress(onTap: preview ? null : open, child: _map(groups.take(count).toList(), list ? 176 : 132)),
              ),
              if (list)
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                  child: Column(children: [for (final g in rows) _row(g, all, top)]),
                )
              else
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 10, 10, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          areas(groups),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.rowTitle.copyWith(fontSize: 13),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text('${groups.length} ${groups.length == 1 ? 'place' : 'places'}', style: AppText.rowSub),
                    ],
                  ),
                ),
              if (list)
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
                  child: CardAction(label: 'Open the map', onTap: preview ? null : open),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Turns on "Save where I spend": the intro, then the phone's question. True when it's on.
Future<bool> turnOnPlaces(BuildContext context) async {
  if (!await showPlacesIntro(context)) return false;
  final denied = await Places.ask();
  if (!context.mounted) return false;
  if (denied != null) {
    AppToast.info(
      context,
      denied == PlaceDenied.off
          ? 'Turn on Location on your phone, then try again'
          : 'Allow location for Espere to save where you spend',
    );
    if (denied == PlaceDenied.forever) Places.openSettings();
    return false;
  }
  await Places.setOn(true);
  if (context.mounted && await Places.isApproximate() && context.mounted) {
    AppToast.info(context, 'Choose Precise location for Espere to save the exact place');
    Places.openSettings();
  }
  return true;
}

/// The full map: every place, fitted, and the places listed most spent first.
class SpendMapScreen extends StatelessWidget {
  final List<TransactionModel> entries;
  final String symbol;
  final String period;
  const SpendMapScreen({super.key, required this.entries, required this.symbol, required this.period});

  @override
  Widget build(BuildContext context) {
    final groups = PlaceGroup.of(entries);
    final total = groups.fold<double>(0, (s, g) => s + g.total);
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const EspereHeader(title: 'Where you spent'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.xxl),
                child: SizedBox(
                  height: math.min(360, MediaQuery.sizeOf(context).height * 0.45),
                  child: SpendMap(
                    groups: groups,
                    symbol: symbol,
                    interactive: true,
                    onPlace: (g) => showPlaceSheet(context, g, symbol),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '$period · ${groups.length} ${groups.length == 1 ? 'place' : 'places'}',
                      style: AppText.rowTitle,
                    ),
                  ),
                  Text('−${_money(total, symbol)} spent at places', style: AppText.rowSub),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                physics: const EspereScrollPhysics(),
                padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + MediaQuery.paddingOf(context).bottom),
                children: [
                  if (groups.isEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                      child: Text(
                        'No places here yet. Turn on Save where I spend in Settings, and each expense you add keeps its place.',
                        style: AppText.rowSub,
                      ),
                    )
                  else
                    Container(
                    decoration: BoxDecoration(
                      color: AppColors.card,
                      borderRadius: BorderRadius.circular(AppRadius.xxl),
                      boxShadow: AppShadows.soft,
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        for (var i = 0; i < groups.length; i++) ...[
                          if (i > 0) const Divider(height: 1, indent: 52, endIndent: 16, color: AppColors.border),
                          _PlaceRow(rank: i + 1, group: groups[i], symbol: symbol),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlaceRow extends StatelessWidget {
  final int rank;
  final PlaceGroup group;
  final String symbol;
  const _PlaceRow({required this.rank, required this.group, required this.symbol});

  @override
  Widget build(BuildContext context) {
    return SpringPress(
      onTap: () => showPlaceSheet(context, group, symbol),
      child: Container(
        color: AppColors.card,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Row(
          children: [
            SizedBox(
              width: 24,
              child: Text('$rank', style: AppText.rowSub.copyWith(fontWeight: FontWeight.w700, color: AppColors.mutedLight)),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(group.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.rowTitle),
                  const SizedBox(height: 2),
                  Text('${group.count} ${group.count == 1 ? 'entry' : 'entries'}', style: AppText.rowSub),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text('−${_money(group.total, symbol)}', style: AppText.amount),
          ],
        ),
      ),
    );
  }
}

/// A place's entries: the place, how much was spent there and on what, then its entries
/// day by day.
Future<void> showPlaceSheet(BuildContext context, PlaceGroup g, String symbol) {
  AppHaptics.tap();
  final byCat = <String, double>{};
  for (final t in g.entries) {
    byCat[t.category.name] = (byCat[t.category.name] ?? 0) + (double.tryParse(t.amount) ?? 0);
  }
  final cats = byCat.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  final days = <(DateTime, List<TransactionModel>)>[];
  final sorted = [...g.entries]..sort((a, b) => b.date.compareTo(a.date));
  for (final t in sorted) {
    final d = DateUtils.dateOnly(t.date.toLocal());
    if (days.isEmpty || days.last.$1 != d) {
      days.add((d, [t]));
    } else {
      days.last.$2.add(t);
    }
  }
  String dayLabel(DateTime d) {
    final today = DateUtils.dateOnly(DateTime.now());
    if (d == today) return 'Today';
    if (d == today.subtract(const Duration(days: 1))) return 'Yesterday';
    return DateFormat('EEE, d MMM').format(d);
  }

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.background,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xxxl))),
    builder: (ctx) => ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.8),
      child: ListView(
        shrinkWrap: true,
        physics: const EspereScrollPhysics(),
        padding: EdgeInsets.fromLTRB(20, 10, 20, 24 + MediaQuery.paddingOf(ctx).bottom),
        children: [
          Center(
            child: Container(
              width: 40,
              height: 5,
              decoration: BoxDecoration(color: AppColors.mutedLight.withValues(alpha: 0.4), borderRadius: BorderRadius.circular(3)),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(g.name, style: AppText.rowTitle.copyWith(fontSize: 20, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 2),
                    Text('${g.count} ${g.count == 1 ? 'entry' : 'entries'}', style: AppText.rowSub),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('−${_money(g.total, symbol)}', style: AppText.amount.copyWith(fontSize: 20)),
                  const SizedBox(height: 2),
                  Text('spent here', style: AppText.rowSub),
                ],
              ),
            ],
          ),
          if (cats.length > 1) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in cats.take(4))
                  Container(
                    height: 32,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(16)),
                    child: Align(widthFactor: 1, child: Text('${c.key} ${_money(c.value, symbol)}', style: AppText.rowSub.copyWith(color: AppColors.text, fontWeight: FontWeight.w600))),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          for (final (day, items) in days)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Container(
                decoration: BoxDecoration(
                  color: AppColors.card,
                  borderRadius: BorderRadius.circular(AppRadius.xxl),
                  boxShadow: AppShadows.soft,
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    DayHeader(
                      dayLabel(day).toUpperCase(),
                      total: '−${_money(items.fold<double>(0, (s, t) => s + (double.tryParse(t.amount) ?? 0)), symbol)}',
                    ),
                    for (final t in items)
                      TransactionTile(
                        transaction: t,
                        currencySymbol: symbol,
                        card: false,
                        timeOnly: true,
                        showPlace: false, // every row here is at this place
                        onTap: () => TransactionFormScreen.show(ctx, transactionId: t.id),
                      ),
                    const SizedBox(height: 4),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

/// Before "Save where I spend" turns on: what it does and what it never does. True on
/// "Turn on".
Future<bool> showPlacesIntro(BuildContext context) async {
  Widget point(IconData icon, String title, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: const BoxDecoration(color: AppColors.surface, shape: BoxShape.circle),
              child: Icon(icon, size: 18, color: AppColors.dark),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: AppText.rowTitle),
                  const SizedBox(height: 2),
                  Text(text, style: AppText.rowSub),
                ],
              ),
            ),
          ],
        ),
      );
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.card,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xxxl))),
    builder: (ctx) => SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(24, 10, 24, 16 + MediaQuery.paddingOf(ctx).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 5,
              decoration: BoxDecoration(color: AppColors.mutedLight.withValues(alpha: 0.4), borderRadius: BorderRadius.circular(3)),
            ),
          ),
          const SizedBox(height: 20),
          Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(color: AppColors.accent, shape: BoxShape.circle),
            child: const Icon(Icons.map_rounded, size: 28, color: AppColors.dark),
          ),
          const SizedBox(height: 16),
          const Text(
            'See where your money goes',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.4, color: AppColors.text),
          ),
          const SizedBox(height: 8),
          Text(
            'When you add an expense, Espere saves the place. Activity then shows your spending on a map.',
            style: AppText.rowSub.copyWith(fontSize: 14.5, height: 1.45),
          ),
          const SizedBox(height: 18),
          point(Icons.schedule_rounded, 'Only with Espere on your screen', 'When you add an expense, when you open Espere after a payment it added for you, or when you tap Save place on its notification. Never in the background.'),
          point(Icons.close_rounded, 'Take it off any entry', 'Tap the cross on the place when you add or change an entry.'),
          point(Icons.shield_rounded, 'Just for you', 'Friends in a split never see where you were.'),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            height: 56,
            child: ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Turn on')),
          ),
          const SizedBox(height: 4),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Not now')),
          ),
        ],
      ),
    ),
  );
  return ok ?? false;
}
