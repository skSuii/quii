/// 按平台选择环境变量实现。
library;

export 'environment_io.dart' if (dart.library.js_interop) 'environment_web.dart';
