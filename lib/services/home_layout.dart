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
            : d.views;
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

/// A ready-made Home.
class HomePreset {
  final String id;
  final String name;
  final String about;
  final IconData icon;
  final HomeLayout layout;
  const HomePreset(this.id, this.name, this.about, this.icon, this.layout);
}

class HomeLayout {
  /// Which view the top card opens on: 0 Month, 1 Week, 2 Today.
  final int lens;
  final List<HomeCardConfig> cards;
  final HomeTopConfig top;
  final HomeBarsConfig bars;

  const HomeLayout({
    this.lens = 0,
    required this.cards,
    this.top = const HomeTopConfig(),
    this.bars = const HomeBarsConfig(),
  });

  /// The view the top card opens on, among the tabs it has.
  int get opensOn => top.views.contains(lens) ? lens : top.views.first;

  static const _key = 'home_layout';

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
  ];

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

  /// Home as it was before it could be changed.
  static HomeLayout get standard =>
      HomeLayout(cards: [card('categories'), card('keep'), card('split'), card('recent'), card('insights')]);

  static List<HomePreset> get presets => [
    HomePreset('standard', 'Standard', 'Home as it comes', Icons.home_rounded, standard),
    HomePreset(
      'everyday',
      'Everyday',
      'Today first, then where it went',
      Icons.today_rounded,
      HomeLayout(
        lens: 2,
        top: HomeTopConfig(number: 'today', tiles: ['spent', 'avg', 'left']),
        cards: [card('recent', count: 3), card('week'), card('categories', count: 3), card('insights')],
      ),
    ),
    HomePreset(
      'saver',
      'Saver',
      'What you kept and the days you stayed under',
      Icons.savings_rounded,
      HomeLayout(
        top: HomeTopConfig(number: 'kept', tiles: ['left', 'byend', 'avg'], weekStyle: 'dots'),
        cards: [
          card('keep'),
          card('calendar'),
          card('week', style: 'dots'),
          card('pace', style: 'summary', show: {'forecast': true}),
          card('recent', style: 'compact', count: 3),
        ],
      ),
    ),
    HomePreset(
      'friends',
      'Trips & friends',
      'Split first, then recent',
      Icons.group_rounded,
      HomeLayout(cards: [card('split'), card('recent'), card('categories', style: 'bar'), card('insights')]),
    ),
    HomePreset(
      'numbers',
      'Numbers',
      'Charts for people who like to dig in',
      Icons.bar_chart_rounded,
      HomeLayout(
        top: HomeTopConfig(number: 'left', picture: 'bars', tiles: ['avg', 'vs', 'byend']),
        cards: [
          card('pace', show: {'forecast': true}),
          card('categories', style: 'bar', show: {'share': true}),
          card('calendar', style: 'amount'),
          card('week'),
          card('recent', count: 3),
        ],
      ),
    ),
    HomePreset(
      'minimal',
      'Minimal',
      'The top card and your last few entries',
      Icons.crop_square_rounded,
      HomeLayout(
        top: HomeTopConfig(color: 'white', size: 'compact', views: [0, 2]),
        bars: HomeBarsConfig(greeting: false, name: 'first', add: 'slim'),
        cards: [card('recent', style: 'compact', count: 3)],
      ),
    ),
  ];

  HomeLayout copyWith({int? lens, List<HomeCardConfig>? cards, HomeTopConfig? top, HomeBarsConfig? bars}) =>
      HomeLayout(lens: lens ?? this.lens, cards: cards ?? this.cards, top: top ?? this.top, bars: bars ?? this.bars);

  bool has(String id) => cards.any((c) => c.id == id);

  bool sameAs(HomeLayout o) =>
      lens == o.lens &&
      top.key == o.top.key &&
      bars.key == o.bars.key &&
      cards.length == o.cards.length &&
      [
        for (var i = 0; i < cards.length; i++) cards[i].id == o.cards[i].id && cards[i]._key == o.cards[i]._key,
      ].every((x) => x);

  Map<String, dynamic> toJson() => {
    'lens': lens,
    'cards': [for (final c in cards) c.toJson()],
    'top': top.toJson(),
    'bars': bars.toJson(),
  };

  static HomeLayout fromJson(Object? j) {
    if (j is! Map || j['cards'] is! List) return standard;
    final seen = <String>{};
    final cards = <HomeCardConfig>[];
    for (final c in j['cards'] as List) {
      final cfg = HomeCardConfig.fromJson(c);
      if (cfg != null && seen.add(cfg.id)) cards.add(cfg);
    }
    final lens = j['lens'] is int ? (j['lens'] as int).clamp(0, 2) : 0;
    return HomeLayout(
      lens: lens,
      cards: cards,
      top: HomeTopConfig.fromJson(j['top']),
      bars: HomeBarsConfig.fromJson(j['bars']),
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

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode(toJson()));
  }
}
