// Records the website's "Edit your Home" videos frame by frame from the real Home screen.
//
//   flutter test test_preview/guide_video_test.dart --dart-define=OUT=/some/dir
//
// Each clip writes OUT/<clip>/0000.png… and OUT/<clip>/log.txt (one line per frame: the touch
// point, whether a finger is down, and the caption), which tool/guide_video.py turns into a video.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:espere_app/screens/dashboard_screen.dart';
import 'package:espere_app/services/home_layout.dart';
import 'package:espere_app/theme/app_theme.dart';
import 'package:espere_app/widgets/home_tiles.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'preview_harness.dart';

const _out = String.fromEnvironment('OUT', defaultValue: '/tmp/guide_frames');
const _step = Duration(milliseconds: 66); // ~15 frames a second

class Rec {
  final WidgetTester t;
  final Directory dir;
  final log = StringBuffer();
  int n = 0;
  Offset? touch;
  bool down = false;
  String caption = '';

  /// The recording's clock, for the touch events' time stamps (so a drag has a real speed).
  Duration now = Duration.zero;
  Rec(this.t, String clip) : dir = Directory('$_out/$clip') {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    dir.createSync(recursive: true);
  }

  Future<void> frame() async {
    final rb = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('rec')));
    final name = '${dir.path}/${n.toString().padLeft(4, '0')}.png';
    await t.runAsync(() async {
      final img = await rb.toImage(pixelRatio: 1.5);
      final bd = await img.toByteData(format: ui.ImageByteFormat.png);
      File(name).writeAsBytesSync(bd!.buffer.asUint8List());
    });
    log.writeln('${touch?.dx.round() ?? -1}\t${touch?.dy.round() ?? -1}\t${down ? 1 : 0}\t$caption');
    n++;
  }

  Future<void> wait(int ms) async {
    for (var i = 0; i < ms ~/ _step.inMilliseconds; i++) {
      await t.pump(_step);
      now += _step;
      await frame();
    }
  }

  void say(String c) => caption = c;

  /// A finger comes down on [f], stays [hold] ms, lifts; then [after] ms.
  Future<void> tap(Finder f, {int hold = 200, int after = 700}) async {
    expect(f, findsWidgets, reason: f.toString());
    await settle();
    final c = t.getCenter(f.last);
    touch = c;
    await wait(260); // the finger arrives
    down = true;
    final g = await t.createGesture();
    await g.down(c, timeStamp: now);
    await wait(hold);
    await g.up(timeStamp: now);
    down = false;
    await wait(after);
    touch = null;
    await settle();
  }

  /// Lets any fling or bounce finish, or the next tap only stops it.
  Future<void> settle() async {
    for (var i = 0; i < 45 && _scrolling(); i++) {
      await wait(66);
    }
  }

  bool _scrolling() => t
      .stateList<ScrollableState>(find.byType(Scrollable))
      .any((s) => s.position.isScrollingNotifier.value || s.position.outOfRange);

  /// Scrolls (at [at]) until [f] is on screen above the bottom bar, then taps it.
  Future<void> tapSeen(Finder f, {Offset at = const Offset(195, 600), double by = 260, int after = 700}) async {
    for (var i = 0; i < 6; i++) {
      final hits = f.hitTestable();
      if (hits.evaluate().isNotEmpty && t.getCenter(hits.last).dy < 740) break;
      await scroll(by, at: at, after: 250);
    }
    await tap(f.hitTestable(), after: after);
  }

  /// Press on [f] (or [grab] away from its middle), wait [hold] ms, then move by [by] at a
  /// finger's pace and let go. Long enough a hold picks a tile up; a short one pulls a handle.
  Future<void> drag(
    Finder f,
    Offset by, {
    int hold = 650,
    int steps = 26,
    int after = 900,
    Offset grab = Offset.zero,
  }) async {
    expect(f, findsWidgets, reason: f.toString());
    await settle();
    final c = t.getCenter(f.last) + grab;
    touch = c;
    await wait(260);
    down = true;
    final g = await t.createGesture();
    await g.down(c, timeStamp: now);
    await wait(hold);
    for (var i = 1; i <= steps; i++) {
      await t.pump(_step);
      now += _step;
      final at = c + by * (Curves.easeInOut.transform(i / steps));
      await g.moveTo(at, timeStamp: now);
      touch = at;
      await frame();
    }
    await wait(350);
    await g.up(timeStamp: now);
    down = false;
    await wait(after);
    touch = null;
    await settle();
  }

  /// The edge handle (right edge on tiles, bottom edge on cards) of the item showing [on]
  /// (the top card when null), pulled by [by].
  Future<void> pull(Offset by, {Finder? on, int after = 900}) {
    const handle = ValueKey('home-size-handle');
    final f =
        on == null
            ? find.byKey(handle).first
            : find.descendant(
              of: find.ancestor(of: on, matching: find.byType(HomeSelectFrame)).first,
              matching: find.byKey(handle),
            );
    return drag(f, by, hold: 120, steps: 22, after: after);
  }

  /// Press and hold (starts editing Home).
  Future<void> hold(Finder f, {int after = 900}) => tap(f, hold: 750, after: after);

  /// A finger drags up by [dy] (scrolls down) at [at], slowly enough to follow.
  Future<void> scroll(double dy, {Offset at = const Offset(195, 600), int after = 500}) async {
    touch = at;
    await wait(200);
    down = true;
    final g = await t.createGesture();
    await g.down(at, timeStamp: now);
    const steps = 12;
    for (var i = 0; i < steps; i++) {
      await t.pump(_step);
      now += _step;
      await g.moveBy(Offset(0, -dy / steps), timeStamp: now);
      touch = touch! - Offset(0, dy / steps);
      await frame();
    }
    await wait(200);
    await g.up(timeStamp: now);
    down = false;
    await wait(after);
    touch = null;
    await settle();
  }

  void done() {
    File('${dir.path}/log.txt').writeAsStringSync(log.toString());
    debugDisableShadows = true;
  }
}

