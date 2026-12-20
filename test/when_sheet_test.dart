import 'package:espere_app/widgets/when_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Yesterday + Evening gives yesterday at 7:00 pm', (t) async {
    t.view.devicePixelRatio = 2;
    t.view.physicalSize = const Size(390 * 2, 844 * 2);
    addTearDown(t.view.reset);
    WhenPick? picked;
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () async => picked = await showWhenSheet(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.tap(find.text('Yesterday'));
    await t.tap(find.text('Evening'));
    await t.pumpAndSettle();
    await t.tap(find.textContaining('Use '));
    await t.pumpAndSettle();
    final y = DateTime.now().subtract(const Duration(days: 1));
    expect(picked?.date, DateTime(y.year, y.month, y.day, 19, 0));
  });

  testWidgets('Just now gives back no date', (t) async {
    WhenPick? picked;
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => picked = await showWhenSheet(context, current: DateTime(2026, 1, 2, 9)),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.tap(find.text('Just now'));
    await t.pumpAndSettle();
    expect(picked, isNotNull);
    expect(picked!.date, isNull);
  });

  test('labels', () {
    final now = DateTime(2026, 12, 20, 13, 42);
    expect(whenLabel(null, now: now), 'Now · 1:42 pm');
    expect(whenLabel(DateTime(2026, 12, 19, 20, 30), now: now), 'Yesterday · 8:30 pm');
    expect(whenLabel(DateTime(2026, 12, 18, 19), now: now), 'Fri 18 Dec · 7:00 pm');
  });
}
