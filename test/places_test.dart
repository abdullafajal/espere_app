import 'package:espere_app/models/category.dart';
import 'package:espere_app/models/transaction.dart';
import 'package:espere_app/services/home_layout.dart';
import 'package:espere_app/services/home_stats.dart';
import 'package:espere_app/services/places.dart';
import 'package:espere_app/widgets/spend_map.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocoding/geocoding.dart';

TransactionModel _t(int id, double amount, {double? lat, double? lng, String place = '', String type = 'expense'}) =>
    TransactionModel(
      id: id,
      amount: amount.toStringAsFixed(2),
      type: type,
      category: CategoryModel(id: 1, name: 'Food', icon: 'restaurant', color: '#000000', isSystem: true, type: type),
      date: DateTime(2026, 12, 3, 12),
      notes: '',
      latitude: lat,
      longitude: lng,
      place: place,
    );

void main() {
  group('PlaceGroup.of', () {
    test('groups same name nearby, keeps far places apart, most spent first, leaves out income', () {
      final g = PlaceGroup.of([
        _t(1, 200, lat: 28.4950, lng: 77.0890, place: 'Cyber Hub, Gurugram'),
        _t(2, 300, lat: 28.4960, lng: 77.0880, place: 'Cyber Hub, Gurugram'),
        _t(3, 900, lat: 28.6315, lng: 77.2167, place: 'Connaught Place, Delhi'),
        _t(4, 5000, lat: 28.6315, lng: 77.2167, place: 'Connaught Place, Delhi', type: 'income'),
        _t(5, 50),
      ]);
      expect(g.map((x) => x.name), ['Connaught Place, Delhi', 'Cyber Hub, Gurugram']);
      expect(g.first.total, 900);
      expect(g.last.count, 2);
      expect(g.last.total, 500);
    });

    test('no name: only very close entries are one place', () {
      final g = PlaceGroup.of([
        _t(1, 100, lat: 28.5, lng: 77.0),
        _t(2, 100, lat: 28.5005, lng: 77.0),
        _t(3, 100, lat: 28.51, lng: 77.0),
      ]);
      expect(g.length, 2);
      expect(g.first.name, 'Pinned place');
    });

    test('merge adds up and keeps the first name', () {
      final a = PlaceGroup('A, X', 1, 1, [_t(1, 10)], 10);
      final b = PlaceGroup('B, Y', 2, 2, [_t(2, 5)], 5);
      final m = PlaceGroup.merge([a, b]);
      expect(m.name, 'A, X');
      expect(m.count, 2);
      expect(m.total, 15);
      expect(PlaceGroup.merge([a]), same(a));
    });
  });

  test('shortName skips plus codes and repeats', () {
    expect(Places.shortName(Placemark(name: 'J8Q4+2X', subLocality: 'Sector 29', locality: 'Gurugram')), 'Sector 29, Gurugram');
    expect(Places.shortName(Placemark(name: 'Delhi', locality: 'Delhi')), 'Delhi');
    expect(Places.shortName(Placemark(name: 'J8Q4+2X', locality: 'Noida')), 'Noida');
  });

  test('bestName prefers the answer with a neighbourhood', () {
    expect(
      Places.bestName([
        Placemark(name: 'J8Q4+2X', locality: 'Delhi'),
        Placemark(subLocality: 'North Ghonda', locality: 'Delhi'),
      ]),
      'North Ghonda, Delhi',
    );
    expect(Places.bestName([Placemark(name: 'J8Q4+2X', locality: 'Delhi')]), 'Delhi');
    expect(Places.bestName([]), '');
  });

  test('neighbourhood comes from the address line, before the broad area', () {
    final m = Placemark(
      street: 'Gali Number 5, North Ghonda, Shahdara, Delhi, 110053, India',
      subLocality: 'Shahdara',
      locality: 'Delhi',
    );
    expect(Places.neighbourhood(m), 'North Ghonda');
    expect(Places.shortName(m), 'North Ghonda, Delhi');
    expect(
      Places.shortName(Placemark(street: 'A-12, J8Q4+2X, Sector 29, Gurugram, Haryana 122001, India', subLocality: 'Sector 29', locality: 'Gurugram')),
      'Sector 29, Gurugram',
    );
    expect(Places.neighbourhood(Placemark(street: '12, Main Road, Shahdara, Delhi 110032, India', subLocality: 'Shahdara', locality: 'Delhi')), isNull);
    expect(Places.neighbourhood(Placemark(street: 'North Ghonda, Delhi 110053, India', locality: 'Delhi')), 'North Ghonda');
  });

  test('the smallest named area among Google answers wins', () {
    final marks = [
      Placemark(name: '12', street: '12, Gali 5, Shahdara, Delhi, 110053, India', thoroughfare: 'Gali 5', subThoroughfare: '12', subLocality: 'Shahdara', locality: 'Delhi'),
      Placemark(name: 'Gali 5', thoroughfare: 'Gali 5', subLocality: 'Shahdara', locality: 'Delhi'),
      Placemark(name: 'North Ghonda', street: 'North Ghonda, Shahdara, Delhi, 110053, India', subLocality: 'Shahdara', locality: 'Delhi'),
      Placemark(name: 'Shahdara', street: 'Shahdara, Delhi, India', subLocality: 'Shahdara', locality: 'Delhi'),
      Placemark(name: 'Delhi', locality: 'Delhi', administrativeArea: 'Delhi', country: 'India'),
    ];
    expect(Places.bestName(marks), 'North Ghonda, Delhi');
    // Only the wide area known: that is used.
    expect(Places.bestName([marks[3], marks[4]]), 'Shahdara, Delhi');
    expect(Places.bestName([Placemark(name: '110053', postalCode: '110053', locality: 'Delhi')]), 'Delhi');
  });

  test('a block or tower is not an area: Sector 49, not Block 16', () {
    final marks = [
      Placemark(name: 'Block 16', street: 'Block 16, IT Spaze, Sector 49, Gurugram, Haryana 122018, India', subLocality: 'Sector 49', locality: 'Gurugram'),
      Placemark(name: 'Sector 49', street: 'Sector 49, Gurugram, Haryana 122018, India', subLocality: 'Sector 49', locality: 'Gurugram'),
      Placemark(name: 'Gurugram', locality: 'Gurugram', administrativeArea: 'Haryana', country: 'India'),
    ];
    expect(Places.bestName(marks), 'Sector 49, Gurugram');
    // Only the building's answer: the place it is in, from the address line.
    expect(Places.bestName([marks.first]), 'IT Spaze, Gurugram');
    for (final n in ['Block 16', 'Tower B', 'Plot 4', 'Gate 2', '3rd Floor', 'H.No 12']) {
      expect(Places.building.hasMatch(n), isTrue, reason: n);
    }
    for (final n in ['Sector 49', 'Phase 2', 'North Ghonda', 'Cyber Hub', 'Blockade Road Market']) {
      expect(Places.building.hasMatch(n), isFalse, reason: n);
    }
  });

  testWidgets('the Home map shows as many places as the card is set to, and refits when they change',
      (t) async {
    SpendMap.showTiles = false;
    List<TransactionModel> entries(int n) => [
          for (var i = 0; i < n; i++)
            _t(i + 1, 100.0 + i, lat: 28.4 + i * 0.1, lng: 77.0 + i * 0.1, place: 'Place $i, City $i'),
        ];
    Future<void> show(int places, int count) => t.pumpWidget(MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: PlacesHomeCard(
                entries: entries(places),
                symbol: '₹',
                period: 'December',
                config: HomeLayout.card('places', count: count),
                on: true,
                preview: true,
              ),
            ),
          ),
        ));
    await show(5, 5);
    await t.pump();
    expect(t.widget<SpendMap>(find.byType(SpendMap)).groups.length, 5);
    await show(5, 3);
    await t.pump();
    expect(t.widget<SpendMap>(find.byType(SpendMap)).groups.length, 3);
    // A different set of places is a new map (fitted again), not the old camera.
    final before = t.widget<FlutterMap>(find.byType(FlutterMap)).key;
    await show(2, 3);
    await t.pump();
    expect(t.widget<FlutterMap>(find.byType(FlutterMap)).key, isNot(before));
  });

  test('a name the person gave wins within 250 m', () {
    final names = [(28.6900, 77.2800, 'North Ghonda, Delhi')];
    expect(Places.rememberedName(names, 28.6910, 77.2805), 'North Ghonda, Delhi');
    expect(Places.rememberedName(names, 28.7000, 77.2800), isNull);
  });

  test('areas names the cities', () {
    PlaceGroup p(String n) => PlaceGroup(n, 0, 0, const [], 0);
    expect(PlacesHomeCard.areas([p('Cyber Hub, Gurugram'), p('CP, Delhi'), p('Sector 18, Noida')]), 'Gurugram, Delhi and Noida');
    expect(PlacesHomeCard.areas([p('Saket, Delhi'), p('CP, Delhi')]), 'Delhi');
    expect(PlacesHomeCard.areas([p('a, A'), p('b, B'), p('c, C'), p('d, D')]), 'A, B, C and more');
  });

  test('place goes through JSON', () {
    final t = _t(1, 10, lat: 28.49501, lng: 77.08902, place: 'Cyber Hub, Gurugram');
    final back = TransactionModel.fromJson(t.toJson());
    expect(back.latitude, 28.49501);
    expect(back.longitude, 77.08902);
    expect(back.place, 'Cyber Hub, Gurugram');
    expect(back.hasPlace, isTrue);
    expect(TransactionModel.fromJson(_t(2, 5).toJson()).hasPlace, isFalse);
  });

  group('Home: Where you spent', () {
    HomeStats stats({List<(String, double, int)> places = const [], bool on = true}) => HomeStats(
          now: DateTime(2026, 12, 13),
          month: DateTime(2026, 12),
          isThisMonth: true,
          day: 13,
          days: 31,
          income: 42000,
          spent: 8000,
          places: places,
          placesOn: on,
          placeAreas: 'Gurugram and Delhi',
        );

    test('the tiles say what is spent where', () {
      final s = stats(places: [('Cyber Hub, Gurugram', 3000, 4), ('Connaught Place, Delhi', 1000, 1)]);
      final top = s.value('topplace');
      expect(top.value, 'Cyber Hub');
      expect(top.words, '₹3,000, 4 times. 75% of spending at places.');
      final count = s.value('placecount');
      expect(count.value, '2');
      expect(count.unit, ' places');
      expect(count.words, 'In Gurugram and Delhi.');
    });

    test('no places: the tiles say why', () {
      expect(stats(on: false).value('topplace').words, 'Turn on Save where I spend to see this.');
      expect(stats().value('placecount').words, 'Shows after your first expense with a place.');
    });

    test('the card comes as a map; short leaves out the list; it sits in the Places tab', () {
      expect(HomeLayout.card('places').style, 'map');
      expect(HomeLayout.blockConfig('places', true).on('list'), isTrue);
      expect(HomeLayout.blockConfig('places', false).on('list'), isFalse);
      expect(HomeLayout.groups.map((g) => g.$1), contains('Places'));
      expect(HomeLayout.groupCards['Places'], ['places']);
      expect(HomeLayout.tiles.where((t) => t.group == 'Places').map((t) => t.id), ['topplace', 'placecount']);
      // A saved card keeps its look.
      final back = HomeCardConfig.fromJson(HomeLayout.card('places', style: 'one').toJson())!;
      expect(back.style, 'one');
    });
  });
}
