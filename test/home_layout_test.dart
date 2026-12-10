import 'dart:convert';

import 'package:espere_app/services/home_layout.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('standard layout keeps Home as it was', () {
    expect(HomeLayout.standard.cards.map((c) => c.id), ['categories', 'keep', 'split', 'recent', 'insights']);
    expect(HomeLayout.standard.lens, 0);
  });

  test('a layout survives saving and loading', () {
    final l = HomeLayout(
      lens: 2,
      cards: [
        HomeLayout.card('pace', style: 'bars', show: {'forecast': true, 'last': false}),
        HomeLayout.card('recent', style: 'compact', count: 3),
      ],
    );
    final back = HomeLayout.fromJson(jsonDecode(jsonEncode(l.toJson())));
    expect(back.sameAs(l), isTrue);
    expect(back.cards.first.on('forecast'), isTrue);
    expect(back.cards.first.on('last'), isFalse);
    expect(back.cards.first.on('even'), isTrue); // default
    expect(back.cards.last.count, 3);
  });

  test('unknown cards, styles, counts and repeats are dropped', () {
    final back = HomeLayout.fromJson({
      'lens': 9,
      'cards': [
        {'id': 'nope'},
        {
          'id': 'recent',
          'style': 'weird',
          'count': 99,
          'show': {'totals': false, 'x': true},
        },
        {'id': 'recent'},
      ],
    });
    expect(back.lens, 2);
    expect(back.cards.length, 1);
    expect(back.cards.single.style, 'day');
    expect(back.cards.single.count, 6);
    expect(back.cards.single.show.keys, ['totals']);
  });

  test('bad data falls back to the standard Home', () {
    expect(HomeLayout.fromJson('x').sameAs(HomeLayout.standard), isTrue);
  });

  test('presets are told apart, and a toggle makes a layout custom', () {
    final ps = HomeLayout.presets;
    for (final p in ps) {
      expect(ps.where((q) => q.layout.sameAs(p.layout)).length, 1, reason: p.id);
    }
    final std = HomeLayout.standard;
    final changed = std.copyWith(cards: [std.cards.first.toggled('share'), ...std.cards.skip(1)]);
    expect(changed.sameAs(std), isFalse);
    // Turning a default back on explicitly is still the same layout.
    final same = std.copyWith(
      cards: [
        std.cards.first.copyWith(show: {'budget': true}),
        ...std.cards.skip(1),
      ],
    );
    expect(same.sameAs(std), isTrue);
  });

  test('top card and greeting settings survive a round trip and bad data', () {
    const top = HomeTopConfig(
      color: 'white',
      size: 'compact',
      views: [0, 2],
      number: 'kept',
      picture: 'line',
      tiles: ['avg', 'vs'],
      weekStyle: 'dots',
      todayDone: false,
    );
    final l = HomeLayout.standard.copyWith(top: top, bars: const HomeBarsConfig(greeting: false, add: 'pair'), lens: 2);
    final back = HomeLayout.fromJson(jsonDecode(jsonEncode(l.toJson())));
    expect(back.sameAs(l), isTrue);
    expect(back.top.views, [0, 2]);
    expect(back.opensOn, 2);
    expect(back.bars.add, 'pair');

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
    expect(HomeTopConfig.fromJson({'views': []}).views, [0, 1, 2]);
    // An old layout (no top card settings) gets the card as it comes.
    expect(HomeLayout.fromJson({'lens': 1, 'cards': []}).top.key, const HomeTopConfig().key);
  });

  test('tabs keep at least one, tiles stop at three, opens-on follows the tabs', () {
    const top = HomeTopConfig();
    expect(top.withView(1, false).views, [0, 2]);
    expect(const HomeTopConfig(views: [1]).withView(1, false).views, [1]);
    expect(top.withTile('avg').tiles, top.tiles);
    expect(top.withTile('spent').withTile('avg').tiles, ['kept', 'byend', 'avg']);
    expect(HomeLayout(cards: const [], lens: 1, top: const HomeTopConfig(views: [0, 2])).opensOn, 0);
  });
}
