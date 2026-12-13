import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart' show rootBundle;
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';

import 'lan_api.dart';

const String _indexAsset = 'assets/phone_web/index.html';
const String _tokenHeader = 'x-lan-token';

/// 局域网访问服务：桌面端监听端口，手机扫码后用浏览器访问。
///
/// 所有 `/api/*` 请求都需要 [token]（二维码 URL 中携带），
/// 避免同一网络内的其他设备直接读取报价数据。
class LanServer {
  LanServer._(this._httpServer, this.token, this.urls);

  final HttpServer _httpServer;

  /// 一次性访问令牌，随二维码 URL 下发。
  final String token;

  /// 可访问的局域网地址（已带令牌），首个为主地址。
  final List<String> urls;

  int get port => _httpServer.port;

  String get url => urls.first;

  static Future<LanServer> start({
    required LanApi api,
    int port = 8787,
    int attempts = 10,
    String? indexHtml,
    String? bindAddress,
  }) async {
    final token = _newToken();
    final page = indexHtml ?? await rootBundle.loadString(_indexAsset);
    final handler = _buildHandler(api: api, token: token, page: page);
    final address = bindAddress == null
        ? InternetAddress.anyIPv4
        : (InternetAddress.tryParse(bindAddress) ?? InternetAddress.anyIPv4);

    HttpServer? httpServer;
    for (var i = 0; i < attempts; i++) {
      final candidate = port == 0 ? 0 : port + i;
      try {
        httpServer = await HttpServer.bind(address, candidate);
        break;
      } on SocketException {
        if (port == 0) rethrow;
      }
    }
    if (httpServer == null) {
      throw StateError('端口 $port..${port + attempts - 1} 均被占用');
    }

    shelf_io.serveRequests(httpServer, handler);
    final urls = await _lanUrls(httpServer.port, token);
    return LanServer._(httpServer, token, urls);
  }

  Future<void> stop() => _httpServer.close(force: true);

  static Handler _buildHandler({
    required LanApi api,
    required String token,
    required String page,
  }) {
    final router = Router()
      ..get(
        '/',
        (Request request) => Response.ok(
          page,
          headers: const {'content-type': 'text/html; charset=utf-8'},
        ),
      )
      ..get('/api/health', (Request request) => _json(api.health()))
      ..get('/api/bootstrap', (Request request) => _json(api.bootstrap()))
      ..get('/api/inquiries', (Request request) {
        final raw = request.url.queryParameters['limit'];
        final limit = (int.tryParse(raw ?? '') ?? 20).clamp(1, 100);
        return _json(api.listInquiries(limit: limit));
      })
      ..get('/api/inquiries/<id>', (Request request, String id) {
        final data = api.getInquiry(int.tryParse(id) ?? -1);
        if (data == null) {
          return _json(
            <String, Object?>{'error': 'NOT_FOUND', 'message': '询价任务不存在'},
            status: 404,
          );
        }
        return _json(data);
      });

    return (Request request) {
      if (request.url.path.startsWith('api/')) {
        final provided =
            request.headers[_tokenHeader] ?? request.url.queryParameters['token'];
        if (provided == null || !_constantTimeEquals(provided, token)) {
          return _json(
            <String, Object?>{'error': 'UNAUTHORIZED', 'message': '访问令牌无效'},
            status: 401,
          );
        }
      }
      try {
        return router.call(request);
      } catch (error) {
        return _json(
          <String, Object?>{'error': 'INTERNAL_ERROR', 'message': '$error'},
          status: 500,
        );
      }
    };
  }

  /// 枚举可用的局域网 IPv4 地址；家庭/办公网段优先。
  static Future<List<String>> _lanUrls(int port, String token) async {
    final candidates = <String>[];
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
        includeLinkLocal: false,
      );
      for (final interface in interfaces) {
        for (final address in interface.addresses) {
          if (!_isPrivateIPv4(address.address)) continue;
          candidates.add(address.address);
        }
      }
    } on OSError {
      // 忽略：退化为回环地址。
    }
    candidates.sort((a, b) => _priority(a).compareTo(_priority(b)));
    final urls = <String>[
      for (final ip in candidates) 'http://$ip:$port/?token=$token',
      'http://127.0.0.1:$port/?token=$token',
    ];
    return urls;
  }

  static int _priority(String ip) {
    if (ip.startsWith('192.168.')) return 0;
    if (ip.startsWith('10.')) return 1;
    if (ip.startsWith('172.')) return 2;
    return 3;
  }

  static bool _isPrivateIPv4(String ip) {
    final parts = ip.split('.');
    if (parts.length != 4) return false;
    final values = parts.map(int.tryParse).toList();
    if (values.any((value) => value == null)) return false;
    final a = values[0]!;
    final b = values[1]!;
    if (a == 10) return true;
    if (a == 192 && b == 168) return true;
    if (a == 172 && b >= 16 && b <= 31) return true;
    if (a == 100 && b >= 64 && b <= 127) return true;
    return false;
  }

  static String _newToken() {
    final random = Random.secure();
    final bytes = List<int>.generate(18, (_) => random.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}

Response _json(Object? data, {int status = 200}) => Response(
      status,
      body: jsonEncode(data),
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );
