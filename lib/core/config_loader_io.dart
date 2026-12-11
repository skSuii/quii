/// 配置文件加载（原生端）。
library;

import 'dart:convert';
import 'dart:io';

import 'config.dart';
import 'errors.dart';

/// 加载配置；`path` 为空时尝试默认路径，文件缺失则使用内置默认值。
Config loadConfig({String? path, required String baseDir}) {
  final explicit = path != null;
  final rawPath = path ??
      Platform.environment['PQ_SERVER_CONFIG'] ??
      defaultConfigPath;
  final configFile = File(
    File(rawPath).isAbsolute ? rawPath : '$baseDir${Platform.pathSeparator}$rawPath',
  );
  var loadedFromDefault = true;

  String contents = '';
  if (configFile.existsSync()) {
    try {
      contents = configFile.readAsStringSync();
    } on FileSystemException catch (error) {
      throw AppError.config('配置文件读取失败: ${configFile.path}').withCause('$error');
    }
    loadedFromDefault = false;
  } else if (explicit) {
    throw AppError.config('配置文件不存在: ${configFile.path}');
  }

  if (contents.trim().isEmpty) {
    final config = Config.defaults(baseDir: baseDir);
    config.loadedFromDefault = loadedFromDefault;
    config.validate();
    return config;
  }

  final Object? parsed;
  try {
    parsed = jsonDecode(contents);
  } on FormatException catch (error) {
    throw AppError.config('配置文件 ${configFile.path} 解析失败: $error');
  }
  if (parsed is! Map<String, Object?>) {
    throw AppError.config('配置文件 ${configFile.path} 顶层必须是对象');
  }

  final config = Config.fromJson(parsed, baseDir: baseDir);
  config.loadedFromDefault = loadedFromDefault;
  return config;
}
