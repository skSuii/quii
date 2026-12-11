/// 大模型接入的基础类型：服务商预设、模型配置、消息与工具定义。
///
/// 主流服务商的接口分三类：
/// - OpenAI 兼容的 Chat Completions（OpenAI、DeepSeek、通义千问、Kimi、
///   GLM、讯飞星辰、豆包、混元、千帆、MiniMax、Ollama 等）；
/// - Anthropic Messages（Claude）；
/// - Google Gemini generateContent（Gemini）。
///
/// 其余差异（鉴权头、采样参数、max_tokens 字段名）由 [LlmConfig] 的
/// 能力判断与各协议客户端处理。
library;

import 'dart:convert';

/// 模型服务使用的接口协议。
enum LlmApiProtocol {
  openAiCompatible('OpenAI 兼容'),
  anthropic('Anthropic Messages'),
  gemini('Google Gemini');

  const LlmApiProtocol(this.label);

  /// 设置页展示的名称。
  final String label;
}

/// 思考强度（推理预算）。
///
/// 各服务商的字段名不同：OpenAI 兼容走 `reasoning_effort`，Claude 走
/// `thinking.budget_tokens`，Gemini 走 `thinkingConfig.thinkingBudget`。
enum LlmReasoningEffort {
  off(label: '关闭', budget: 0, openAiValue: ''),
  low(label: '低', budget: 1024, openAiValue: 'low'),
  medium(label: '中', budget: 4096, openAiValue: 'medium'),
  high(label: '高', budget: 12000, openAiValue: 'high');

  const LlmReasoningEffort({
    required this.label,
    required this.budget,
    required this.openAiValue,
  });

  final String label;
  final int budget;
  final String openAiValue;

  bool get enabled => this != LlmReasoningEffort.off;
}

/// 预置服务商：只提供默认值，用户可以在设置页随时修改。
class LlmProviderPreset {
  const LlmProviderPreset({
    required this.id,
    required this.name,
    required this.baseUrl,
    required this.defaultModel,
    this.suggestedModels = const <String>[],
    this.protocol = LlmApiProtocol.openAiCompatible,
    this.authHeaderName = 'Authorization',
    this.note = '',
  });

  final String id;
  final String name;

  /// 接口 Base URL（不含具体接口路径）。
  final String baseUrl;

  /// 该服务商的常用模型名，仅作为默认值。
  final String defaultModel;

  /// 设置页展示的推荐模型（可一键填入）；模型下线时以服务商文档为准。
  final List<String> suggestedModels;

  /// 该服务商默认使用的接口协议。
  final LlmApiProtocol protocol;

  /// OpenAI 兼容协议的鉴权头名称。
  ///
  /// 多数服务商是 `Authorization: Bearer <key>`；小米 MiMo 等使用
  /// `api-key: <key>`。
  final String authHeaderName;

  /// 设置页的服务商提示（Key 格式、模型名来源等）。
  final String note;
}

