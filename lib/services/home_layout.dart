/// The Home layout each person sets: which cards show, in what order, each card's style
/// and which pieces of data it shows. Saved on the phone (no server change).
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One look a card can take (a chart, a bar, a list, a number…).
class HomeCardStyle {
  final String id;
  final String name;
  final IconData icon;
  const HomeCardStyle(this.id, this.name, this.icon);
}

/// One piece of data a card can show or hide.
class HomeCardField {
  final String id;
  final String name;
  final String about;
  final bool on;
  const HomeCardField(this.id, this.name, this.about, {this.on = true});
}

/// Everything a Home card can be: its styles, the data it can show, and list lengths.
class HomeCardSpec {
  final String id;
  final String name;
  final String about;
  final IconData icon;
  final List<HomeCardStyle> styles;
  final List<HomeCardField> fields;
  final List<int> counts;
  final int? count;

  const HomeCardSpec({
    required this.id,
    required this.name,
    required this.about,
    required this.icon,
    this.styles = const [],
    this.fields = const [],
    this.counts = const [],
    this.count,
  });
}

/// One card on Home as the person set it up.
class HomeCardConfig {
  final String id;
  final String style;
  final Map<String, bool> show;
  final int? count;

  const HomeCardConfig({required this.id, required this.style, this.show = const {}, this.count});

  HomeCardSpec get spec => HomeLayout.spec(id)!;

  /// Whether [field] is on (falls back to the card's default).
  bool on(String field) =>
      show[field] ?? spec.fields.firstWhere((f) => f.id == field, orElse: () => HomeCardField(field, '', '')).on;

  HomeCardConfig copyWith({String? style, Map<String, bool>? show, int? count}) =>
      HomeCardConfig(id: id, style: style ?? this.style, show: show ?? this.show, count: count ?? this.count);

  HomeCardConfig toggled(String field) => copyWith(show: {...show, field: !on(field)});

  Map<String, dynamic> toJson() => {'id': id, 'style': style, 'show': show, if (count != null) 'count': count};

  static HomeCardConfig? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id']?.toString();
    final spec = id == null ? null : HomeLayout.spec(id);
    if (spec == null) return null;
    final style = j['style']?.toString() ?? '';
    final show = <String, bool>{};
    if (j['show'] is Map) {
      (j['show'] as Map).forEach((k, v) {
        if (v is bool && spec.fields.any((f) => f.id == k)) show[k.toString()] = v;
      });
    }
    final count = j['count'] is int ? j['count'] as int : null;
    return HomeCardConfig(
      id: spec.id,
      style: spec.styles.any((s) => s.id == style) ? style : (spec.styles.isEmpty ? '' : spec.styles.first.id),
      show: show,
      count: spec.counts.contains(count) ? count : spec.count,
    );
  }

  String get _key => jsonEncode({
    's': style,
    'c': count,
    'f': [for (final f in spec.fields) on(f.id)],
  });
}

/// The top card (Month / Week / Today) as the person set it up.
class HomeTopConfig {
  /// 'ink' (dark, as it comes) or 'white'.
  final String color;

  /// 'full', or 'compact': the number, the chips and one bar.
  final String size;

  /// Which tabs the card has (0 Month, 1 Week, 2 Today), in that order; at least one.
  final List<int> views;

  /// Month's big number: perday, left, today, spent or kept.
  final String number;

  /// Month's picture: share (the left/spent bar), line, bars or none.
  final String picture;

  /// Month's tiles (up to 3): spent, kept, byend, left, avg, vs, income.
  final List<String> tiles;
  final bool leftChip;
  final bool paceChip;

  /// Week: 'bars' or 'dots'; the daily-share line, the week's bar, against the week before.
  final String weekStyle;
  final bool weekShare;
  final bool weekBar;
  final bool weekVs;

  /// Today: the bar, the day's timeline of buys, the Done for today button.
  final bool todayBar;
  final bool todayLine;
  final bool todayDone;

  const HomeTopConfig({
    this.color = 'ink',
    this.size = 'full',
    this.views = const [0, 1, 2],
    this.number = 'perday',
    this.picture = 'share',
    this.tiles = const ['spent', 'kept', 'byend'],
    this.leftChip = true,
    this.paceChip = true,
    this.weekStyle = 'bars',
    this.weekShare = true,
    this.weekBar = true,
    this.weekVs = true,
    this.todayBar = true,
    this.todayLine = true,
    this.todayDone = true,
  });

