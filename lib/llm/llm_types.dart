/// 大模型接入的基础类型：服务商预设、模型配置、消息与工具定义。
///
/// 统一按 OpenAI 兼容的 Chat Completions 协议描述，这样 OpenAI、DeepSeek、
/// 通义千问、Kimi、GLM、Ollama 等服务商只需要换 Base URL / API Key / 模型名。
library;

import 'dart:convert';

/// 预置服务商：只提供默认值，用户可以在设置页随时修改。
class LlmProviderPreset {
  const LlmProviderPreset({
    required this.id,
    required this.name,
    required this.baseUrl,
    required this.defaultModel,
    this.suggestedModels = const <String>[],
  });

  final String id;
  final String name;

  /// 兼容接口的 Base URL（不含 `/chat/completions`）。
  final String baseUrl;

  /// 该服务商的常用模型名，仅作为默认值。
  final String defaultModel;

  /// 设置页展示的推荐模型（可一键填入）；模型下线时以服务商文档为准。
  final List<String> suggestedModels;
}

/// 常用服务商预设。模型名只是默认值，具体可用模型以服务商当前文档为准。
const List<LlmProviderPreset> llmProviderPresets = <LlmProviderPreset>[
  LlmProviderPreset(
    id: 'openai',
    name: 'OpenAI',
    baseUrl: 'https://api.openai.com/v1',
    defaultModel: 'gpt-4o-mini',
    suggestedModels: <String>['gpt-4o-mini', 'gpt-4o'],
  ),
  LlmProviderPreset(
    id: 'deepseek',
    name: 'DeepSeek',
    baseUrl: 'https://api.deepseek.com/v1',
    defaultModel: 'deepseek-chat',
    suggestedModels: <String>['deepseek-chat', 'deepseek-reasoner'],
  ),
  LlmProviderPreset(
    id: 'qwen',
    name: '通义千问',
    baseUrl: 'https://dashscope.aliyuncs.com/compatible-mode/v1',
    defaultModel: 'qwen-plus',
    suggestedModels: <String>['qwen-plus', 'qwen-turbo', 'qwen-max'],
  ),
  LlmProviderPreset(
    id: 'moonshot',
    name: 'Kimi（Moonshot）',
    baseUrl: 'https://api.moonshot.cn/v1',
    defaultModel: 'moonshot-v1-8k',
    suggestedModels: <String>['moonshot-v1-8k', 'kimi-latest'],
  ),
  LlmProviderPreset(
    id: 'zhipu',
    name: '智谱 GLM',
    baseUrl: 'https://open.bigmodel.cn/api/paas/v4',
    // 当前永久免费的文本模型；旧的 glm-4-flash 已下线，填它会被服务端判为「模型不存在」。
    defaultModel: 'glm-4.7-flash',
    suggestedModels: <String>['glm-4.7-flash', 'glm-4-flash-250414'],
  ),
  LlmProviderPreset(
    id: 'ollama',
    name: 'Ollama（本机）',
    baseUrl: 'http://127.0.0.1:11434/v1',
    defaultModel: 'qwen2.5:7b',
    suggestedModels: <String>['qwen2.5:7b', 'llama3.1'],
  ),
  LlmProviderPreset(
    id: 'custom',
    name: '自定义',
    baseUrl: '',
    defaultModel: '',
  ),
];

/// 用户自己的模型服务配置。
///
/// [apiKey] 只保存在本机偏好文件中，不会上传到任何服务器；请求时只发往
/// [baseUrl] 指向的服务商。
class LlmConfig {
  const LlmConfig({
    this.providerId = 'custom',
    this.baseUrl = '',
    this.apiKey = '',
    this.model = '',
    this.temperature = 0.7,
    this.fileRoot = '',
  });

  final String providerId;
  final String baseUrl;
  final String apiKey;
  final String model;
  final double temperature;

  /// 文件工具允许访问的根目录；为空时使用用户主目录。
  final String fileRoot;

  /// 是否已具备发起对话的最小配置（本机 Ollama 等场景可以不填 Key）。
  bool get isConfigured =>
      baseUrl.trim().isNotEmpty && model.trim().isNotEmpty;

  /// 实际请求地址：Base URL 末尾的斜杠会被去掉，已带完整路径时原样使用。
  String get endpointUrl {
    final raw = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (raw.isEmpty) return '';
    if (raw.endsWith('/chat/completions')) return raw;
    return '$raw/chat/completions';
  }