/// 常用服务商预设。模型名只是默认值，具体可用模型以服务商当前文档为准。
const List<LlmProviderPreset> llmProviderPresets = <LlmProviderPreset>[
  LlmProviderPreset(
    id: 'openai',
    name: 'OpenAI',
    baseUrl: 'https://api.openai.com/v1',
    defaultModel: 'gpt-6.2-sol',
    suggestedModels: <String>[
      'gpt-6.2-sol',
      'gpt-6.2-astra',
      'gpt-6.1-sol',
      'gpt-6-sol',
      'gpt-5.6-sol',
      'gpt-5.6-luna',
    ],
  ),
  LlmProviderPreset(
    id: 'anthropic',
    name: 'Anthropic（Claude）',
    baseUrl: 'https://api.anthropic.com',
    defaultModel: 'claude-sonnet-5-5',
    suggestedModels: <String>[
      'claude-sonnet-5-5',
      'claude-opus-5-5',
      'claude-haiku-5-5',
      'claude-fable-5-2',
      'claude-mythos-5-2',
    ],
    protocol: LlmApiProtocol.anthropic,
    note: 'API Key 以 sk-ant- 开头；请求走 Anthropic Messages 协议。',
  ),
  LlmProviderPreset(
    id: 'gemini',
    name: 'Google Gemini',
    baseUrl: 'https://generativelanguage.googleapis.com/v1beta',
    defaultModel: 'gemini-3.8-flash',
    suggestedModels: <String>[
      'gemini-3.8-flash',
      'gemini-4-carbon',
      'gemini-4-neon',
      'gemini-4-hydrogen',
      'gemini-3.6-flash',
      'gemini-3.1-pro-preview',
    ],
    protocol: LlmApiProtocol.gemini,
    note: 'API Key 在 Google AI Studio 创建；请求走 Gemini generateContent 协议。',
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
    note: '免费模型高峰期会排队或限流；连接超时可换用另一个免费模型或稍后再试。',
  ),
  LlmProviderPreset(
    id: 'xfyun',
    name: '讯飞星辰 MaaS',
    // OpenAI 兼容入口；模型广场里的 Spark-X2.6 系列都走这个地址。
    baseUrl: 'https://maas-api.cn-huabei-1.xf-yun.com/v2',
    defaultModel: 'spark-x2.6-4b',
    suggestedModels: <String>[
      'spark-x2.6-4b',
      'spark-x2.6',
      'spark-x2.6-preview',
      'spark-x2.5',
      'spark-x2.5-4b',
      'spark-x2.5-1.7b',
    ],
    note: 'API Key 在讯飞星辰 MaaS 控制台创建（ak- 开头）；采样参数由服务端固定。',
  ),
  LlmProviderPreset(
    id: 'mimo',
    name: '小米 MiMo',
    baseUrl: 'https://api.xiaomimimo.com/v1',
    defaultModel: 'mimo-v2.6-pro',
    suggestedModels: <String>[
      'mimo-v2.6-pro',
      'mimo-v2.5-pro',
      'mimo-v2-flash',
      'mimo-v2-omni',
    ],
    // MiMo 开放平台用 api-key 请求头，而不是 Bearer。
    authHeaderName: 'api-key',
    note: 'API Key 在 MiMo 开放平台创建；鉴权使用 api-key 请求头。',
  ),
  LlmProviderPreset(
    id: 'doubao',
    name: '字节豆包（火山方舟）',
    baseUrl: 'https://ark.cn-beijing.volces.com/api/v3',
    defaultModel: 'doubao-seed-2-1-pro-260915',
    suggestedModels: <String>[
      'doubao-seed-2-1-pro-260915',
      'doubao-seed-2-1-turbo-260628',
      'doubao-seed-2-1-lite-260915',
      'doubao-seed-2-0-lite-260428',
      'doubao-seed-evolving',
    ],
    note: '也可以填写方舟控制台里的推理接入点 ID（ep- 开头）。',
  ),
  LlmProviderPreset(
    id: 'hunyuan',
    name: '腾讯混元',
    baseUrl: 'https://api.hunyuan.cloud.tencent.com/v1',
    defaultModel: 'hy4',
    suggestedModels: <String>['hy4', 'hy4-flash'],
  ),
  LlmProviderPreset(
    id: 'qianfan',
    name: '百度千帆（文心）',
    baseUrl: 'https://qianfan.baidubce.com/v2',
    defaultModel: 'ernie-5.5-flash',
    suggestedModels: <String>['ernie-5.5-flash', 'ernie-4.5-turbo-128k'],
  ),
  LlmProviderPreset(
    id: 'minimax',
    name: 'MiniMax',
    baseUrl: 'https://api.minimaxi.com/v1',
    defaultModel: 'MiniMax-M2.7',
    suggestedModels: <String>['MiniMax-M2.7', 'MiniMax-M2.5'],
  ),
  LlmProviderPreset(
    id: 'siliconflow',
    name: '硅基流动 SiliconFlow',
    baseUrl: 'https://api.siliconflow.cn/v1',
    defaultModel: '',
    note: '模型名从硅基流动「模型广场」复制完整名称（如 deepseek-ai/ 开头）。',
  ),
  LlmProviderPreset(
    id: 'openrouter',
    name: 'OpenRouter',
    baseUrl: 'https://openrouter.ai/api/v1',
    defaultModel: 'openrouter/auto',
    suggestedModels: <String>['openrouter/auto'],
    note: 'openrouter/auto 自动选择模型；也可填 anthropic/claude-sonnet-5-5 这类完整模型名。',
  ),
  LlmProviderPreset(
    id: 'groq',
    name: 'Groq',
    baseUrl: 'https://api.groq.com/openai/v1',
    defaultModel: 'llama-3.3-70b-versatile',
    suggestedModels: <String>['llama-3.3-70b-versatile'],
  ),
  LlmProviderPreset(
    id: 'mistral',
    name: 'Mistral',
    baseUrl: 'https://api.mistral.ai/v1',
    defaultModel: 'mistral-large-latest',
    suggestedModels: <String>['mistral-large-latest', 'mistral-small-latest'],
  ),
  LlmProviderPreset(
    id: 'xai',
    name: 'xAI（Grok）',
    baseUrl: 'https://api.x.ai/v1',
    defaultModel: '',
    note: '模型名以 xAI 控制台为准（grok 系列）；填入后即可使用。',
  ),
  LlmProviderPreset(
    id: 'ollama',
    name: 'Ollama（本机）',
    baseUrl: 'http://127.0.0.1:11434/v1',
    defaultModel: 'qwen2.5:7b',
    suggestedModels: <String>['qwen2.5:7b', 'llama3.1'],
    note: '本机服务可以不填 API Key；模型名填 ollama list 里的名称。',
  ),
  LlmProviderPreset(
    id: 'lmstudio',
    name: 'LM Studio（本机）',
    baseUrl: 'http://127.0.0.1:1234/v1',
    defaultModel: '',
    note: '模型名填 LM Studio 中已加载的模型；本机服务可以不填 API Key。',
  ),
  LlmProviderPreset(id: 'custom', name: '自定义', baseUrl: '', defaultModel: ''),
];

