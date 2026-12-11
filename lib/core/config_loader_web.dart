/// 配置文件加载（Web 端）：浏览器无法读取本地配置文件，使用默认值。
library;

import 'config.dart';

Config loadConfig({String? path, required String baseDir}) {
  final config = Config.defaults(baseDir: baseDir);
  config.validate();
  return config;
}