Future<Rec> start(WidgetTester t, String clip, HomeLayout layout) async {
  debugDisableShadows = false;
  // --dart-define=ACCENT=i records in that app colour (the website swaps clips by colour).
  const accent = int.fromEnvironment('ACCENT', defaultValue: -1);
  if (accent >= 0) AppAccent.debugIndex = accent;
  SharedPreferences.setMockInitialValues({...baseCache(), 'home_layout': jsonEncode(layout.toJson())});
  t.view.devicePixelRatio = 2;
  t.view.physicalSize = const Size(780, 1688);
  addTearDown(t.view.reset);
  await t.pumpWidget(
    RepaintBoundary(
      key: const ValueKey('rec'),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        routes: {'/categories': (_) => const SizedBox(), '/profile': (_) => const SizedBox()},
        home: const Scaffold(body: SafeArea(child: DashboardScreen())),
      ),
    ),
  );
  for (var i = 0; i < 12; i++) {
    await t.pump(const Duration(milliseconds: 120));
  }
  await t.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 120));
  }
  return Rec(t, clip);
}

Finder sem(String s) => find.bySemanticsLabel(s);
Finder semStart(String s) => find.bySemanticsLabel(RegExp('^${RegExp.escape(s)}'));

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadFonts();
    silencePlugins();
  });

  final setUpHome = HomeLayout.standard.copyWith(setUp: true);

  testWidgets('setup', (t) async {
    final r = await start(t, 'setup', HomeLayout.standard);
    r.say('First time: tap Set up Home');
    await r.wait(900);
    await r.scroll(260);
    await r.tap(find.text('Set up Home'), after: 900);
    r.say('Step 1: what do you want Espere for?');
    await r.wait(600);
    await r.tap(find.text('Save more'));
    await r.tap(find.text('Next'), after: 900);
    r.say('Step 2: your main number');
    await r.wait(600);
    await r.scroll(300, at: const Offset(195, 700));
    await r.tap(find.text('Left this month').last);
    await r.scroll(260, at: const Offset(195, 700));
    r.say('Simple or Detailed top card');
    await r.tap(find.text('Simple').last, after: 900);
    await r.tap(find.text('Next'), after: 900);
    r.say('Step 3: tap tiles to add or take off');
    await r.wait(600);
    await r.tap(sem('Add Spent today'));
    await r.tap(find.text('Saving').last, after: 600);
    await r.tap(sem('Add Kept this month'));
    await r.tap(find.text('Friends').last, after: 600);
    await r.tap(sem('Add You get back'));
    r.say('Tap Done: your Home is ready');
    await r.tap(find.text('Done'), after: 1600);
    await r.scroll(420, after: 1200);
    r.done();
    for (var i = 0; i < 120; i++) {
      await t.pump(const Duration(milliseconds: 66));
    }
  });

  testWidgets('edit', (t) async {
    final r = await start(t, 'edit', setUpHome);
    r.say('Hold a tile: it lifts, then drag it');
    await r.wait(500);
    await r.scroll(300);
    await r.drag(semStart('Daily average:'), const Offset(0, 150), after: 1000);
    r.say('Pull the edge out or down: Wide, then Large');
    await r.pull(const Offset(10, 70), on: find.text('Daily average'), after: 1000);
    await r.pull(const Offset(70, 0), on: find.text('Daily average'), after: 1100);
    r.say('Push it back in to make it small');
    await r.pull(const Offset(-130, 0), on: find.text('Daily average'), after: 1000);
    r.say('The minus hides a tile, Undo brings it back');
    await r.tap(sem('Hide Left this month'), after: 1300);
    await r.tap(sem('Undo, show it again'), after: 1100);
    r.say('Tap Done when you are happy');
    await r.scroll(-300, at: const Offset(195, 300));
    await r.tap(find.text('Done'), after: 1500);
    r.done();
  });

  testWidgets('add', (t) async {
    final r = await start(t, 'add', setUpHome);
    r.say('Edit Home sits at the bottom of Home');
    await r.wait(400);
    await r.tapSeen(find.text('Edit Home'), by: 500, after: 900);
    r.say('Add a tile or card');
    await r.tapSeen(find.text('Add a tile or card'), by: 500, after: 900);
    r.say('Tiles are grouped by the question they answer');
    await r.tap(find.text('Saving').last, after: 700);
    await r.tapSeen(sem('Add Best month'), at: const Offset(195, 700));
    await r.tapSeen(sem('Add Saving rate'), at: const Offset(195, 700));
    await r.tap(find.text('Friends').last, after: 700);
    await r.tap(sem('Add You owe'));
    r.say('Places: where you spent, on a map');
    await r.tap(find.text('Places').last, after: 700);
    await r.tapSeen(sem('Add Where you spent'), at: const Offset(195, 560));
    r.say('Lists: bigger cards like Keep more');
    await r.tap(find.text('Lists').last, after: 700);
    await r.tap(sem('Add Keep more'));
    r.say('Save: they go to the end of Home');
    await r.tap(find.text('Save'), after: 1100);
    await r.scroll(600, after: 1400);
    r.done();
  });

  testWidgets('main', (t) async {
    final r = await start(t, 'main', setUpHome);
    r.say('Press and hold the top card');
    await r.wait(500);
    await r.hold(find.text('You can spend'), after: 900);
    r.say('Push the bottom edge up: Simple, just the number');
    await r.pull(const Offset(0, -70), after: 1100);
    r.say('Pull it down: Detailed, Month, Week and Today');
    await r.pull(const Offset(0, 70), after: 1000);
    r.say('Edit, then Change picks the big number');
    await r.tap(sem('Edit the main number'), after: 800);
    await r.tap(sem('Change the main number'), after: 900);
    await r.scroll(300, at: const Offset(195, 700));
    await r.tap(find.text('Free today').last);
    await r.tap(find.text('Save'), after: 1200);
    r.say('Card options: colour, tabs and what each view shows');
    await r.tap(sem('Edit the main number'), after: 800);
    await r.tap(sem('Card options'), after: 900);
    await r.tap(find.text('White').last, after: 900);
    await r.tap(find.text('Save'), after: 1300);
    r.say('The greeting and Add expense row change too');
    await r.tap(sem('Home settings'), after: 800);
    await r.tap(sem('Greeting and Add expense'), after: 900);
    await r.tap(find.text('Two buttons').last, after: 800);
    await r.tap(find.text('Save'), after: 1300);
    r.done();
  });

  testWidgets('cards', (t) async {
    final r = await start(t, 'cards', setUpHome);
    r.say('Cards move and resize the same way');
    await r.wait(400);
    await r.scroll(560);
    await r.hold(find.text('Where it\'s going'), after: 900);
    r.say('Pull the bottom edge down: Full shows everything');
    await r.pull(const Offset(0, 70), on: find.text('Where it\'s going'), after: 1200);
    r.say('Push it up: Short, just a glance');
    await r.scroll(260, at: const Offset(195, 300), after: 300);
    await r.pull(const Offset(0, -70), on: find.text('Where it\'s going'), after: 1000);
    r.say('Edit: style, what it shows, how many');
    await r.tap(sem('Edit Where it\'s going'), after: 900);
    await r.tap(find.text('Tiles').last, after: 900);
    await r.tap(find.text('Save'), after: 1400);
    r.done();
  });
}
