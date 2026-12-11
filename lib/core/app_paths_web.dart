/// Web 端目录解析：浏览器没有文件系统，配置使用内置默认值。
library;

class AppPaths {
  AppPaths({this.baseDir = '.'});

  final String baseDir;

  String get configFile => 'config/server.json';

  String get dataDir => 'data';

  static AppPaths resolve() => AppPaths();
}

/// 浏览器没有文件系统：目录操作是空操作。
String ensureDirectory(String path) => path;
