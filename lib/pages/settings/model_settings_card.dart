import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:quote/components/icons/app_icons.dart';
import 'package:quote/components/icons/local_icon.dart';
import 'package:quote/constants/app_constants.dart';
import 'package:quote/llm/llm_config_manager.dart';
import 'package:quote/llm/llm_types.dart';
import 'package:quote/llm/openai_client.dart';

/// 设置页的「模型服务」区块：填写自己的 API Key 后即可在对话中使用大模型。
///
/// 配置只保存在本机（[LlmConfigManager]），支持任意 OpenAI 兼容接口；
/// 「测试连接」会真实发起一次极小的请求，便于用户确认 Key 与地址可用。
class ModelSettingsSection extends StatefulWidget {
  const ModelSettingsSection({super.key});

  @override
  State<ModelSettingsSection> createState() => _ModelSettingsSectionState();
}

class _ModelSettingsSectionState extends State<ModelSettingsSection> {
  final TextEditingController _baseUrl = TextEditingController();
  final TextEditingController _apiKey = TextEditingController();
  final TextEditingController _model = TextEditingController();
  final TextEditingController _fileRoot = TextEditingController();

  String _providerId = 'custom';
  bool _obscureKey = true;
  bool _busy = false;
  String? _status;
  bool _statusOk = false;

  @override
  void initState() {
    super.initState();
    final config = LlmConfigManager.instance.value;
    _providerId =
        llmProviderPresets.any((preset) => preset.id == config.providerId)
            ? config.providerId
            : 'custom';
    _baseUrl.text = config.baseUrl;
    _apiKey.text = config.apiKey;
    _model.text = config.model;
    _fileRoot.text = config.fileRoot;
  }

  @override
  void dispose() {
    _baseUrl.dispose();
    _apiKey.dispose();
    _model.dispose();
    _fileRoot.dispose();
    super.dispose();
  }

  LlmConfig get _config => LlmConfig(
        providerId: _providerId,
        baseUrl: _baseUrl.text,
        apiKey: _apiKey.text,
        model: _model.text,
        temperature: LlmConfigManager.instance.value.temperature,
        fileRoot: _fileRoot.text,
      );

  /// 当前服务商推荐的模型名；服务商会不断下线旧模型，选中即可填入。
  List<String> get _suggestedModels {
    for (final preset in llmProviderPresets) {
      if (preset.id == _providerId) return preset.suggestedModels;
    }
    return const <String>[];
  }

  void _applyPreset(String? id) {
    if (id == null) return;
    final preset = llmProviderPresets.firstWhere((preset) => preset.id == id);
    setState(() {
      _providerId = id;
      if (preset.baseUrl.isNotEmpty) _baseUrl.text = preset.baseUrl;
      if (preset.defaultModel.isNotEmpty) _model.text = preset.defaultModel;
      _status = null;
    });
  }

  Future<void> _save() async {
    await LlmConfigManager.instance.save(_config);
    if (!mounted) return;
    setState(() {
      _status = AppStrings.modelSaved;
      _statusOk = true;
    });
  }

