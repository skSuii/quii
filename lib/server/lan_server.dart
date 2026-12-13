/// 按平台选择局域网服务实现：桌面端真正监听端口，Web 端为空实现。
library;

export 'lan_server_io.dart' if (dart.library.js_interop) 'lan_server_stub.dart';
