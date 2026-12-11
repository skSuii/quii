/// 按平台选择数据库实现：原生端用 SQLite，Web 端为待接入的 WASM 占位。
library;

export 'database_api.dart';
export 'database_native.dart' if (dart.library.js_interop) 'database_web.dart';
