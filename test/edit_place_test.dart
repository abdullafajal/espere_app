import 'dart:convert';

import 'package:espere_app/screens/quick_add_screen.dart';
import 'package:espere_app/services/places.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Editing an entry: "Add current location" and "Change" go straight to where the phone is now.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const cat = {'id': 11, 'name': 'Food', 'icon': 'restaurant', 'color': '#888888', 'type': 'expense', 'is_system': true};

  Future<void> open(WidgetTester t, {required bool placed, PlaceFix? at, int? editId = 201}) async {
    t.view.physicalSize = const Size(1290, 2796);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    addTearDown(() => Places.debugHere = null);
    SharedPreferences.setMockInitialValues({
      'places_on': true,
      'cache_categories': jsonEncode({'categories': [cat], 'currency_symbol': '₹'}),
      'cache_transactions': jsonEncode({
        'currency_symbol': '₹',
        'transactions': [
          {
            'id': 201, 'amount': '1250.00', 'type': 'expense', 'category': cat,
            'date': DateTime.now().toUtc().toIso8601String(), 'payment_method': 'upi', 'notes': '',
            'latitude': placed ? 28.495 : null, 'longitude': placed ? 77.089 : null,
            'place': placed ? 'Cyber Hub, Gurugram' : '',
          },
        ],
      }),
    });
    Places.debugHere = at;
    await t.pumpWidget(MaterialApp(home: QuickAddScreen(editId: editId)));
    await look(t);
  }

  testWidgets('a new entry has its place on the same line as an edited one: under When', (t) async {
    const here = PlaceFix(28.4137, 77.042, 'Sector 49, Gurugram');
    await open(t, placed: true, at: here, editId: null);
    expect(find.text('ESPERE · NEW ENTRY'), findsOneWidget);
    final area = t.getTopLeft(find.text('Sector 49'));
    expect(area.dy, greaterThan(t.getTopLeft(find.text('Change')).dy));
    expect(find.text('Use current'), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
    await open(t, placed: true, at: const PlaceFix(28.4954, 77.0893, 'Cyber Hub, Gurugram'));
    expect(t.getTopLeft(find.text('Cyber Hub')), area);
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('no place: one tap adds where the phone is now', (t) async {
    await open(t, placed: false);
    expect(find.text('Use current'), findsNothing);
    Places.debugHere = const PlaceFix(28.4137, 77.042, 'Sector 49, Gurugram');
    await t.tap(find.text('Add current location'));
    await look(t);
    expect(find.text('Sector 49'), findsOneWidget);
    expect(find.text('Use current'), findsNothing, reason: 'it is the current place now');
    expect(find.text('Add current location'), findsNothing);
  });

  testWidgets('Use current takes where the phone is now, without a list', (t) async {
    await open(t, placed: true);
    Places.debugHere = const PlaceFix(28.4137, 77.042, 'Sector 49, Gurugram');
    await t.tap(find.text('Use current'));
    await look(t);
    expect(find.text('Where did you spend this?'), findsNothing);
    expect(find.text('Sector 49'), findsOneWidget);
    expect(find.text('Use current'), findsNothing, reason: 'it is the current place now');
    expect(find.text('Cyber Hub'), findsNothing);
  });

  testWidgets('Change finds nothing: the place stays', (t) async {
    await open(t, placed: true);
    Places.debugHere = const PlaceFix(0, 0, Places.debugNothing);
    await t.tap(find.text('Use current'));
    await look(t);
    expect(find.text('Cyber Hub'), findsOneWidget);
    await t.pump(const Duration(seconds: 10)); // the message goes away
    await look(t);
  });

  testWidgets('no Use current when the phone is already there', (t) async {
    await open(t, placed: true, at: const PlaceFix(28.4954, 77.0893, 'Cyber Hub, Gurugram'));
    expect(find.text('Cyber Hub'), findsOneWidget);
    expect(find.text('Use current'), findsNothing);
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('Use current shows when the phone is somewhere else, and changes nothing by itself', (t) async {
    await open(t, placed: true, at: const PlaceFix(28.4137, 77.042, 'Sector 49, Gurugram'));
    expect(find.text('Cyber Hub'), findsOneWidget);
    expect(find.text('Use current'), findsOneWidget);
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('✕ takes it off, and it can be added again', (t) async {
    await open(t, placed: true);
    await t.tap(find.byIcon(Icons.close_rounded).last);
    await look(t);
    expect(find.text('Cyber Hub'), findsNothing);
    expect(find.text('Add current location'), findsOneWidget);
  });
}

Future<void> look(WidgetTester t) async {
  for (var i = 0; i < 17; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}