  static const colors = [
    HomeCardStyle('ink', 'Ink', Icons.dark_mode_rounded),
    HomeCardStyle('white', 'White', Icons.light_mode_rounded),
  ];
  static const sizes = [
    HomeCardStyle('full', 'Full', Icons.crop_portrait_rounded),
    HomeCardStyle('compact', 'Compact', Icons.crop_7_5_rounded),
  ];
  static const numbers = [
    HomeCardStyle('perday', 'A day from now', Icons.event_repeat_rounded),
    HomeCardStyle('left', 'Left this month', Icons.account_balance_wallet_rounded),
    HomeCardStyle('today', 'Free today', Icons.today_rounded),
    HomeCardStyle('spent', 'Spent', Icons.shopping_bag_rounded),
    HomeCardStyle('kept', 'Kept', Icons.savings_rounded),
  ];
  static const pictures = [
    HomeCardStyle('share', 'Left / spent bar', Icons.linear_scale_rounded),
    HomeCardStyle('line', 'Pace line', Icons.show_chart_rounded),
    HomeCardStyle('bars', 'Day bars', Icons.bar_chart_rounded),
    HomeCardStyle('none', 'None', Icons.block_rounded),
  ];
  static const tileChoices = [
    HomeCardStyle('spent', 'Spent', Icons.shopping_bag_rounded),
    HomeCardStyle('kept', 'Kept so far', Icons.savings_rounded),
    HomeCardStyle('byend', 'By month end', Icons.flag_rounded),
    HomeCardStyle('left', 'Left', Icons.account_balance_wallet_rounded),
    HomeCardStyle('avg', 'Daily average', Icons.functions_rounded),
    HomeCardStyle('vs', 'Against last month', Icons.compare_arrows_rounded),
    HomeCardStyle('income', 'Income', Icons.payments_rounded),
  ];
  static const weekStyles = [
    HomeCardStyle('bars', 'Bars', Icons.bar_chart_rounded),
    HomeCardStyle('dots', 'Dots', Icons.radio_button_checked_rounded),
  ];
  static const maxTiles = 3;

  bool get compact => size == 'compact';
  bool get white => color == 'white';

  HomeTopConfig copyWith({
    String? color,
    String? size,
    List<int>? views,
    String? number,
    String? picture,
    List<String>? tiles,
    bool? leftChip,
    bool? paceChip,
    String? weekStyle,
    bool? weekShare,
    bool? weekBar,
    bool? weekVs,
    bool? todayBar,
    bool? todayLine,
    bool? todayDone,
  }) => HomeTopConfig(
    color: color ?? this.color,
    size: size ?? this.size,
    views: views ?? this.views,
    number: number ?? this.number,
    picture: picture ?? this.picture,
    tiles: tiles ?? this.tiles,
    leftChip: leftChip ?? this.leftChip,
    paceChip: paceChip ?? this.paceChip,
    weekStyle: weekStyle ?? this.weekStyle,
    weekShare: weekShare ?? this.weekShare,
    weekBar: weekBar ?? this.weekBar,
    weekVs: weekVs ?? this.weekVs,
    todayBar: todayBar ?? this.todayBar,
    todayLine: todayLine ?? this.todayLine,
    todayDone: todayDone ?? this.todayDone,
  );

  /// Turns a tab on or off (the last one can't go).
  HomeTopConfig withView(int v, bool on) {
    final next = {...views};
    on ? next.add(v) : next.remove(v);
    if (next.isEmpty) return this;
    return copyWith(
      views: [
        for (var i = 0; i < 3; i++)
          if (next.contains(i)) i,
      ],
    );
  }

  /// Adds or removes a tile (no more than [maxTiles]).
  HomeTopConfig withTile(String id) {
    if (tiles.contains(id)) return copyWith(tiles: [...tiles]..remove(id));
    if (tiles.length >= maxTiles) return this;
    return copyWith(tiles: [...tiles, id]);
  }

  Map<String, dynamic> toJson() => {
    'color': color,
    'size': size,
    'views': views,
    'number': number,
    'picture': picture,
    'tiles': tiles,
    'leftChip': leftChip,
    'paceChip': paceChip,
    'weekStyle': weekStyle,
    'weekShare': weekShare,
    'weekBar': weekBar,
    'weekVs': weekVs,
    'todayBar': todayBar,
    'todayLine': todayLine,
    'todayDone': todayDone,
  };

  static String _pick(Object? v, List<HomeCardStyle> from, String def) =>
      from.any((s) => s.id == v) ? v as String : def;

