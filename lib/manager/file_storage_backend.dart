import 'dart:convert';
import 'dart:io';

import 'package:quote/manager/persistence_manager.dart';

/// 文件持久化后端：所有键值对保存在一个 JSON 文件里。
///
/// 默认路径：Windows `%APPDATA%/quote/preferences.json`，
/// 其他桌面平台 `~/.quote/preferences.json`。
/// 移动端在接入 path_provider 前先使用应用临时目录。
class FileStorageBackend implements StorageBackend {
  FileStorageBackend._(this._file, this._data);

  final File _file;
  final Map<String, String> _data;

  /// 串行化写盘：聊天等高频保存不会并发覆盖同一个临时文件。
  Future<void> _pending = Future<void>.value();

  /// 打开存储；测试可传入 [directory] 指向临时目录，正常启动使用默认目录。
  static Future<FileStorageBackend> open({Directory? directory}) async {
    final target = directory ?? _dataDirectory();
    await target.create(recursive: true);
    final file = File(
      '${target.path}${Platform.pathSeparator}preferences.json',
    );
    final data = <String, String>{};
    if (await file.exists()) {
      try {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            data[entry.key.toString()] = entry.value.toString();
          }
        }
      } on FormatException {
        // 文件损坏时忽略旧内容，避免应用无法启动；旧文件保留待人工排查。
      }
    }
    return FileStorageBackend._(file, data);
  }

  static Directory _dataDirectory() {
    final environment = Platform.environment;
    if (Platform.isWindows) {
      final base = environment['APPDATA'] ?? environment['LOCALAPPDATA'];
      if (base != null && base.isNotEmpty) {
        return Directory('$base${Platform.pathSeparator}quote');
      }
    } else if (Platform.isAndroid || Platform.isIOS) {
      // 未引入 path_provider 前使用应用临时目录；接入后替换为应用私有目录。
      return Directory(
        '${Directory.systemTemp.path}${Platform.pathSeparator}quote',
      );
    } else {
      final home = environment['HOME'];
      if (home != null && home.isNotEmpty) {
        return Directory('$home${Platform.pathSeparator}.quote');
      }
    }
    return Directory.current;
  }

  Future<void> _flush() {
    final snapshot = Map<String, String>.from(_data);
    _pending = _pending
        .catchError((Object _) {})
        .then((_) => _writeSnapshot(snapshot));
    return _pending;
  }

  Future<void> _writeSnapshot(Map<String, String> snapshot) async {
    final temporary = File('${_file.path}.tmp');
    await temporary.writeAsString(jsonEncode(snapshot), flush: true);
    if (await _file.exists()) {
      await _file.delete();
    }
    await temporary.rename(_file.path);
  }

  @override
  Future<String?> read(String key) async => _data[key];

  @override
  Future<void> write(String key, String value) async {
    _data[key] = value;
    await _flush();
  }

  @override
  Future<void> remove(String key) async {
    _data.remove(key);
    await _flush();
  }

  @override
  Future<void> clear() async {
    _data.clear();
    await _flush();
  }
}
