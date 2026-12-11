/// 密码哈希（Argon2id）与 HMAC-SHA256 令牌。
library;

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart' as crypto_lib;

import 'errors.dart';
import 'timeutil.dart';

class Claims {
  Claims({
    required this.sub,
    required this.username,
    required this.role,
    required this.iat,
    required this.exp,
    required this.jti,
  });

  final int sub;
  final String username;
  final String role;
  final int iat;
  final int exp;
  final String jti;

  Map<String, Object?> toJson() => <String, Object?>{
        'sub': sub,
        'username': username,
        'role': role,
        'iat': iat,
        'exp': exp,
        'jti': jti,
      };
}

List<int> randomBytes(int length) {
  final random = Random.secure();
  return List<int>.generate(length, (_) => random.nextInt(256));
}

String _b64UrlEncode(List<int> data) =>
    base64Url.encode(data).replaceAll('=', '');

List<int> _b64UrlDecode(String data) {
  final padding = '=' * ((4 - data.length % 4) % 4);
  return base64Url.decode(data + padding);
}

String _b64(List<int> data) => base64.encode(data);

Future<String> hashPassword(
  String password, {
  int memoryKib = 65536,
  int timeCost = 3,
}) async {
  final salt = randomBytes(16);
  final algorithm = crypto_lib.Argon2id(
    memory: max(8, memoryKib),
    parallelism: 1,
    iterations: max(1, timeCost),
    hashLength: 32,
  );
  final key = await algorithm.deriveKey(
    secretKey: crypto_lib.SecretKey(utf8.encode(password)),
    nonce: salt,
  );
  final hash = await key.extractBytes();
  return '\$argon2id\$v=19\$m=$memoryKib,t=$timeCost,p=1\$${_b64(salt)}\$${_b64(hash)}';
}

Future<bool> verifyPassword(String password, String encoded) async {
  try {
    final parts = encoded.split(r'$');
    // ["", "argon2id", "v=19", "m=...,t=...,p=...", salt, hash]
    if (parts.length != 6 || parts[1] != 'argon2id') return false;
    final params = <String, int>{};
    for (final item in parts[3].split(',')) {
      final pair = item.split('=');
      if (pair.length == 2) {
        final value = int.tryParse(pair[1]);
        if (value != null) params[pair[0]] = value;
      }
    }
    final memory = params['m'];
    final iterations = params['t'];
    final parallelism = params['p'];
    if (memory == null || iterations == null || parallelism == null) {
      return false;
    }
    final salt = base64.decode(parts[4]);
    final expected = base64.decode(parts[5]);
    final algorithm = crypto_lib.Argon2id(
      memory: memory,
      parallelism: parallelism,
      iterations: iterations,
      hashLength: expected.length,
    );
    final key = await algorithm.deriveKey(
      secretKey: crypto_lib.SecretKey(utf8.encode(password)),
      nonce: salt,
    );
    final actual = await key.extractBytes();
    return _constantTimeEquals(actual, expected);
  } catch (_) {
    return false;
  }
}

bool _constantTimeEquals(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var index = 0; index < a.length; index++) {
    diff |= a[index] ^ b[index];
  }
  return diff == 0;
}

class TokenService {
  TokenService(this.ttlMin, {String? secret})
      : _secret = utf8.encode(
          (secret == null || secret.isEmpty)
              ? 'pq-dev-secret-change-me'
              : secret,
        );

  final int ttlMin;
  final List<int> _secret;
  final Set<String> _revoked = <String>{};
  bool usedDevelopmentSecret = false;

  String issue(int userId, String username, String role) {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final claims = Claims(
      sub: userId,
      username: username,
      role: role,
      iat: now,
      exp: now + ttlMin * 60,
      jti: newTraceId('tok'),
    );
    final payload = _b64UrlEncode(utf8.encode(jsonEncode(claims.toJson())));
    final signature = crypto.Hmac(crypto.sha256, _secret)
        .convert(ascii.encode(payload))
        .bytes;
    return '$payload.${_b64UrlEncode(signature)}';
  }

  Claims verify(String token) {
    final invalid = AppError.unauthenticated('令牌无效或已过期');
    final parts = token.split('.');
    if (parts.length != 2) throw invalid;
    final payload = parts[0];
    final signature = parts[1];
    if (_revoked.contains(token)) throw invalid;

    final actual = _b64UrlDecode(signature);
    final expected = crypto.Hmac(crypto.sha256, _secret)
        .convert(ascii.encode(payload))
        .bytes;
    if (!_constantTimeEquals(actual, expected)) throw invalid;

    try {
      final data = jsonDecode(utf8.decode(_b64UrlDecode(payload)));
      if (data is! Map<String, Object?>) throw invalid;
      final claims = Claims(
        sub: data['sub']! as int,
        username: data['username']! as String,
        role: data['role']! as String,
        iat: data['iat']! as int,
        exp: data['exp']! as int,
        jti: data['jti']! as String,
      );
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      if (claims.exp <= now) throw invalid;
      return claims;
    } on AppError {
      rethrow;
    } catch (_) {
      throw invalid;
    }
  }

  void revoke(String token) => _revoked.add(token);
}
