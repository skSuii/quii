import 'lan_api.dart';

/// Web 端不提供局域网服务：手机端本身就是 Web，不需要再起服务。
class LanServer {
  LanServer._();

  static Future<LanServer> start({
    required LanApi api,
    int port = 8787,
    int attempts = 10,
    String? indexHtml,
    String? bindAddress,
  }) async {
    throw UnsupportedError('局域网服务仅在桌面端可用');
  }

  String get url => throw UnsupportedError('局域网服务仅在桌面端可用');

  List<String> get urls => const <String>[];

  String get token => '';

  int get port => 0;

  Future<void> stop() async {}
}