  static HomeTopConfig fromJson(Object? j) {
    const d = HomeTopConfig();
    if (j is! Map) return d;
    bool b(String k, bool def) => j[k] is bool ? j[k] as bool : def;
    final views =
        j['views'] is List
            ? {
              for (final v in j['views'] as List)
                if (v is int && v >= 0 && v <= 2) v,
            }.toList()
            : [...d.views];
    views.sort();
    final tiles =
        j['tiles'] is List
            ? {
              for (final t in j['tiles'] as List)
                if (tileChoices.any((c) => c.id == t)) t as String,
            }.take(maxTiles).toList()
            : d.tiles;
    return HomeTopConfig(
      color: _pick(j['color'], colors, d.color),
      size: _pick(j['size'], sizes, d.size),
      views: views.isEmpty ? d.views : views,
      number: _pick(j['number'], numbers, d.number),
      picture: _pick(j['picture'], pictures, d.picture),
      tiles: tiles,
      leftChip: b('leftChip', d.leftChip),
      paceChip: b('paceChip', d.paceChip),
      weekStyle: _pick(j['weekStyle'], weekStyles, d.weekStyle),
      weekShare: b('weekShare', d.weekShare),
      weekBar: b('weekBar', d.weekBar),
      weekVs: b('weekVs', d.weekVs),
      todayBar: b('todayBar', d.todayBar),
      todayLine: b('todayLine', d.todayLine),
      todayDone: b('todayDone', d.todayDone),
    );
  }

  String get key => jsonEncode(toJson());
}

/// The greeting at the top of Home and the Add expense row under the top card.
class HomeBarsConfig {
  /// Header: the "Good afternoon" line, and the name: 'full', 'first' or 'none'.
  final bool greeting;
  final String name;

  /// Add expense row: 'wide' (Add expense + scan), 'pair' (Add expense and Scan receipt,
  /// side by side), 'add' (only Add expense) or 'slim' (a lower row with scan).
  final String add;

  const HomeBarsConfig({this.greeting = true, this.name = 'full', this.add = 'wide'});

  static const names = [
    HomeCardStyle('full', 'Full name', Icons.badge_rounded),
    HomeCardStyle('first', 'First name', Icons.person_rounded),
    HomeCardStyle('none', 'No name', Icons.person_off_rounded),
  ];
  static const adds = [
    HomeCardStyle('wide', 'Add + scan', Icons.add_box_rounded),
    HomeCardStyle('pair', 'Two buttons', Icons.view_column_rounded),
    HomeCardStyle('add', 'Only Add', Icons.add_circle_rounded),
    HomeCardStyle('slim', 'Slim', Icons.horizontal_rule_rounded),
  ];

  HomeBarsConfig copyWith({bool? greeting, String? name, String? add}) =>
      HomeBarsConfig(greeting: greeting ?? this.greeting, name: name ?? this.name, add: add ?? this.add);

  Map<String, dynamic> toJson() => {'greeting': greeting, 'name': name, 'add': add};

  static HomeBarsConfig fromJson(Object? j) {
    const d = HomeBarsConfig();
    if (j is! Map) return d;
    return HomeBarsConfig(
      greeting: j['greeting'] is bool ? j['greeting'] as bool : d.greeting,
      name: HomeTopConfig._pick(j['name'], names, d.name),
      add: HomeTopConfig._pick(j['add'], adds, d.add),
    );
  }

  String get key => jsonEncode(toJson());
}

/// One number tile on Home: a question it answers, and its group in the "Add a tile" gallery.
class HomeTileSpec {
  final String id;
  final String group;
  final IconData icon;
  final String name;
  final String question;

  /// Lime tiles: the saving ones that should feel like good news.
  final bool lime;
  const HomeTileSpec(this.id, this.group, this.icon, this.name, this.question, {this.lime = false});
}

/// One thing on the Home board: a number tile (small or wide) or a card (short or full).
class HomeItem {
  /// The tile's id, or null for a card.
  final String? tile;

  /// The card, or null for a tile.
  final HomeCardConfig? block;

  /// Wide or large (tiles) or full (cards).
  final bool big;

  /// A tile at its largest: the whole row, taller, with a bigger chart. Always [big] too, so
  /// anything that only knows small / wide treats it as wide.
  final bool large;

  const HomeItem.tile(String this.tile, {bool big = false, this.large = false}) : big = big || large, block = null;
  const HomeItem.block(HomeCardConfig this.block, {this.big = false}) : tile = null, large = false;

  bool get isTile => tile != null;
  String get id => tile ?? block!.id;
  String get name => isTile ? HomeLayout.tileSpec(tile!)!.name : block!.spec.name;

  /// 0 small / short, 1 wide / full, 2 large (tiles only).
  int get size => large ? 2 : (big ? 1 : 0);

  /// The biggest size this item can take.
  int get maxSize => isTile ? 2 : 1;

  /// The same item at [size] (clamped); a card takes its short or full look.
  HomeItem sized(int size) {
    final s = size.clamp(0, maxSize);
    return isTile
        ? HomeItem.tile(tile!, big: s >= 1, large: s == 2)
        : HomeItem.block(HomeLayout.blockConfig(block!.id, s == 1), big: s == 1);
  }

  /// The same item the other size (small ↔ wide, short ↔ full).
  HomeItem resized() => sized(big ? 0 : 1);

  /// What the size is called, and what it shows.
  static String sizeName(bool tile, int size) =>
      tile ? const ['Small', 'Wide', 'Large'][size.clamp(0, 2)] : (size >= 1 ? 'Full' : 'Short');

  static String sizeWhat(bool tile, int size) =>
      tile
          ? const ['Half a row', 'Whole row, with a chart', 'Whole row, big chart'][size.clamp(0, 2)]
          : (size >= 1 ? 'Everything on the card' : 'Just the main line');

  Map<String, dynamic> toJson() =>
      isTile
          ? {'t': 'tile', 'id': tile, 'big': big, if (large) 'size': 2}
          : {'t': 'block', 'big': big, 'card': block!.toJson()};

  static HomeItem? fromJson(Object? j) {
    if (j is! Map) return null;
    final big = j['big'] == true;
    if (j['t'] == 'tile') {
      final id = j['id']?.toString();
      return id != null && HomeLayout.tileSpec(id) != null
          ? HomeItem.tile(id, big: big, large: j['size'] == 2)
          : null;
    }
    final c = HomeCardConfig.fromJson(j['card']);
    return c == null ? null : HomeItem.block(c, big: big);
  }

  String get _key => jsonEncode({'t': tile, 'b': big, 'l': large, 'c': block?._key});
}

/// How the board lays out: two small tiles side by side share a row; a small tile next to
/// anything else sits alone (half a row), wide and large tiles and cards take the whole row.
/// Where things go is up to the person: they drag them.
class HomeBoardRows {
  HomeBoardRows._();

  static bool _small(HomeItem it) => it.isTile && !it.big;

  /// The rows, as lists of item indexes (one or two).
  static List<List<int>> of(List<HomeItem> items) {
    final out = <List<int>>[];
    for (var i = 0; i < items.length; i++) {
      if (_small(items[i]) && i + 1 < items.length && _small(items[i + 1])) {
        out.add([i, i + 1]);
        i++;
      } else {
        out.add([i]);
      }
    }
    return out;
  }

  /// The order an older Home showed in: back then a later small tile filled the gap left
  /// before a wide tile or a card. Putting the pairs next to each other keeps the same look.
  static List<HomeItem> packed(List<HomeItem> items) {
    final out = <List<int>>[];
    int? waiting;
    for (var i = 0; i < items.length; i++) {
      if (_small(items[i])) {
        if (waiting != null) {
          out[waiting].add(i);
          waiting = null;
        } else {
          out.add([i]);
          waiting = out.length - 1;
        }
      } else {
        out.add([i]);
      }
    }
    return [for (final r in out) for (final i in r) items[i]];
  }
}

/// A ready-made Home picked in the first-time setup: what it's for, the main number and the board.
class HomePack {
  final String id;
  final String name;
  final String about;
  final IconData icon;
  final String main;
  final List<HomeItem> items;
  const HomePack(this.id, this.name, this.about, this.icon, this.main, this.items);

  HomeLayout get layout =>
      HomeLayout(top: HomeTopConfig(number: main), items: HomeBoardRows.packed(items), setUp: true);
}

class HomeLayout {
  /// Which view the top card opens on: 0 Month, 1 Week, 2 Today.
  final int lens;
  final HomeTopConfig top;
  final HomeBarsConfig bars;

  /// The board under Add expense: number tiles and cards, in order.
  final List<HomeItem> items;

  /// Whether the person has been through the setup (or changed Home before), so the
  /// "Set up your Home" invite no longer shows.
  final bool setUp;

  /// Locked in Settings: Home can't be edited (no press and hold, no Edit Home).
  final bool locked;

  const HomeLayout({
    this.lens = 0,
    required this.items,
    this.top = const HomeTopConfig(),
    this.bars = const HomeBarsConfig(),
    this.setUp = false,
    this.locked = false,
  });

