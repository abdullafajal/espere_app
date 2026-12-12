import 'dart:convert';

import 'package:espere_app/services/home_layout.dart';
import 'package:espere_app/services/home_stats.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Home as it comes: everyday tiles, then cards, and the setup invite', () {
    final s = HomeLayout.standard;
    expect(s.items.where((i) => i.isTile).map((i) => i.id), ['dailyavg', 'avgsave', 'year', 'month', 'left']);
    expect(s.cards.map((c) => c.id), ['categories', 'recent', 'insights']);
    expect(s.setUp, isFalse);
    expect(s.simple, isFalse);
  });

  test('a board survives saving and loading', () {
    final l = HomeLayout(
      lens: 2,
      setUp: true,
      items: [
        HomeLayout.tile('year', wide: true),
        HomeItem.block(HomeLayout.card('pace', style: 'bars', show: {'forecast': true, 'last': false}), big: true),
        HomeLayout.tile('owe'),
      ],
    ).withSimple(true);
    final back = HomeLayout.fromJson(jsonDecode(jsonEncode(l.toJson())));
    expect(back.sameAs(l), isTrue);
    expect(back.items.first.big, isTrue);
    expect(back.cards.single.on('forecast'), isTrue);
    expect(back.cards.single.on('last'), isFalse);
    expect(back.simple, isTrue);
    expect(back.setUp, isTrue);
  });

  test('a locked Home stays locked after saving and loading', () {
    final l = HomeLayout.standard.copyWith(locked: true, setUp: true);
    final back = HomeLayout.fromJson(jsonDecode(jsonEncode({...l.toJson(), 't': 5})));
    expect(back.locked, isTrue);
    expect(back.sameAs(l), isTrue);
    expect(HomeLayout.fromJson(HomeLayout.standard.toJson()).locked, isFalse);
    expect(HomeLayout.standard.toJson().containsKey('locked'), isFalse);
  });

  test('a Home saved before the board keeps its cards, full, and counts as set up', () {
    final back = HomeLayout.fromJson({
      'lens': 1,
      'cards': [
        {'id': 'recent', 'style': 'compact', 'count': 3},
        {'id': 'nope'},
        {'id': 'split'},
      ],
      'top': {'number': 'kept'},
    });
    expect(back.items.map((i) => i.id), ['recent', 'split']);
    expect(back.items.every((i) => !i.isTile && i.big), isTrue);
    expect(back.cards.first.style, 'compact');
    expect(back.top.number, 'kept');
    expect(back.setUp, isTrue);
  });

  test('unknown tiles and repeats are dropped; bad data gives the standard Home', () {
    final back = HomeLayout.fromJson({
      'items': [
        {'t': 'tile', 'id': 'nope'},
        {'t': 'tile', 'id': 'year'},
        {'t': 'tile', 'id': 'year', 'big': true},
        {
          't': 'block',
          'card': {'id': 'recent'},
        },
      ],
    });
    expect(back.items.map((i) => i.id), ['year', 'recent']);
    expect(back.setUp, isFalse);
    expect(HomeLayout.fromJson('x').sameAs(HomeLayout.standard), isTrue);
  });

  test('resizing a card switches its short and full looks; toggling adds and takes off', () {
    final short = HomeLayout.block('recent');
    expect(short.block!.style, 'compact');
    final full = short.resized();
    expect(full.big, isTrue);
    expect(full.block!.style, 'day');
    expect(full.block!.count, 6);
    final l = HomeLayout(items: [short]);
    expect(l.toggled(HomeLayout.tile('owe')).items.map((i) => i.id), ['recent', 'owe']);
    expect(l.toggled(HomeLayout.block('recent')).items, isEmpty);
  });

  test('every pack is set up and its tiles exist', () {
    for (final p in HomeLayout.packs) {
      expect(p.layout.setUp, isTrue);
      expect(HomeLayout.mains.any((m) => m.id == p.main), isTrue, reason: p.id);
      for (final i in p.items.where((i) => i.isTile)) {
        expect(HomeLayout.tileSpec(i.tile!), isNotNull, reason: i.id);
      }
    }
  });

  test('the board pairs small tiles side by side; a small tile next to anything else sits alone', () {
    final items = [
      HomeLayout.tile('dailyavg'),
      HomeLayout.tile('year', wide: true),
      HomeLayout.tile('month'),
      HomeLayout.block('recent'),
      HomeLayout.tile('owe'),
      HomeLayout.tile('left'),
    ];
    expect(HomeBoardRows.of(items), [
      [0],
      [1],
      [2],
      [3],
      [4, 5],
    ]);
    // An older Home (a later small tile filled the gap) keeps its rows when it loads.
    final packed = HomeBoardRows.packed(items).map((i) => i.id).toList();
    expect(packed, ['dailyavg', 'month', 'year', 'recent', 'owe', 'left']);
    final old = {
      'v': 2,
      'items': [for (final i in items) i.toJson()],
    };
    expect(HomeLayout.fromJson(old).items.map((i) => i.id), packed);
    // Saved now: the order stays as the person left it.
    final now = HomeLayout(items: items, setUp: true);
    expect(HomeLayout.fromJson(jsonDecode(jsonEncode(now.toJson()))).items.map((i) => i.id), items.map((i) => i.id));
  });

  test('a tile can be large: saved, loaded, and laid across the whole row', () {
    final big = HomeLayout.tile('year').sized(2);
    expect(big.large, isTrue);
    expect(big.big, isTrue);
    expect(big.size, 2);
    expect(HomeItem.sizeName(true, big.size), 'Large');
    final back = HomeItem.fromJson(jsonDecode(jsonEncode(big.toJson())))!;
    expect(back.size, 2);
    // A wide tile saved before Large existed stays wide.
    expect(HomeItem.fromJson({'t': 'tile', 'id': 'year', 'big': true})!.size, 1);
    // Sizes stop at the end: a card has no Large.
    final card = HomeItem.block(HomeLayout.card('pace')).sized(2);
    expect(card.size, 1);
    expect(card.large, isFalse);
    expect(HomeLayout.tile('year', wide: true).sized(0).size, 0);
    final rows = HomeBoardRows.of([HomeLayout.tile('dailyavg'), big, HomeLayout.tile('owe')]);
    expect(rows, [
      [0],
      [1],
      [2],
    ]);
    // Large and wide are not the same Home.
    final a = HomeLayout(items: [HomeLayout.tile('year', wide: true)]);
    final b = HomeLayout(items: [big]);
    expect(a.sameAs(b), isFalse);
  });

  test('top card settings survive a round trip and bad data', () {
    final bad = HomeTopConfig.fromJson({
      'color': 'red',
      'views': [5, 1, 1],
      'tiles': ['spent', 'x', 'kept', 'left', 'avg'],
      'number': 7,
    });
    expect(bad.color, 'ink');
    expect(bad.views, [1]);
    expect(bad.tiles, ['spent', 'kept', 'left']);
    expect(bad.number, 'perday');
    expect(HomeLayout(items: const [], lens: 1, top: const HomeTopConfig(views: [0, 2])).opensOn, 0);
  });

  group('tiles', () {
    final now = DateTime(2026, 12, 10, 15);
    final byDate = <DateTime, double>{
      for (var d = 1; d <= 10; d++) DateTime(2026, 12, d): d == 4 ? 0 : 500,
      DateTime(2026, 11, 30): 700,
    };
    final history = HomeStats.months(
      upTo: DateTime(2026, 12),
      entries: [
        (DateTime(2026, 1, 5), 40000, true),
        (DateTime(2026, 1, 9), 30000, false),
        (DateTime(2026, 2, 5), 40000, true),
        (DateTime(2026, 2, 9), 20000, false),
      ],
      serverIncome: [42000, 42000],
      serverSpent: [32000, 4500],
    );
    HomeStats stats({double income = 42000}) => HomeStats(
      now: now,
      month: DateTime(2026, 12),
      isThisMonth: true,
      day: 10,
      days: 31,
      income: income,
      spent: 4500,
      byDate: byDate,
      entries: [
        StatEntry('DMart', 'Shopping', DateTime(2026, 12, 2), 2400),
        StatEntry('Chai', 'Food', DateTime(2026, 12, 3), 20),
        StatEntry('Lunch', 'Food', DateTime(2026, 12, 5), 300),
      ],
      history: history,
      lastMonthSameDay: 5000,
      kept: 3200,
      counted: 9,
      under: 8,
      getBack: 1250,
      getBackFrom: const ['Goa trip', 'Flat'],
    );

    test('months lay the server over the phone', () {
      expect(history.length, 13);
      expect(history.last.month, DateTime(2026, 12));
      expect(history.last.spent, 4500);
      expect(history[history.length - 2].income, 42000);
      expect(history.firstWhere((m) => m.month == DateTime(2026, 2)).saved, 20000);
    });

    test('daily average, today and the week', () {
      final s = stats();
      expect(s.value('dailyavg').value, '₹450');
      expect(s.value('dailyavg').unit, ' a day');
      expect(s.value('today').words, contains('still free'));
      expect(s.value('week').value, '₹3,000'); // 4th..10th: six days of 500
    });

    test('saving: average, this year, best month, rate', () {
      final s = stats();
      // Jan 10,000, Feb 20,000, Nov 10,000 (months with data before December).
      expect(s.value('avgsave').value, '₹13,333');
      expect(s.value('year').value, '₹40,000');
      expect(s.value('best').value, 'February');
      expect(s.value('rate').value, '33%');
    });

    test('spending: biggest, most spent on, no-spend days, against last month', () {
      final s = stats();
      expect(s.value('biggest').value, '₹2,400');
      expect(s.value('topcat').value, 'Shopping');
      expect(s.value('nospend').value, '1');
      expect(s.value('vslast').value, '₹500');
      expect(s.value('vslast').unit, ' less');
    });

    test('no income: says to add it, no share', () {
      final s = stats(income: 0);
      expect(s.value('left').value, '—');
      expect(s.value('left').words, 'Add December\'s income to see this.');
      expect(s.value('kept').value, '—');
      expect(s.value('dailyavg').words, 'In December so far.');
    });

    test('friends and big numbers', () {
      final s = stats();
      expect(s.value('getback').words, 'From Goa trip and 1 more.');
      expect(s.value('owe').value, '—');
      expect(s.short(125000), '₹1.25L');
      expect(s.short(99999), '₹99,999');
    });
  });
}
