/// 按平台选择目录解析实现。
library;

export 'app_paths_io.dart' if (dart.library.js_interop) 'app_paths_web.dart';