  /// The view the top card opens on, among the tabs it has.
  int get opensOn => top.views.contains(lens) ? lens : top.views.first;

  /// The cards on the board, in order.
  List<HomeCardConfig> get cards => [
    for (final i in items)
      if (i.block != null) i.block!,
  ];

  /// Simple: the main number with one bar. Detailed: Month / Week / Today with tiles.
  bool get simple => top.compact;

  HomeLayout withSimple(bool on) =>
      copyWith(top: on ? top.copyWith(size: 'compact', views: [0]) : top.copyWith(size: 'full', views: [0, 1, 2]));

  static const _key = 'home_layout';

  static const tiles = <HomeTileSpec>[
    HomeTileSpec('dailyavg', 'Spending', Icons.functions_rounded, 'Daily average', 'How much do I spend a day?'),
    HomeTileSpec('today', 'Spending', Icons.today_rounded, 'Spent today', 'What did I spend today?'),
    HomeTileSpec('week', 'Spending', Icons.view_week_rounded, 'This week', 'How is this week going?'),
    HomeTileSpec(
      'month',
      'Spending',
      Icons.calendar_month_rounded,
      'Spent this month',
      'What have I spent this month?',
    ),
    HomeTileSpec(
      'vslast',
      'Spending',
      Icons.compare_arrows_rounded,
      'Vs last month',
      'Am I spending less than before?',
    ),
    HomeTileSpec('biggest', 'Spending', Icons.trending_up_rounded, 'Biggest spend', 'What was my biggest buy?'),
    HomeTileSpec('topcat', 'Spending', Icons.donut_small_rounded, 'Most spent on', 'Where does most of it go?'),
    HomeTileSpec('nospend', 'Spending', Icons.block_rounded, 'No-spend days', 'How many days did I spend nothing?'),
    HomeTileSpec('kept', 'Saving', Icons.savings_rounded, 'Kept this month', 'Am I saving this month?', lime: true),
    HomeTileSpec(
      'avgsave',
      'Saving',
      Icons.stacked_line_chart_rounded,
      'Average saving',
      'How much do I save a month?',
    ),
    HomeTileSpec(
      'year',
      'Saving',
      Icons.event_available_rounded,
      'Saved this year',
      'How much did I save this year?',
      lime: true,
    ),
    HomeTileSpec('best', 'Saving', Icons.emoji_events_rounded, 'Best month', 'When did I save the most?'),
    HomeTileSpec('rate', 'Saving', Icons.percent_rounded, 'Saving rate', 'What part of my income do I keep?'),
    HomeTileSpec(
      'streak',
      'Saving',
      Icons.local_fire_department_rounded,
      'Days under share',
      'How often do I stay under?',
    ),
    HomeTileSpec(
      'left',
      'Money',
      Icons.account_balance_wallet_rounded,
      'Left this month',
      'What is left of my income?',
    ),
    HomeTileSpec('perday', 'Money', Icons.event_repeat_rounded, 'You can spend', 'How much can I spend a day?'),
    HomeTileSpec('income', 'Money', Icons.payments_rounded, 'Income', 'What came in this month?'),
    HomeTileSpec('getback', 'Friends', Icons.call_received_rounded, 'You get back', 'What do friends owe me?'),
    HomeTileSpec('owe', 'Friends', Icons.call_made_rounded, 'You owe', 'What do I owe?'),
    HomeTileSpec('topplace', 'Places', Icons.place_rounded, 'Most spent at', 'Where do I spend most?'),
    HomeTileSpec('placecount', 'Places', Icons.map_rounded, 'Places this month', 'How many places did I spend at?'),
  ];

  /// The gallery's groups, each with the question it answers.
  static const groups = <(String, String, IconData)>[
    ('Spending', 'How much do I spend?', Icons.shopping_bag_rounded),
    ('Saving', 'Am I saving?', Icons.savings_rounded),
    ('Money', 'What do I have left?', Icons.account_balance_wallet_rounded),
    ('Friends', 'Who owes whom?', Icons.group_rounded),
    ('Places', 'Where do I spend?', Icons.place_rounded),
  ];

  /// Cards that sit in a question's tab of the gallery (not in Lists).
  static const groupCards = <String, List<String>>{
    'Places': ['places'],
  };

  static HomeTileSpec? tileSpec(String id) {
    for (final t in tiles) {
      if (t.id == id) return t;
    }
    return null;
  }

