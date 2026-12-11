/// 按平台选择平台判断实现。
library;

export 'platform_info_io.dart' if (dart.library.js_interop) 'platform_info_web.dart';
