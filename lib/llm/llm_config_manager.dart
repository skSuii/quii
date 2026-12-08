import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:quote/llm/llm_types.dart';
import 'package:quote/manager/persistence_manager.dart';

/// 模型服务配置管理器：跨页面读取、跨启动持久化。
///
/// 配置保存在 [PersistenceManager]（Windows 下为
/// `%APPDATA%/quote/preferences.json`）。API Key 只留在本机，不进入仓库、
/// 不进入数据库，也不会出现在日志里。
class LlmConfigManager extends ValueNotifier<LlmConfig> {
  LlmConfigManager._() : super(const LlmConfig());

  static final LlmConfigManager instance = LlmConfigManager._();

  bool _initialized = false;

  bool get isInitialized => _initialized;

  /// 启动时读取已保存的配置；可重复调用。
  Future<void> init() async {
    if (_initialized) return;
    final raw = await PersistenceManager.instance
        .getString(PersistenceKeys.llmConfig);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          value = LlmConfig.fromJson(Map<String, Object?>.from(decoded));
        }
      } on FormatException {
        // 配置损坏时回到空配置，不阻断启动。
      }
    }
    _initialized = true;
  }

  /// 保存并立即生效。
  Future<void> save(LlmConfig config) async {
    value = config;
    await PersistenceManager.instance.setString(
      PersistenceKeys.llmConfig,
      jsonEncode(config.toJson()),
    );
  }

  /// 清空模型配置（恢复默认设置时使用）。
  Future<void> reset() async {
    value = const LlmConfig();
    await PersistenceManager.instance.remove(PersistenceKeys.llmConfig);
  }
}