  /// 用于界面展示的模型名。
  String get displayName => model.trim().isEmpty ? '未配置模型' : model.trim();

  LlmConfig copyWith({
    String? providerId,
    String? baseUrl,
    String? apiKey,
    String? model,
    double? temperature,
    String? fileRoot,
  }) {
    return LlmConfig(
      providerId: providerId ?? this.providerId,
      baseUrl: baseUrl ?? this.baseUrl,
      apiKey: apiKey ?? this.apiKey,
      model: model ?? this.model,
      temperature: temperature ?? this.temperature,
      fileRoot: fileRoot ?? this.fileRoot,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'providerId': providerId,
        'baseUrl': baseUrl,
        'apiKey': apiKey,
        'model': model,
        'temperature': temperature,
        'fileRoot': fileRoot,
      };

  factory LlmConfig.fromJson(Map<String, Object?> json) {
    final rawTemperature = json['temperature'];
    return LlmConfig(
      providerId: json['providerId'] as String? ?? 'custom',
      baseUrl: json['baseUrl'] as String? ?? '',
      apiKey: json['apiKey'] as String? ?? '',
      model: json['model'] as String? ?? '',
      temperature: rawTemperature is num
          ? rawTemperature.toDouble().clamp(0, 2).toDouble()
          : 0.7,
      fileRoot: json['fileRoot'] as String? ?? '',
    );
  }
}

/// 对话消息的角色，与 OpenAI Chat Completions 对齐。
enum LlmRole {
  system,
  user,
  assistant,
  tool,
}

/// 一次工具调用：模型给出名称与 JSON 参数，由客户端执行后把结果回填。
class LlmToolCall {
  const LlmToolCall({
    required this.id,
    required this.name,
    required this.arguments,
  });

  final String id;
  final String name;

  /// 原始 JSON 字符串（流式返回时会被分片拼接）。
  final String arguments;

  /// 解析后的参数；非法 JSON 时返回空表，由执行器按缺参处理。
  Map<String, Object?> get argumentsMap {
    try {
      final decoded = arguments.trim().isEmpty
          ? const <String, Object?>{}
          : jsonDecodeLoose(arguments);
      if (decoded is Map) return Map<String, Object?>.from(decoded);
    } on FormatException {
      // 模型偶尔会返回不完整的 JSON，交给工具执行器报参数缺失。
    }
    return const <String, Object?>{};
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'type': 'function',
        'function': <String, Object?>{
          'name': name,
          'arguments': arguments,
        },
      };
}

/// 供模型使用的工具定义（JSON Schema 描述参数）。
class LlmTool {
  const LlmTool({
    required this.name,
    required this.description,
    required this.parameters,
  });

  final String name;
  final String description;
  final Map<String, Object?> parameters;

  Map<String, Object?> toJson() => <String, Object?>{
        'type': 'function',
        'function': <String, Object?>{
          'name': name,
          'description': description,
          'parameters': parameters,
        },
      };
}

/// 对话中的一条消息（含工具调用与工具结果）。
class LlmMessage {
  const LlmMessage({
    required this.role,
    required this.content,
    this.toolCalls = const <LlmToolCall>[],
    this.toolCallId,
  });

  final LlmRole role;
  final String content;
  final List<LlmToolCall> toolCalls;

  /// role 为 tool 时对应的工具调用 id。
  final String? toolCallId;

  Map<String, Object?> toJson() => <String, Object?>{
        'role': role.name,
        // 带工具调用的助手消息允许 content 为空；部分服务商要求此时为 null。
        'content': content.isEmpty && toolCalls.isNotEmpty ? null : content,
        if (toolCalls.isNotEmpty)
          'tool_calls': toolCalls.map((call) => call.toJson()).toList(),
        if (toolCallId != null) 'tool_call_id': toolCallId,
      };
}

/// 宽松 JSON 解析：部分服务商会把参数包成 Markdown 代码块。
Object? jsonDecodeLoose(String raw) {
  final text = raw.trim();
  final stripped = text.startsWith('```')
      ? text
          .replaceFirst(RegExp(r'^```[a-zA-Z]*\s*'), '')
          .replaceFirst(RegExp(r'\s*```$'), '')
      : text;
  return jsonDecode(stripped);
}
