import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../server/backend_lan_api.dart';
import '../server/lan_server.dart';

/// 手机访问的当前状态。
@immutable
class LanAccessState {
  const LanAccessState({
    this.running = false,
    this.url,
    this.urls = const <String>[],
    this.error,
  });

  final bool running;
  final String? url;
  final List<String> urls;
  final String? error;
}

/// 管理局域网服务的启停，供设置页展示二维码。
class LanManager {
  LanManager._();

  static final LanManager instance = LanManager._();

  final ValueNotifier<LanAccessState> state =
      ValueNotifier<LanAccessState>(const LanAccessState());

  LanServer? _server;

  Future<void> start() async {
    if (_server != null) return;
    try {
      final backend = await ApiClient.instance.ensureBackend();
      final server = await LanServer.start(api: BackendLanApi(backend));
      _server = server;
      state.value = LanAccessState(
        running: true,
        url: server.url,
        urls: server.urls,
      );
    } catch (error) {
      state.value = LanAccessState(error: '$error');
    }
  }

  Future<void> stop() async {
    final server = _server;
    _server = null;
    await server?.stop();
    state.value = const LanAccessState();
  }

  Future<void> toggle() => _server == null ? start() : stop();
}