/// 按 id 查预设；未知 id 返回 null。
LlmProviderPreset? llmPresetById(String id) {
  for (final preset in llmProviderPresets) {
    if (preset.id == id) return preset;
  }
  return null;
}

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
    this.protocol = LlmApiProtocol.openAiCompatible,
    this.reasoningEffort = LlmReasoningEffort.medium,
  });

  final String providerId;
  final String baseUrl;
  final String apiKey;
  final String model;
  final double temperature;

  /// 文件工具允许访问的根目录；为空时使用用户主目录。
  final String fileRoot;

  /// 接口协议：决定使用哪个客户端。
  final LlmApiProtocol protocol;

  /// 思考强度；各客户端按自己的协议转换成对应参数。
  final LlmReasoningEffort reasoningEffort;

  /// 是否向模型发送思考强度参数。
  ///
  /// 只对明确支持推理的模型发送，避免普通模型因未知字段报错。
  bool get sendsReasoningEffort {
    if (!reasoningEffort.enabled) return false;
    final name = model.trim().toLowerCase();
    if (name.isEmpty) return false;
    return RegExp(
      r'(^o[1-9]|^gpt-[5-9]|^gpt-\d{2}|mimo|reasoner|^r1|deepseek-r|qwq|thinking|claude|gemini)',
    ).hasMatch(name);
  }

  /// 是否已具备发起对话的最小配置（本机 Ollama 等场景可以不填 Key）。
  bool get isConfigured => baseUrl.trim().isNotEmpty && model.trim().isNotEmpty;

  /// OpenAI 兼容协议的请求地址：Base URL 末尾斜杠会被去掉，
  /// 已带完整路径时原样使用。
  String get endpointUrl {
    final raw = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (raw.isEmpty) return '';
    if (raw.endsWith('/chat/completions')) return raw;
    return '$raw/chat/completions';
  }

  /// Anthropic Messages 的请求地址（`/v1/messages`）。
  String get anthropicMessagesUrl {
    final raw = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (raw.isEmpty) return '';
    if (raw.endsWith('/messages')) return raw;
    if (raw.endsWith('/v1')) return '$raw/messages';
    return '$raw/v1/messages';
  }

  /// Gemini 的模型名（去掉可选的 `models/` 前缀）。
  String get geminiModelId {
    final name = model.trim();
    return name.startsWith('models/') ? name.substring(7) : name;
  }

  /// Gemini 流式请求地址：`models/{model}:streamGenerateContent?alt=sse`。
  String get geminiStreamUrl {
    final raw = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (raw.isEmpty) return '';
    var url = raw;
    if (!url.contains(':streamGenerateContent')) {
      if (geminiModelId.isEmpty) return '';
      url = '$url/models/$geminiModelId:streamGenerateContent';
    }
    if (!url.contains('alt=')) {
      url = '$url${url.contains('?') ? '&' : '?'}alt=sse';
    }
    return url;
  }

  /// OpenAI 兼容协议的鉴权头名称。
  ///
  /// 预设决定（MiMo 用 `api-key`）；自定义地址按域名兜底。
  String get authHeaderName {
    final preset = llmPresetById(providerId);
    if (preset != null && preset.id != 'custom') return preset.authHeaderName;
    final host = Uri.tryParse(baseUrl.trim())?.host.toLowerCase() ?? '';
    return host.endsWith('xiaomimimo.com') ? 'api-key' : 'Authorization';
  }

  /// 是否指向讯飞星辰 MaaS 的新版接口。
  ///
  /// 选中预设，或自定义地址填了 `maas-*.xf-yun.com` 域名时都算。
  bool get isXfyunMaas {
    if (providerId == 'xfyun') return true;
    final host = Uri.tryParse(baseUrl.trim())?.host.toLowerCase() ?? '';
    return host.startsWith('maas-') && host.endsWith('.xf-yun.com');
  }

  /// 是否是 OpenAI 新一代推理模型（o 系列、GPT-5 及以后）。
  ///
  /// 这类模型不接受自定义 `temperature`，输出上限字段也改成
  /// `max_completion_tokens`。
  bool get isReasoningModel {
    final name = model.trim().toLowerCase();
    if (name.isEmpty) return false;
    return RegExp(r'^(o[1-9]|gpt-[5-9]|gpt-\d{2})').hasMatch(name);
  }

  /// 请求体是否携带 `temperature`。
  ///
  /// - 讯飞星辰 MaaS 的 sampling 参数由服务端固定；
  /// - OpenAI 推理模型不接受自定义采样参数；
  /// - Anthropic 的思考模型要求默认采样参数。
  bool get sendsSamplingParams {
    if (protocol == LlmApiProtocol.anthropic) return false;
    return !isXfyunMaas && !isReasoningModel;
  }

  /// 输出上限的字段名：新版 MaaS 与 OpenAI 推理模型用
  /// `max_completion_tokens`，其余用 `max_tokens`。
  String get maxTokensField => (isXfyunMaas || isReasoningModel)
      ? 'max_completion_tokens'
      : 'max_tokens';

  /// 用于界面展示的模型名。
  String get displayName => model.trim().isEmpty ? '未配置模型' : model.trim();

  LlmConfig copyWith({
    String? providerId,
    String? baseUrl,
    String? apiKey,
    String? model,
    double? temperature,
    String? fileRoot,
    LlmApiProtocol? protocol,
    LlmReasoningEffort? reasoningEffort,
  }) {
    return LlmConfig(
      providerId: providerId ?? this.providerId,
      baseUrl: baseUrl ?? this.baseUrl,
      apiKey: apiKey ?? this.apiKey,
      model: model ?? this.model,
      temperature: temperature ?? this.temperature,
      fileRoot: fileRoot ?? this.fileRoot,
      protocol: protocol ?? this.protocol,
      reasoningEffort: reasoningEffort ?? this.reasoningEffort,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'providerId': providerId,
    'baseUrl': baseUrl,
    'apiKey': apiKey,
    'model': model,
    'temperature': temperature,
    'fileRoot': fileRoot,
    'protocol': protocol.name,
    'reasoningEffort': reasoningEffort.name,
  };

  factory LlmConfig.fromJson(Map<String, Object?> json) {
    final rawTemperature = json['temperature'];
    final providerId = json['providerId'] as String? ?? 'custom';
    final baseUrl = json['baseUrl'] as String? ?? '';
    return LlmConfig(
      providerId: providerId,
      baseUrl: baseUrl,
      apiKey: json['apiKey'] as String? ?? '',
      model: json['model'] as String? ?? '',
      temperature: rawTemperature is num
          ? rawTemperature.toDouble().clamp(0, 2).toDouble()
          : 0.7,
      fileRoot: json['fileRoot'] as String? ?? '',
      protocol: _parseProtocol(
        json['protocol'],
        providerId: providerId,
        baseUrl: baseUrl,
      ),
      reasoningEffort: _parseReasoningEffort(json['reasoningEffort']),
    );
  }
}