  Future<void> _test() async {
    final config = _config;
    if (!config.isConfigured) {
      setState(() {
        _status = AppStrings.modelMissingFields;
        _statusOk = false;
      });
      return;
    }
    setState(() {
      _busy = true;
      _status = AppStrings.modelTesting;
      _statusOk = false;
    });
    try {
      final events = const OpenAiCompatibleClient().streamChat(
        config: config,
        messages: const <LlmMessage>[
          LlmMessage(role: LlmRole.user, content: '请只回复：OK'),
        ],
        maxTokens: 16,
      );
      await events
          .firstWhere(
              (event) => event is LlmTextDelta || event is LlmStreamDone)
          .timeout(const Duration(seconds: 60));
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = AppStrings.modelTestSuccess;
        _statusOk = true;
      });
    } on TimeoutException {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = '${AppStrings.modelTimeout}\n${AppStrings.modelQueueHint}';
        _statusOk = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status =
            '${AppStrings.modelTestFailed}：$error\n${AppStrings.modelCheckHint}';
        _statusOk = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final configured = _config.isConfigured;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            AppStrings.modelSection,
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    AppIcon(
                      AppIcons.assistant,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        '接入你自己的大模型服务',
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                    Chip(
                      label: Text(
                        configured
                            ? AppStrings.modelReady
                            : AppStrings.modelNotReady,
                      ),
                      backgroundColor: configured
                          ? theme.colorScheme.primaryContainer
                          : theme.colorScheme.surfaceContainerHighest,
                      labelStyle: theme.textTheme.labelSmall?.copyWith(
                        color: configured
                            ? theme.colorScheme.onPrimaryContainer
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _providerId,
                  decoration: const InputDecoration(
                    labelText: AppStrings.modelProviderLabel,
                    isDense: true,
                  ),
                  items: <DropdownMenuItem<String>>[
                    for (final preset in llmProviderPresets)
                      DropdownMenuItem<String>(
                        value: preset.id,
                        child: Text(preset.name),
                      ),
                  ],
                  onChanged: _busy ? null : _applyPreset,
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _baseUrl,
                  enabled: !_busy,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: AppStrings.modelBaseUrlLabel,
                    hintText: AppStrings.modelBaseUrlHint,
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _apiKey,
                  enabled: !_busy,
                  obscureText: _obscureKey,
                  decoration: InputDecoration(
                    labelText: AppStrings.modelApiKeyLabel,
                    hintText: AppStrings.modelApiKeyHint,
                    isDense: true,
                    suffixIcon: IconButton(
                      tooltip: _obscureKey ? '显示' : '隐藏',
                      icon: AppIcon(
                        _obscureKey ? AppIcons.search : AppIcons.close,
                        size: 16,
                      ),
                      onPressed: () =>
                          setState(() => _obscureKey = !_obscureKey),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                DropdownMenu<String>(
                  controller: _model,
                  initialSelection:
                      _model.text.trim().isEmpty ? null : _model.text.trim(),
                  enableFilter: true,
                  requestFocusOnTap: true,
                  label: const Text(AppStrings.modelNameLabel),
                  hintText: AppStrings.modelNameHint,
                  menuHeight: 280,
                  expandedInsets: EdgeInsets.zero,
                  dropdownMenuEntries: <DropdownMenuEntry<String>>[
                    for (final model in _suggestedModels)
                      DropdownMenuEntry<String>(value: model, label: model),
                  ],
                  onSelected: (value) {
                    if (value == null) return;
                    setState(() {
                      _model.text = value;
                      _status = null;
                    });
                  },
                ),
                if (_providerId == 'zhipu') ...[
                  const SizedBox(height: 6),
                  Text(
                    AppStrings.modelQueueHint,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                TextField(
                  controller: _fileRoot,
                  enabled: !_busy,
                  decoration: const InputDecoration(
                    labelText: AppStrings.modelFileRootLabel,
                    hintText: AppStrings.modelFileRootHint,
                    helperText: AppStrings.modelFileRootHelper,
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _busy ? null : _test,
                        icon: _busy
                            ? SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: theme.colorScheme.primary,
                                ),
                              )
                            : AppIcon(AppIcons.bolt, size: 16),
                        label: const Text(AppStrings.modelTest),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _busy ? null : _save,
                        icon: AppIcon(
                          AppIcons.done,
                          size: 16,
                          color: theme.colorScheme.onPrimary,
                        ),
                        label: const Text(AppStrings.modelSave),
                      ),
                    ),
                  ],
                ),
                if (_status != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _status!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: _statusOk
                          ? theme.colorScheme.primary
                          : theme.colorScheme.error,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Text(
                  AppStrings.modelLocalNote,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
