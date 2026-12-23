/// The server's side of encryption (montra `vault/views.py`), small and in memory, for tests.
library;

import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class FakeVaultServer {
  Map<String, dynamic>? vault;
  final items = <int, Map<String, dynamic>>{};
  int seq = 0, _pk = 0;

  /// What is readable on the server before encryption.
  Map<String, dynamic> plain = {
    'categories': [
      {'id': 90, 'name': 'Secret hobby', 'icon': 'brush', 'color': '#112233', 'type': 'expense'},
    ],
    'transactions': [
      {
        'id': 7, 'amount': '250.00', 'type': 'expense', 'category_id': 90, 'date': '2026-01-05T10:00:00+05:30',
        'payment_method': 'upi', 'notes': 'Secret note', 'latitude': null, 'longitude': null, 'place': '',
      },
    ],
    'budgets': <Map<String, dynamic>>[],
    'savings': <Map<String, dynamic>>[],
    'overall': '900.00',
  };
  String stamp = 'stamp-1';

  /// Every request body and address sent, to look for anything readable.
  final sent = <String>[];

  /// Paths that lose their answer once: the change happens, but the phone hears nothing.
  final loseAnswer = <String>{};
  bool down = false;

  http.Client get client => MockClient(_handle);

  http.Response _json(Object body, [int status = 200]) =>
      http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: {'content-type': 'application/json'});

  bool get active => vault?['active'] == true;

  Future<http.Response> _handle(http.Request q) async {
    if (down) throw http.ClientException('no network');
    final path = q.url.path;
    sent.add('${q.method} ${q.url} ${q.body}');
    final r = _answer(q, path);
    if (loseAnswer.remove('${q.method} $path')) throw http.ClientException('answer lost');
    return r;
  }

  http.Response _answer(http.Request q, String path) {
    final body = q.body.isEmpty ? const <String, dynamic>{} : jsonDecode(q.body) as Map<String, dynamic>;
    http.Response refused(String code) => _json({'error': code, 'code': code}, 409);
    final key = body['key_id'] ?? q.url.queryParameters['key_id'];
    switch ((q.method, path)) {
      case ('GET', '/api/categories/'):
        return _json({
          'categories': [
            {'id': 1, 'name': 'Food', 'icon': 'restaurant', 'color': '#FF0000', 'is_system': true, 'type': 'expense'},
          ],
          'currency_symbol': '₹',
        });
      case ('GET', '/api/vault/'):
        return _json({
          'active': active,
          if (active) ...{'key_id': vault!['key_id'], 'wrapped_key': vault!['wrapped_key'], 'seq': seq},
          'unread_notifications': 2,
          'total_friends': 3,
        });
      case ('GET', '/api/vault/plain/'):
        return _json({...plain, 'stamp': stamp});
      case ('POST', '/api/vault/setup/'):
        vault = {...body, 'active': false};
        items.clear();
        return _json({'ok': true}, 201);
      case ('POST', '/api/vault/activate/'):
        if (vault?['key_id'] != key) return refused('other_key');
        if (body['stamp'] != stamp) return refused('changed');
        if (body['count'] != items.length) return refused('incomplete');
        vault!['active'] = true;
        plain = {};
        return _json({'active': true});
      case ('PUT', '/api/vault/key/'):
        if (body['proof'] != vault!['proof']) return _json({'error': 'no'}, 403);
        vault!['wrapped_key'] = body['wrapped_key'];
        return _json({'ok': true});
      case ('POST', '/api/vault/erase/'):
        vault = null;
        items.clear();
        return _json({'ok': true});
      case ('GET', '/api/vault/items/'):
        if (!active) return refused('no_vault');
        final since = int.parse(q.url.queryParameters['since']!);
        return _json({
          'key_id': vault!['key_id'],
          'items': [for (final i in items.values) if ((i['seq'] as int) > since) i],
          'seq': seq,
          'more': false,
        });
      case ('POST', '/api/vault/items/'):
        if (vault == null) return refused('no_vault');
        if (vault!['key_id'] != key) return refused('other_key');
        seq++;
        return _json({
          'items': [
            for (final i in body['items'] as List)
              items.values.where((x) => x['uid'] == i['uid']).firstOrNull ??
                  (items[++_pk] = {'id': _pk, 'uid': i['uid'], 'blob': i['blob'], 'rev': 1, 'seq': seq, 'deleted': false}),
          ],
        }, 201);
    }
    final m = RegExp(r'^/api/vault/items/(\d+)/$').firstMatch(path);
    if (m != null) {
      if (!active) return refused('no_vault');
      if (vault!['key_id'] != key) return refused('other_key');
      final i = items[int.parse(m[1]!)];
      if (i == null || i['deleted'] == true) return _json({'error': 'Not found.'}, 404);
      if (q.method == 'PUT' && body['rev'] != i['rev']) return _json({'error': 'x', 'code': 'stale', 'item': i}, 409);
      i['rev'] = (i['rev'] as int) + 1;
      i['seq'] = ++seq;
      i['blob'] = q.method == 'PUT' ? body['blob'] : '';
      i['deleted'] = q.method == 'DELETE';
      return _json({'item': i});
    }
    return _json({'error': 'not here'}, path.startsWith('/api/transactions') && !active ? 201 : 500);
  }
}