/// 解析持久化的协议名；旧配置缺字段时按服务商预设或地址推断。
LlmApiProtocol _parseProtocol(
  Object? raw, {
  required String providerId,
  required String baseUrl,
}) {
  if (raw is String) {
    for (final protocol in LlmApiProtocol.values) {
      if (protocol.name == raw) return protocol;
    }
  }
  // 「自定义」预设不代表具体服务商，继续按地址推断。
  final preset = providerId == 'custom' ? null : llmPresetById(providerId);
  if (preset != null) return preset.protocol;
  final host = Uri.tryParse(baseUrl.trim())?.host.toLowerCase() ?? '';
  if (host.contains('anthropic')) return LlmApiProtocol.anthropic;
  if (host.contains('generativelanguage.googleapis.com')) {
    return LlmApiProtocol.gemini;
  }
  return LlmApiProtocol.openAiCompatible;
}

/// 解析持久化的思考强度；旧配置默认「中」。
LlmReasoningEffort _parseReasoningEffort(Object? raw) {
  if (raw is String) {
    for (final effort in LlmReasoningEffort.values) {
      if (effort.name == raw) return effort;
    }
  }
  return LlmReasoningEffort.medium;
}

/// 对话消息的角色，与 OpenAI Chat Completions 对齐。
enum LlmRole { system, user, assistant, tool }

/// 一次工具调用：模型给出名称与 JSON 参数，由客户端执行后把结果回填。
class LlmToolCall {
  const LlmToolCall({
    required this.id,
    required this.name,
    required this.arguments,
    this.thoughtSignature,
  });

  final String id;
  final String name;

  /// 原始 JSON 字符串（流式返回时会被分片拼接）。
  final String arguments;

  /// Gemini 思考模型返回的签名，下一轮请求必须原样带回。
  final String? thoughtSignature;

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
    'function': <String, Object?>{'name': name, 'arguments': arguments},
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
    this.reasoning = '',
  });

  final LlmRole role;
  final String content;
  final List<LlmToolCall> toolCalls;

  /// role 为 tool 时对应的工具调用 id。
  final String? toolCallId;

  /// 本轮思考过程（由客户端展示，不发送给 OpenAI 兼容接口）。
  final String reasoning;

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
