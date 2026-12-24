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

  Future<void> open(WidgetTester t, {required bool placed}) async {
    t.view.physicalSize = const Size(1170, 2532);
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
    await t.pumpWidget(const MaterialApp(home: QuickAddScreen(editId: 201)));
    await look(t);
  }

  testWidgets('no place: one tap adds where the phone is now', (t) async {
    await open(t, placed: false);
    expect(find.text('Change'), findsOneWidget, reason: 'only the When line has one');
    Places.debugHere = const PlaceFix(28.4137, 77.042, 'Sector 49, Gurugram');
    await t.tap(find.text('Add current location'));
    await look(t);
    expect(find.text('Sector 49, Gurugram'), findsOneWidget);
    expect(find.text('Add current location'), findsNothing);
  });

  testWidgets('Change takes where the phone is now, without a list', (t) async {
    await open(t, placed: true);
    Places.debugHere = const PlaceFix(28.4137, 77.042, 'Sector 49, Gurugram');
    await t.tap(find.text('Change').last);
    await look(t);
    expect(find.text('Where did you spend this?'), findsNothing);
    expect(find.text('Sector 49, Gurugram'), findsOneWidget);
    expect(find.text('Cyber Hub, Gurugram'), findsNothing);
  });

  testWidgets('Change finds nothing: the place stays', (t) async {
    await open(t, placed: true);
    Places.debugHere = const PlaceFix(0, 0, Places.debugNothing);
    await t.tap(find.text('Change').last);
    await look(t);
    expect(find.text('Cyber Hub, Gurugram'), findsOneWidget);
    await t.pump(const Duration(seconds: 10)); // the message goes away
    await look(t);
  });

  testWidgets('✕ takes it off, and it can be added again', (t) async {
    await open(t, placed: true);
    await t.tap(find.byIcon(Icons.close_rounded).last);
    await look(t);
    expect(find.text('Cyber Hub, Gurugram'), findsNothing);
    expect(find.text('Add current location'), findsOneWidget);
  });
}

Future<void> look(WidgetTester t) async {
  for (var i = 0; i < 12; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}
