/// 应用目录解析（桌面/移动端）。
library;

import 'dart:io';

import 'package:path/path.dart' as p;

class AppPaths {
  AppPaths({required this.baseDir});

  /// 配置与数据目录的基准：开发时为项目根目录，发布时为可执行文件目录。
  final String baseDir;

  String get configFile => p.join(baseDir, 'config', 'server.json');

  String get dataDir => p.join(baseDir, 'data');

  static AppPaths resolve() {
    final candidates = <Directory>[
      Directory.current,
      File(Platform.resolvedExecutable).parent,
    ];
    for (final start in candidates) {
      var directory = start.absolute;
      for (var depth = 0; depth < 8; depth++) {
        if (File(p.join(directory.path, 'pubspec.yaml')).existsSync()) {
          return AppPaths(baseDir: directory.path);
        }
        final parent = directory.parent;
        if (parent.path == directory.path) break;
        directory = parent;
      }
    }
    return AppPaths(baseDir: File(Platform.resolvedExecutable).parent.path);
  }
}

String ensureDirectory(String path) {
  Directory(path).createSync(recursive: true);
  return path;
}
