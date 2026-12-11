import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:quote/components/icons/app_icons.dart';
import 'package:quote/components/icons/local_icon.dart';
import 'package:quote/constants/app_constants.dart';
import 'package:quote/llm/llm_client.dart';
import 'package:quote/llm/llm_client_factory.dart';
import 'package:quote/llm/llm_config_manager.dart';
import 'package:quote/llm/llm_types.dart';

/// 设置页的「模型服务」区块：填写自己的 API Key 后即可在对话中使用大模型。
///
/// 配置只保存在本机（[LlmConfigManager]），支持 OpenAI 兼容、
/// Anthropic Messages 与 Google Gemini 三种协议；「测试连接」会真实发起
/// 一次极小的请求，便于用户确认 Key 与地址可用。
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
  LlmApiProtocol _protocol = LlmApiProtocol.openAiCompatible;
  bool _obscureKey = true;
  bool _busy = false;
  bool _advancedOpen = false;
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
    _protocol = config.protocol;
    _baseUrl.text = config.baseUrl;
    _apiKey.text = config.apiKey;
    _model.text = config.model;
    _fileRoot.text = config.fileRoot;
    // 地址 / 模型变化时实时更新右上角的「已就绪」状态。
    _baseUrl.addListener(_refreshStatus);
    _model.addListener(_refreshStatus);
  }

  @override
  void dispose() {
    _baseUrl
      ..removeListener(_refreshStatus)
      ..dispose();
    _model
      ..removeListener(_refreshStatus)
      ..dispose();
    _apiKey.dispose();
    _fileRoot.dispose();
    super.dispose();
  }

  void _refreshStatus() {
    if (mounted) setState(() {});
  }

  LlmConfig get _config => LlmConfig(
    providerId: _providerId,
    protocol: _protocol,
    baseUrl: _baseUrl.text,
    apiKey: _apiKey.text,
    model: _model.text,
    temperature: LlmConfigManager.instance.value.temperature,
    fileRoot: _fileRoot.text,
  );

  LlmProviderPreset? get _preset => llmPresetById(_providerId);

  /// 当前服务商推荐的模型名；服务商会不断下线旧模型，选中即可填入。
  List<String> get _suggestedModels => _preset?.suggestedModels ?? const [];

  void _applyPreset(String? id) {
    if (id == null) return;
    final preset = llmProviderPresets.firstWhere((preset) => preset.id == id);
    setState(() {
      _providerId = id;
      _protocol = preset.protocol;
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
      final events = createLlmClient(config).streamChat(
        config: config,
        messages: const <LlmMessage>[
          LlmMessage(role: LlmRole.user, content: '请只回复：OK'),
        ],
        maxTokens: 16,
      );
      await events
          .firstWhere(
            (event) => event is LlmTextDelta || event is LlmStreamDone,
          )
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
    final scheme = theme.colorScheme;
    final configured = _config.isConfigured;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _buildHeader(theme, configured),
            const SizedBox(height: 20),
            LayoutBuilder(
              builder: (context, constraints) {
                final twoColumns = constraints.maxWidth >= 560;
                final provider = DropdownButtonFormField<String>(
                  initialValue: _providerId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: AppStrings.modelProviderLabel,
                    isDense: true,
                  ),
                  items: <DropdownMenuItem<String>>[
                    for (final preset in llmProviderPresets)
                      DropdownMenuItem<String>(
                        value: preset.id,
                        child: Text(
                          preset.name,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: _busy ? null : _applyPreset,
                );
                final protocol = DropdownButtonFormField<LlmApiProtocol>(
                  // 协议可能随服务商切换而变，用 key 强制重建以同步显示。
                  key: ValueKey<LlmApiProtocol>(_protocol),
                  initialValue: _protocol,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: AppStrings.modelProtocolLabel,
                    helperText: AppStrings.modelProtocolHint,
                    isDense: true,
                  ),
                  items: <DropdownMenuItem<LlmApiProtocol>>[
                    for (final protocol in LlmApiProtocol.values)
                      DropdownMenuItem<LlmApiProtocol>(
                        value: protocol,
                        child: Text(protocol.label),
                      ),
                  ],
                  onChanged: _busy
                      ? null
                      : (value) {
                          if (value == null) return;
                          setState(() {
                            _protocol = value;
                            _status = null;
                          });
                        },
                );
                if (!twoColumns) {
                  return Column(
                    children: <Widget>[
                      provider,
                      const SizedBox(height: 12),
                      protocol,
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(child: provider),
                    const SizedBox(width: 12),
                    Expanded(child: protocol),
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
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
            const SizedBox(height: 12),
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
                  onPressed: () => setState(() => _obscureKey = !_obscureKey),
                ),
              ),
            ),
            const SizedBox(height: 12),
            DropdownMenu<String>(
              controller: _model,
              initialSelection: _model.text.trim().isEmpty
                  ? null
                  : _model.text.trim(),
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
            if ((_preset?.note ?? '').isNotEmpty) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                _preset!.note,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _busy
                    ? null
                    : () => setState(() => _advancedOpen = !_advancedOpen),
                icon: AnimatedRotation(
                  turns: _advancedOpen ? 0.25 : 0,
                  duration: AppDurations.toggleAnimation,
                  child: AppIcon(AppIcons.chevronRight, size: 14),
                ),
                label: Text(
                  _advancedOpen
                      ? AppStrings.settingsAdvancedHide
                      : AppStrings.settingsAdvanced,
                ),
              ),
            ),
            AnimatedSize(
              duration: AppDurations.toggleAnimation,
              alignment: Alignment.topCenter,
              child: _advancedOpen
                  ? Padding(
                      padding: const EdgeInsets.only(top: 4, bottom: 8),
                      child: TextField(
                        controller: _fileRoot,
                        enabled: !_busy,
                        decoration: const InputDecoration(
                          labelText: AppStrings.modelFileRootLabel,
                          hintText: AppStrings.modelFileRootHint,
                          helperText: AppStrings.modelFileRootHelper,
                          isDense: true,
                        ),
                      ),
                    )
                  : const SizedBox(width: double.infinity),
            ),
            const SizedBox(height: 8),
            _buildActions(theme),
            if (_status != null) ...<Widget>[
              const SizedBox(height: 12),
              _buildStatusBanner(theme),
            ],
            const SizedBox(height: 12),
            Text(
              AppStrings.modelLocalNote,
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(ThemeData theme, bool configured) {
    final scheme = theme.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: scheme.primaryContainer.withValues(alpha: 0.7),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Center(
            child: AppIcon(
              AppIcons.assistant,
              size: 20,
              color: scheme.onPrimaryContainer,
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                AppStrings.modelCardTitle,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                AppStrings.modelCardHint,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        _StatusPill(ready: configured),
      ],
    );
  }

  Widget _buildActions(ThemeData theme) {
    final testButton = OutlinedButton.icon(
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
    );
    final saveButton = FilledButton.icon(
      onPressed: _busy ? null : _save,
      icon: AppIcon(
        AppIcons.done,
        size: 16,
        color: theme.colorScheme.onPrimary,
      ),
      label: const Text(AppStrings.modelSave),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 480) {
          return Row(
            children: <Widget>[
              Expanded(child: testButton),
              const SizedBox(width: 10),
              Expanded(child: saveButton),
            ],
          );
        }
        return Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: <Widget>[testButton, const SizedBox(width: 10), saveButton],
        );
      },
    );
  }

  Widget _buildStatusBanner(ThemeData theme) {
    final color = _statusOk
        ? theme.colorScheme.primary
        : theme.colorScheme.error;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          AppIcon(
            _statusOk ? AppIcons.done : AppIcons.close,
            size: 16,
            color: color,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _status!,
              style: theme.textTheme.bodySmall?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}

/// 带状态圆点的胶囊标签。
class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.ready});

  final bool ready;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = ready ? scheme.primary : scheme.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: ready
            ? scheme.primaryContainer.withValues(alpha: 0.6)
            : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(shape: BoxShape.circle, color: color),
          ),
          const SizedBox(width: 6),
          Text(
            ready ? AppStrings.modelReady : AppStrings.modelNotReady,
            style: theme.textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
