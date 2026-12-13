import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:quote/server/lan_api.dart';
import 'package:quote/server/lan_server.dart';

class _FakeLanApi implements LanApi {
  @override
  Map<String, Object?> bootstrap() => <String, Object?>{'schemaVersion': 4};

  @override
  Map<String, Object?>? getInquiry(int id) =>
      id == 7 ? <String, Object?>{'id': 7, 'title': '测试询价'} : null;

  @override
  Map<String, Object?> health() => <String, Object?>{'ok': true};

  @override
  Map<String, Object?> listInquiries({int limit = 20}) => <String, Object?>{
        'items': <Object?>[
          <String, Object?>{'id': 7, 'title': '测试询价'},
        ],
        'limit': limit,
      };
}

void main() {
  test('手机页面可访问，API 需要令牌', () async {
    final server = await LanServer.start(
      api: _FakeLanApi(),
      port: 0,
      indexHtml: '<h1>phone</h1>',
      bindAddress: '127.0.0.1',
    );
    addTearDown(server.stop);
    final base = 'http://127.0.0.1:${server.port}';

    final page = await http.get(Uri.parse('$base/'));
    expect(page.statusCode, 200);
    expect(page.body, contains('phone'));

    final denied = await http.get(Uri.parse('$base/api/health'));
    expect(denied.statusCode, 401);

    final wrong = await http.get(Uri.parse('$base/api/health?token=wrong'));
    expect(wrong.statusCode, 401);

    final health = await http.get(
      Uri.parse('$base/api/health?token=${server.token}'),
    );
    expect(health.statusCode, 200);
    expect(jsonDecode(health.body), <String, Object?>{'ok': true});

    final inquiries = await http.get(
      Uri.parse('$base/api/inquiries?limit=5'),
      headers: <String, String>{'X-Lan-Token': server.token},
    );
    expect(inquiries.statusCode, 200);
    final payload = jsonDecode(inquiries.body) as Map<String, Object?>;
    expect(payload['limit'], 5);

    final missing = await http.get(
      Uri.parse('$base/api/inquiries/999?token=${server.token}'),
    );
    expect(missing.statusCode, 404);

    final found = await http.get(
      Uri.parse('$base/api/inquiries/7?token=${server.token}'),
    );
    expect(found.statusCode, 200);
    expect(
      jsonDecode(found.body),
      <String, Object?>{'id': 7, 'title': '测试询价'},
    );
  });
}
