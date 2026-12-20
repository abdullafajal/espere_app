import 'package:espere_app/services/home_layout.dart';
import 'package:espere_app/widgets/home_tiles.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget board(List<HomeItem> items, {required void Function(int, int) onMove, bool editing = true, int? lifted, bool framed = false}) =>
      MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: HomeBoard(
                  items: items,
                  editing: editing,
                  onMove: onMove,
                  builder: (it, i) {
                    final body = SizedBox(height: it.isTile ? 90 : 160, child: Center(child: Text(it.id)));
                    // As on Home while editing: the card inside its frame, its own buttons off.
                    return framed ? HomeSelectFrame(label: it.id, child: body) : body;
                  },
                ),
              ),
            ],
          ),
        ),
      );

  testWidgets('hold and drag a card below the tiles moves it there', (tester) async {
    final items = [HomeLayout.block('recent'), HomeLayout.tile('dailyavg'), HomeLayout.tile('year', wide: true)];
    final moves = <(int, int)>[];
    await tester.pumpWidget(board(items, onMove: (f, t) => moves.add((f, t))));
    final g = await tester.startGesture(tester.getCenter(find.text('recent')));
    await tester.pump(const Duration(milliseconds: 300));
    final end = tester.getCenter(find.text('year')) + const Offset(0, 30);
    final from = tester.getCenter(find.text('recent').first);
    for (var k = 1; k <= 30; k++) {
      await g.moveTo(Offset.lerp(from, end, k / 30)!);
      await tester.pump(const Duration(milliseconds: 40));
    }
    await g.up();
    await tester.pumpAndSettle();
    expect(moves, isNotEmpty);
    expect(moves.last.$1, 0);
    expect(moves.last.$2, 2);
  });

  testWidgets('while editing, holding a card inside its frame still picks it up', (tester) async {
    final items = [HomeLayout.block('recent'), HomeLayout.tile('dailyavg'), HomeLayout.tile('year', wide: true)];
    final moves = <(int, int)>[];
    await tester.pumpWidget(board(items, framed: true, onMove: (f, t) => moves.add((f, t))));
    final from = tester.getCenter(find.text('recent'));
    final g = await tester.startGesture(from);
    for (var k = 0; k < 4; k++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final end = tester.getCenter(find.text('year')) + const Offset(0, 30);
    for (var k = 1; k <= 30; k++) {
      await g.moveTo(Offset.lerp(from, end, k / 30)!);
      await tester.pump(const Duration(milliseconds: 40));
    }
    await g.up();
    await tester.pumpAndSettle();
    expect(moves, isNotEmpty);
    expect(moves.last.$1, 0);
  });

  testWidgets('picking up an item near the bottom does not run the page away', (tester) async {
    final items = [
      for (final id in ['dailyavg', 'today', 'week', 'biggest', 'topcat', 'nospend', 'kept', 'best', 'rate', 'perday', 'income', 'owe'])
        HomeLayout.tile(id, wide: true),
    ];
    await tester.pumpWidget(board(items, onMove: (_, _) {}));
    final page = tester.state<ScrollableState>(find.byType(Scrollable)).position;
    // The lowest item on screen, in the bottom edge zone.
    final low = find.text('topcat');
    final at = tester.getCenter(low);
    expect(at.dy, greaterThan(400));
    final g = await tester.startGesture(at);
    await tester.pump(const Duration(milliseconds: 300));
    // A little wobble while holding it still.
    for (var k = 0; k < 20; k++) {
      await g.moveTo(at + Offset(k.isEven ? 4 : -4, k.isEven ? 3 : -3));
      await tester.pump(const Duration(milliseconds: 30));
    }
    expect(page.pixels, 0);
    // Dragging on down toward the edge does scroll.
    for (var k = 1; k <= 10; k++) {
      await g.moveTo(at + Offset(0, 6.0 * k));
      await tester.pump(const Duration(milliseconds: 30));
    }
    expect(page.pixels, greaterThan(0));
    await g.up();
    await tester.pumpAndSettle();
  });

  testWidgets('a quick tap does not move anything', (tester) async {
    final moves = <(int, int)>[];
    await tester.pumpWidget(
      board([HomeLayout.tile('dailyavg'), HomeLayout.tile('year')], onMove: (f, t) => moves.add((f, t))),
    );
    await tester.tap(find.text('dailyavg'));
    await tester.pumpAndSettle();
    expect(moves, isEmpty);
  });

  testWidgets('pulling the handle out makes a tile bigger, step by step', (tester) async {
    var size = 0;
    late StateSetter set;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 200,
              child: StatefulBuilder(
                builder: (context, s) {
                  set = s;
                  return HomeSelectFrame(
                    label: 'Year',
                    handle: HomeHandle.side,
                    sizes: const [(name: 'Small', what: ''), (name: 'Wide', what: ''), (name: 'Large', what: '')],
                    size: size,
                    onSize: (k) => set(() => size = k),
                    child: const SizedBox(height: 100),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    final handle = find.byKey(const ValueKey('home-size-handle'));
    expect(handle, findsOneWidget);
    await tester.drag(handle, const Offset(HomeSelectFrame.step * 2 + 30, 0));
    await tester.pumpAndSettle();
    expect(size, 2);
    await tester.drag(handle, const Offset(-HomeSelectFrame.step - 30, 0));
    await tester.pumpAndSettle();
    expect(size, 1);
    await tester.tap(handle);
    await tester.pumpAndSettle();
    expect(size, 2);
    // A tile at the right edge has no room to the right: pulling down works too.
    await tester.drag(handle, const Offset(0, -HomeSelectFrame.step * 2 - 30));
    await tester.pumpAndSettle();
    expect(size, 0);
    await tester.drag(handle, const Offset(0, HomeSelectFrame.step + 20));
    await tester.pumpAndSettle();
    expect(size, 1);
  });
}
