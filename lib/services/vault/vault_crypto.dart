/// The locks of end-to-end encryption: AES-256-GCM for every entry, a random data key that stays
/// on the phone, and a recovery code that opens a locked copy of that key on a new phone.
///
/// The format is written down in the server repo (montra, `vault/README.md`). Change it only
/// with a new version number: people's entries can't be read any other way.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as hash;
import 'package:cryptography/cryptography.dart' show Mac, SecretBox, SecretKeyData;
import 'package:cryptography/dart.dart' show DartAesGcm;

/// The text was changed, or was locked with another key.
class WrongKey implements Exception {
  const WrongKey();
}

String _b64(List<int> b) => base64Url.encode(b).replaceAll('=', '');
Uint8List _unb64(String s) => base64Url.decode(base64Url.normalize(s));

Uint8List randomBytes(int n) {
  final r = Random.secure();
  return Uint8List.fromList([for (var i = 0; i < n; i++) r.nextInt(256)]);
}

/// A key for one use, made from [secret].
Uint8List _derive(List<int> secret, String use) =>
    Uint8List.fromList(hash.Hmac(hash.sha256, secret).convert(utf8.encode('espere-vault-1|$use')).bytes);

String _seal(List<int> key, String bound, List<int> text) {
  final box = const _Gcm().seal(key, randomBytes(12), utf8.encode('espere-vault-1|$bound'), text);
  return _b64([1, ...box]);
}

Uint8List _open(List<int> key, String bound, String blob) {
  try {
    final b = _unb64(blob);
    if (b.length < 29 || b[0] != 1) throw const WrongKey();
    return const _Gcm().open(key, b, utf8.encode('espere-vault-1|$bound'));
  } on WrongKey {
    rethrow;
  } catch (_) {
    throw const WrongKey();
  }
}

class _Gcm {
  const _Gcm();
  static final _aes = DartAesGcm(secretKeyLength: 32);

  List<int> seal(List<int> key, List<int> nonce, List<int> bound, List<int> text) {
    final box = _aes.encryptSync(text, secretKeyData: SecretKeyData(key), nonce: nonce, aad: bound);
    return [...nonce, ...box.cipherText, ...box.mac.bytes];
  }

  Uint8List open(List<int> key, Uint8List b, List<int> bound) {
    final end = b.length - 16;
    final box = SecretBox(b.sublist(13, end), nonce: b.sublist(1, 13), mac: Mac(b.sublist(end)));
    return Uint8List.fromList(_aes.decryptSync(box, secretKeyData: SecretKeyData(key), aad: bound));
  }
}

/// The data key. Kept in the phone's secure storage; the server never gets it.
class VaultKey {
  VaultKey(this.id, this.bytes)
      : _items = _derive(bytes, 'items'),
        _names = _derive(bytes, 'names');

  factory VaultKey.create() => VaultKey(_b64(randomBytes(16)), randomBytes(32));

  final String id;
  final Uint8List bytes;
  final Uint8List _items;
  final Uint8List _names;

  /// Shows the server that this phone has the key, without giving the key away.
  String get proof => _b64(_derive(bytes, 'proof'));

  String toStored() => jsonEncode({'id': id, 'key': _b64(bytes)});

  static VaultKey? fromStored(String? s) {
    try {
      final m = jsonDecode(s!) as Map;
      final b = _unb64(m['key'] as String);
      return b.length == 32 ? VaultKey(m['id'] as String, b) : null;
    } catch (_) {
      return null;
    }
  }

  /// Locks [data]. Bound to [uid], so the server can't swap one entry for another. Spaces fill it
  /// up to the next 256 bytes, so its length says nothing about the amount or the note.
  String lock(String uid, Map<String, dynamic> data) {
    final text = utf8.encode(jsonEncode(data));
    final padded = Uint8List((text.length ~/ 256 + 1) * 256)
      ..fillRange(0, (text.length ~/ 256 + 1) * 256, 0x20)
      ..setAll(0, text);
    return _seal(_items, '$id|$uid', padded);
  }

  /// Throws [WrongKey] when it was changed or locked with another key.
  Map<String, dynamic> unlock(String uid, String blob) =>
      Map<String, dynamic>.from(jsonDecode(utf8.decode(_open(_items, '$id|$uid', blob))) as Map);

  /// The same name for the same thing, so sending it twice keeps one. Says nothing to others.
  String uidFor(String what) => _b64(hash.Hmac(hash.sha256, _names).convert(utf8.encode(what)).bytes);

  static String randomUid() => _b64(randomBytes(24));

  /// This key, locked with [code] for the server to keep.
  String wrap(RecoveryCode code) => _seal(_derive(code.bytes, 'recovery'), 'key|$id', bytes);

  /// Opens the key a server keeps. Throws [WrongKey] for a wrong code.
  static VaultKey unwrap(String id, String wrapped, RecoveryCode code) =>
      VaultKey(id, _open(_derive(code.bytes, 'recovery'), 'key|$id', wrapped));
}

/// 28 letters and numbers in groups of four: 128 random bits and a check for typing mistakes.
/// Without letters that look alike (I, L, O, U); those typed by mistake still work.
class RecoveryCode {
  RecoveryCode._(this.bytes);
  factory RecoveryCode.create() => RecoveryCode._(randomBytes(16));

  static const _letters = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
  static const length = 28;

  final Uint8List bytes;

  static List<int> _check(List<int> b) => hash.sha256.convert(b).bytes;

  @override
  String toString() {
    var n = BigInt.zero;
    for (final b in bytes) {
      n = (n << 8) | BigInt.from(b);
    }
    final c = _check(bytes);
    n = (n << 12) | BigInt.from((c[0] << 4) | (c[1] >> 4));
    final out = StringBuffer();
    for (var i = length - 1; i >= 0; i--) {
      out.write(_letters[((n >> (5 * i)) & BigInt.from(31)).toInt()]);
      if (i > 0 && i % 4 == 0) out.write('-');
    }
    return out.toString();
  }

  /// What someone typed, without dashes and with look-alikes put right.
  static String clean(String s) => s
      .toUpperCase()
      .replaceAll(RegExp('[IL]'), '1')
      .replaceAll('O', '0')
      .replaceAll(RegExp('[^0-9A-Z]'), '');

  /// Null when it is not a recovery code (a letter is wrong or missing).
  static RecoveryCode? parse(String typed) {
    final s = clean(typed);
    if (s.length != length) return null;
    var n = BigInt.zero;
    for (final ch in s.split('')) {
      final v = _letters.indexOf(ch);
      if (v < 0) return null;
      n = (n << 5) | BigInt.from(v);
    }
    var b = n >> 12;
    final bytes = Uint8List(16);
    for (var i = 15; i >= 0; i--) {
      bytes[i] = (b & BigInt.from(255)).toInt();
      b >>= 8;
    }
    final code = RecoveryCode._(bytes);
    return code.toString().replaceAll('-', '') == s ? code : null;
  }
}