  /// The main number (the top card), as picked in the setup and the editor.
  static const mains = <HomeCardStyle>[
    HomeCardStyle('perday', 'A day from now', Icons.event_repeat_rounded),
    HomeCardStyle('today', 'Free today', Icons.today_rounded),
    HomeCardStyle('left', 'Left this month', Icons.account_balance_wallet_rounded),
    HomeCardStyle('kept', 'Kept this month', Icons.savings_rounded),
    HomeCardStyle('spent', 'Spent this month', Icons.shopping_bag_rounded),
  ];

  static const specs = <HomeCardSpec>[
    HomeCardSpec(
      id: 'categories',
      name: 'Where it\'s going',
      about: 'Spending by category, with budgets',
      icon: Icons.donut_small_rounded,
      styles: [
        HomeCardStyle('list', 'List', Icons.format_list_bulleted_rounded),
        HomeCardStyle('bar', 'One bar', Icons.view_week_rounded),
        HomeCardStyle('tiles', 'Tiles', Icons.grid_view_rounded),
      ],
      fields: [
        HomeCardField('budget', 'Against budget', 'Bar and what\'s left of each budget'),
        HomeCardField('share', 'Share of spending', 'Food is 39% of what you spent'),
        HomeCardField('amount', 'Amount spent', 'How much went to each'),
      ],
      counts: [3, 4, 5],
      count: 5,
    ),
    HomeCardSpec(
      id: 'pace',
      name: 'Month pace',
      about: 'How the month is going against an even pace',
      icon: Icons.show_chart_rounded,
      styles: [
        HomeCardStyle('line', 'Line', Icons.show_chart_rounded),
        HomeCardStyle('bars', 'Day bars', Icons.bar_chart_rounded),
        HomeCardStyle('summary', 'Summary', Icons.notes_rounded),
      ],
      fields: [
        HomeCardField('even', 'Even pace', 'Where you\'d be spending evenly'),
        HomeCardField('last', 'Last month', 'Last month for the same days'),
        HomeCardField('pace', 'Under or over pace', 'How far from an even pace you are'),
        HomeCardField('vs', 'Against last month', 'More or less than last month by now'),
        HomeCardField('forecast', 'By the end of the month', 'What\'s left if you keep this pace', on: false),
      ],
    ),
    HomeCardSpec(
      id: 'week',
      name: 'This week',
      about: 'The last seven days against your daily share',
      icon: Icons.view_week_rounded,
      styles: [
        HomeCardStyle('bars', 'Bars', Icons.bar_chart_rounded),
        HomeCardStyle('dots', 'Dots', Icons.radio_button_checked_rounded),
        HomeCardStyle('bar', 'One bar', Icons.linear_scale_rounded),
      ],
      fields: [
        HomeCardField('share', 'Daily share', 'The line each day is measured against'),
        HomeCardField('vs', 'Against the week before', 'More or less than the 7 days before'),
      ],
    ),
    HomeCardSpec(
      id: 'calendar',
      name: 'Month calendar',
      about: 'Every day of the month at a glance',
      icon: Icons.calendar_month_rounded,
      styles: [
        HomeCardStyle('dots', 'Under / over', Icons.radio_button_checked_rounded),
        HomeCardStyle('amount', 'By amount', Icons.gradient_rounded),
      ],
      fields: [
        HomeCardField('dates', 'Dates', '1, 2, 3… on the days'),
        HomeCardField('legend', 'What the colours mean', 'One line under it'),
      ],
    ),
    HomeCardSpec(
      id: 'keep',
      name: 'Keep more',
      about: 'What you kept and the days you stayed under',
      icon: Icons.savings_rounded,
      fields: [
        HomeCardField('jar', 'Kept jar', 'What you didn\'t spend of your daily share'),
        HomeCardField('skips', 'Quick skips', 'One tap for a buy you skipped'),
        HomeCardField('streak', 'Days under your share', 'The days you stayed under'),
      ],
    ),
    HomeCardSpec(
      id: 'split',
      name: 'Split',
      about: 'What friends owe you, and you owe',
      icon: Icons.group_rounded,
      styles: [
        HomeCardStyle('tiles', 'Two tiles', Icons.view_agenda_rounded),
        HomeCardStyle('net', 'One number', Icons.looks_one_rounded),
      ],
      fields: [HomeCardField('names', 'Group names', 'Which groups the money is in')],
    ),
    HomeCardSpec(
      id: 'recent',
      name: 'Recent',
      about: 'Your latest entries',
      icon: Icons.receipt_long_rounded,
      styles: [
        HomeCardStyle('day', 'By day', Icons.calendar_view_day_rounded),
        HomeCardStyle('compact', 'Compact', Icons.view_headline_rounded),
      ],
      fields: [HomeCardField('totals', 'Day totals', 'What each day came to')],
      counts: [3, 6, 10],
      count: 6,
    ),
    HomeCardSpec(
      id: 'insights',
      name: 'Worth knowing',
      about: 'A few cards on what matters most right now',
      icon: Icons.lightbulb_rounded,
      styles: [
        HomeCardStyle('deck', 'Swipe deck', Icons.style_rounded),
        HomeCardStyle('list', 'List', Icons.view_agenda_rounded),
      ],
      fields: [
        HomeCardField('budget', 'Budget gone over', 'The budget that went furthest over'),
        HomeCardField('vs', 'Against last month', 'More or less than last month by now'),
        HomeCardField('byend', 'By the end of the month', 'What\'s left if you keep this pace'),
        HomeCardField('habit', 'Habit', 'What you buy most often'),
        HomeCardField('small', 'Small buys', 'Little buys that add up'),
        HomeCardField('challenge', 'This week\'s challenge', 'A target a little under your usual week'),
      ],
      counts: [2, 4, 6],
      count: 6,
    ),
    placesSpec,
  ];

