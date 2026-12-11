/// 按平台选择配置加载实现。
library;

export 'config_loader_io.dart' if (dart.library.js_interop) 'config_loader_web.dart';