  /// Where you spent: the map of the places expenses were saved at (Settings → Save where I
  /// spend). Map is how it comes.
  static const placesSpec = HomeCardSpec(
    id: 'places',
    name: 'Where you spent',
    about: 'A map of the places you spent this month',
    icon: Icons.map_rounded,
    styles: [
      HomeCardStyle('map', 'Map', Icons.map_rounded),
      HomeCardStyle('list', 'List', Icons.format_list_bulleted_rounded),
      HomeCardStyle('one', 'One place', Icons.place_rounded),
    ],
    fields: [
      HomeCardField('list', 'Places under the map', 'The top places listed below it'),
      HomeCardField('times', 'How many times', 'Cyber Hub · 4 times'),
      HomeCardField('share', 'Share of spending at places', '35% of what you spent at places', on: false),
    ],
    counts: [3, 5, 7],
    count: 3,
  );

  static HomeCardSpec? spec(String id) {
    for (final s in specs) {
      if (s.id == id) return s;
    }
    return null;
  }

  /// A card with its defaults, changed by whatever is given.
  static HomeCardConfig card(String id, {String? style, Map<String, bool> show = const {}, int? count}) {
    final s = spec(id)!;
    return HomeCardConfig(
      id: id,
      style: style ?? (s.styles.isEmpty ? '' : s.styles.first.id),
      show: show,
      count: count ?? s.count,
    );
  }

  /// A card's short look (a glance) or full look (everything it has).
  static HomeCardConfig blockConfig(String id, bool full) => switch (id) {
    'recent' => card('recent', style: full ? 'day' : 'compact', count: full ? 6 : 3),
    'categories' => card('categories', style: full ? 'list' : 'bar', count: full ? 5 : 3),
    'split' => card('split', style: full ? 'tiles' : 'net'),
    'insights' => card('insights', count: full ? 6 : 2),
    'keep' => card('keep', show: full ? const {} : const {'skips': false, 'streak': false}),
    'pace' => card('pace', style: full ? 'line' : 'summary'),
    'week' => card('week', style: full ? 'bars' : 'dots'),
    'calendar' => card('calendar', style: full ? 'amount' : 'dots', show: full ? const {} : const {'legend': false}),
    'places' => card('places', style: 'map', show: full ? const {} : const {'list': false}),
    _ => card(id),
  };

  static HomeItem tile(String id, {bool wide = false}) => HomeItem.tile(id, big: wide);
  static HomeItem block(String id, {bool full = false}) => HomeItem.block(blockConfig(id, full), big: full);

  /// Home as it comes: a few everyday numbers, where it's going and recent.
  static HomeLayout get standard => HomeLayout(
    items: [
      tile('dailyavg'),
      tile('avgsave'),
      tile('year', wide: true),
      tile('month'),
      tile('left'),
      block('categories'),
      block('recent'),
      block('insights'),
    ],
  );

  /// The ready-made Homes the setup starts from.
  static List<HomePack> get packs => [
    HomePack('track', 'Track my spending', 'See what goes out', Icons.receipt_long_rounded, 'today', [
      tile('dailyavg'),
      tile('week'),
      tile('vslast', wide: true),
      block('recent'),
      block('categories'),
    ]),
    HomePack('save', 'Save more', 'Spend less, watch what you keep', Icons.savings_rounded, 'kept', [
      tile('avgsave', wide: true),
      tile('year'),
      tile('streak'),
      tile('dailyavg'),
      tile('nospend'),
      block('recent'),
    ]),
    HomePack('split', 'Split with friends', 'Trips, flatmates, dinners', Icons.group_rounded, 'left', [
      tile('getback'),
      tile('owe'),
      block('split', full: true),
      block('recent'),
    ]),
    HomePack('all', 'A bit of everything', 'Spending, saving and friends', Icons.apps_rounded, 'perday', [
      tile('dailyavg'),
      tile('avgsave'),
      tile('year', wide: true),
      tile('getback'),
      tile('month'),
      block('recent'),
      block('categories'),
    ]),
  ];

  HomeLayout copyWith({
    int? lens,
    List<HomeItem>? items,
    HomeTopConfig? top,
    HomeBarsConfig? bars,
    bool? setUp,
    bool? locked,
  }) => HomeLayout(
    lens: lens ?? this.lens,
    items: items ?? this.items,
    top: top ?? this.top,
    bars: bars ?? this.bars,
    setUp: setUp ?? this.setUp,
    locked: locked ?? this.locked,
  );

  bool has(String id) => items.any((i) => i.id == id);

  /// Adds the tile or card at the end, or takes it off when it's already there.
  HomeLayout toggled(HomeItem item) =>
      has(item.id) ? copyWith(items: items.where((i) => i.id != item.id).toList()) : copyWith(items: [...items, item]);

  bool sameAs(HomeLayout o) =>
      lens == o.lens &&
      setUp == o.setUp &&
      locked == o.locked &&
      top.key == o.top.key &&
      bars.key == o.bars.key &&
      items.length == o.items.length &&
      [for (var i = 0; i < items.length; i++) items[i]._key == o.items[i]._key].every((x) => x);

  Map<String, dynamic> toJson() => {
    'v': 3,
    'lens': lens,
    'items': [for (final i in items) i.toJson()],
    'top': top.toJson(),
    'bars': bars.toJson(),
    'setUp': setUp,
    if (locked) 'locked': true,
  };

  static HomeLayout fromJson(Object? j) {
    if (j is! Map) return standard;
    final seen = <String>{};
    final items = <HomeItem>[];
    if (j['items'] is List) {
      for (final x in j['items'] as List) {
        final i = HomeItem.fromJson(x);
        if (i != null && seen.add(i.id)) items.add(i);
      }
    } else if (j['cards'] is List) {
      // Saved before the board: each card keeps its look, as a full card.
      for (final c in j['cards'] as List) {
        final cfg = HomeCardConfig.fromJson(c);
        if (cfg != null && seen.add(cfg.id)) items.add(HomeItem.block(cfg, big: true));
      }
    } else {
      return standard;
    }
    final lens = j['lens'] is int ? (j['lens'] as int).clamp(0, 2) : 0;
    return HomeLayout(
      lens: lens,
      // Saved before tiles were dragged: keep the rows it showed.
      items: (j['v'] is int && (j['v'] as int) >= 3) ? items : HomeBoardRows.packed(items),
      top: HomeTopConfig.fromJson(j['top']),
      bars: HomeBarsConfig.fromJson(j['bars']),
      // A Home changed before the board came counts as set up.
      setUp: j['items'] is List ? j['setUp'] == true : true,
      locked: j['locked'] == true,
    );
  }

  static Future<HomeLayout> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_key);
      if (raw == null) return standard;
      return fromJson(jsonDecode(raw));
    } catch (_) {
      return standard;
    }
  }

  /// Called with what was just saved (with its time, `t`), to keep a copy on the server.
  static Future<void> Function(Map<String, dynamic> saved)? onSaved;

  /// Saves on the phone (with the time, so the newer of phone and server wins) and, when
  /// [sync] is on, sends it to the server too.
  Future<void> save({bool sync = true}) async {
    final j = {...toJson(), 't': DateTime.now().millisecondsSinceEpoch};
    await saveRaw(j);
    if (sync) {
      try {
        await onSaved?.call(j);
      } catch (_) {}
    }
  }

  /// What is saved on the phone, as stored (null when nothing is).
  static Future<Map<String, dynamic>?> loadRaw() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_key);
      if (raw == null) return null;
      final j = jsonDecode(raw);
      return j is Map ? Map<String, dynamic>.from(j) : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveRaw(Map<String, dynamic> j) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode(j));
  }

  /// Takes the phone's copy off (on log out: the next person starts from their own Home).
  static Future<void> clear() async {
    final p = await SharedPreferences.getInstance();
    await p.remove(_key);
  }
}
