/**
 * 大模型接入的基础类型：服务商预设、模型配置、消息与工具定义。
 *
 * 三种接口协议：
 * - OpenAI 兼容的 Chat Completions（大多数服务商）；
 * - Anthropic Messages（Claude）；
 * - Google Gemini generateContent（Gemini）。
 *
 * 该文件同时被 main（请求组装）与 renderer（设置页展示）引用，保持纯逻辑，
 * 不依赖任何进程专有 API。
 */

/** 模型服务使用的接口协议。 */
export const LlmApiProtocol = {
  openAiCompatible: 'openAiCompatible',
  anthropic: 'anthropic',
  gemini: 'gemini'
} as const
export type LlmApiProtocol = (typeof LlmApiProtocol)[keyof typeof LlmApiProtocol]

export const LLM_PROTOCOL_LABELS: Record<LlmApiProtocol, string> = {
  openAiCompatible: 'OpenAI 兼容',
  anthropic: 'Anthropic Messages',
  gemini: 'Google Gemini'
}

export const LLM_PROTOCOL_ORDER: LlmApiProtocol[] = [
  'openAiCompatible',
  'anthropic',
  'gemini'
]

/**
 * 思考强度（推理预算）。
 *
 * 各服务商的字段名不同：OpenAI 兼容走 `reasoning_effort`，Claude 走
 * `thinking.budget_tokens`，Gemini 走 `thinkingConfig.thinkingBudget`。
 */
export interface LlmReasoningEffortOption {
  id: LlmReasoningEffort
  label: string
  budget: number
  openAiValue: string
}

export const LlmReasoningEffort = {
  off: 'off',
  low: 'low',
  medium: 'medium',
  high: 'high'
} as const
export type LlmReasoningEffort =
  (typeof LlmReasoningEffort)[keyof typeof LlmReasoningEffort]

export const LLM_REASONING_EFFORTS: LlmReasoningEffortOption[] = [
  { id: 'off', label: '关闭', budget: 0, openAiValue: '' },
  { id: 'low', label: '低', budget: 1024, openAiValue: 'low' },
  { id: 'medium', label: '中', budget: 4096, openAiValue: 'medium' },
  { id: 'high', label: '高', budget: 12000, openAiValue: 'high' }
]

export function reasoningEffortOption(
  effort: LlmReasoningEffort
): LlmReasoningEffortOption {
  return (
    LLM_REASONING_EFFORTS.find((option) => option.id === effort) ??
    LLM_REASONING_EFFORTS[2]!
  )
}

export function reasoningEffortEnabled(effort: LlmReasoningEffort): boolean {
  return effort !== 'off'
}

/** 预置服务商：只提供默认值，用户可以在设置页随时修改。 */
export interface LlmProviderPreset {
  id: string
  name: string
  /** 接口 Base URL（不含具体接口路径）。 */
  baseUrl: string
  /** 该服务商的常用模型名，仅作为默认值。 */
  defaultModel: string
  /** 设置页展示的推荐模型（可一键填入）；模型下线时以服务商文档为准。 */
  suggestedModels: string[]
  /** 该服务商默认使用的接口协议。 */
  protocol: LlmApiProtocol
  /** OpenAI 兼容协议的鉴权头名称（MiMo 用 api-key）。 */
  authHeaderName: string
  /** 设置页的服务商提示（Key 格式、模型名来源等）。 */
  note: string
}

function preset(
  value: Omit<
    LlmProviderPreset,
    'suggestedModels' | 'protocol' | 'authHeaderName' | 'note'
  > &
    Partial<
      Pick<
        LlmProviderPreset,
        'suggestedModels' | 'protocol' | 'authHeaderName' | 'note'
      >
    >
): LlmProviderPreset {
  return {
    suggestedModels: [],
    protocol: 'openAiCompatible',
    authHeaderName: 'Authorization',
    note: '',
    ...value
  }
}

/** 常用服务商预设。模型名只是默认值，具体可用模型以服务商当前文档为准。 */
export const llmProviderPresets: LlmProviderPreset[] = [
  preset({
    id: 'openai',
    name: 'OpenAI',
    baseUrl: 'https://api.openai.com/v1',
    defaultModel: 'gpt-6.2-sol',
    suggestedModels: [
      'gpt-6.2-sol',
      'gpt-6.2-astra',
      'gpt-6.1-sol',
      'gpt-6-sol',
      'gpt-5.6-sol',
      'gpt-5.6-luna'
    ]
  }),
  preset({
    id: 'anthropic',
    name: 'Anthropic（Claude）',
    baseUrl: 'https://api.anthropic.com',
    defaultModel: 'claude-sonnet-5-5',
    suggestedModels: [
      'claude-sonnet-5-5',
      'claude-opus-5-5',
      'claude-haiku-5-5',
      'claude-fable-5-2',
      'claude-mythos-5-2'
    ],
    protocol: 'anthropic',
    note: 'API Key 以 sk-ant- 开头；请求走 Anthropic Messages 协议。'
  }),
  preset({
    id: 'gemini',
    name: 'Google Gemini',
    baseUrl: 'https://generativelanguage.googleapis.com/v1beta',
    defaultModel: 'gemini-3.8-flash',
    suggestedModels: [
      'gemini-3.8-flash',
      'gemini-4-carbon',
      'gemini-4-neon',
      'gemini-4-hydrogen',
      'gemini-3.6-flash',
      'gemini-3.1-pro-preview'
    ],
    protocol: 'gemini',
    note: 'API Key 在 Google AI Studio 创建；请求走 Gemini generateContent 协议。'
  }),
  preset({
    id: 'deepseek',
    name: 'DeepSeek',
    baseUrl: 'https://api.deepseek.com/v1',
    defaultModel: 'deepseek-chat',
    suggestedModels: ['deepseek-chat', 'deepseek-reasoner']
  }),
  preset({
    id: 'qwen',
    name: '通义千问',
    baseUrl: 'https://dashscope.aliyuncs.com/compatible-mode/v1',
    defaultModel: 'qwen-plus',
    suggestedModels: ['qwen-plus', 'qwen-turbo', 'qwen-max']
  }),
  preset({
    id: 'moonshot',
    name: 'Kimi（Moonshot）',
    baseUrl: 'https://api.moonshot.cn/v1',
    defaultModel: 'moonshot-v1-8k',
    suggestedModels: ['moonshot-v1-8k', 'kimi-latest']
  }),
  preset({
    id: 'zhipu',
    name: '智谱 GLM',
    baseUrl: 'https://open.bigmodel.cn/api/paas/v4',
    // 当前永久免费的文本模型；旧的 glm-4-flash 已下线，填它会被服务端判为「模型不存在」。
    defaultModel: 'glm-4.7-flash',
    suggestedModels: ['glm-4.7-flash', 'glm-4-flash-250414'],
    note: '免费模型高峰期会排队或限流；连接超时可换用另一个免费模型或稍后再试。'
  }),
  preset({
    id: 'xfyun',
    name: '讯飞星辰 MaaS',
    // OpenAI 兼容入口；模型广场里的 Spark-X2.6 系列都走这个地址。
    baseUrl: 'https://maas-api.cn-huabei-1.xf-yun.com/v2',
    defaultModel: 'spark-x2.6-4b',
    suggestedModels: [
      'spark-x2.6-4b',
      'spark-x2.6',
      'spark-x2.6-preview',
      'spark-x2.5',
      'spark-x2.5-4b',
      'spark-x2.5-1.7b'
    ],
    note: 'API Key 在讯飞星辰 MaaS 控制台创建（ak- 开头）；采样参数由服务端固定。'
  }),
  preset({
    id: 'mimo',
    name: '小米 MiMo',
    baseUrl: 'https://api.xiaomimimo.com/v1',
    defaultModel: 'mimo-v2.6-pro',
    suggestedModels: [
      'mimo-v2.6-pro',
      'mimo-v2.5-pro',
      'mimo-v2-flash',
      'mimo-v2-omni'
    ],
    // MiMo 开放平台用 api-key 请求头，而不是 Bearer。
    authHeaderName: 'api-key',
    note: 'API Key 在 MiMo 开放平台创建；鉴权使用 api-key 请求头。'
  }),
  preset({
    id: 'doubao',
    name: '字节豆包（火山方舟）',
    baseUrl: 'https://ark.cn-beijing.volces.com/api/v3',
    defaultModel: 'doubao-seed-2-1-pro-260915',
    suggestedModels: [
      'doubao-seed-2-1-pro-260915',
      'doubao-seed-2-1-turbo-260628',
      'doubao-seed-2-1-lite-260915',
      'doubao-seed-2-0-lite-260428',
      'doubao-seed-evolving'
    ],
    note: '也可以填写方舟控制台里的推理接入点 ID（ep- 开头）。'
  }),
  preset({
    id: 'hunyuan',
    name: '腾讯混元',
    baseUrl: 'https://api.hunyuan.cloud.tencent.com/v1',
    defaultModel: 'hy4',
    suggestedModels: ['hy4', 'hy4-flash']
  }),
  preset({
    id: 'qianfan',
    name: '百度千帆（文心）',
    baseUrl: 'https://qianfan.baidubce.com/v2',
    defaultModel: 'ernie-5.5-flash',
    suggestedModels: ['ernie-5.5-flash', 'ernie-4.5-turbo-128k']
  }),
  preset({
    id: 'minimax',
    name: 'MiniMax',
    baseUrl: 'https://api.minimaxi.com/v1',
    defaultModel: 'MiniMax-M2.7',
    suggestedModels: ['MiniMax-M2.7', 'MiniMax-M2.5']
  }),
  preset({
    id: 'siliconflow',
    name: '硅基流动 SiliconFlow',
    baseUrl: 'https://api.siliconflow.cn/v1',
    defaultModel: '',
    note: '模型名从硅基流动「模型广场」复制完整名称（如 deepseek-ai/ 开头）。'
  }),
  preset({
    id: 'openrouter',
    name: 'OpenRouter',
    baseUrl: 'https://openrouter.ai/api/v1',
    defaultModel: 'openrouter/auto',
    suggestedModels: ['openrouter/auto'],
    note: 'openrouter/auto 自动选择模型；也可填 anthropic/claude-sonnet-5-5 这类完整模型名。'
  }),
  preset({
    id: 'groq',
    name: 'Groq',
    baseUrl: 'https://api.groq.com/openai/v1',
    defaultModel: 'llama-3.3-70b-versatile',
    suggestedModels: ['llama-3.3-70b-versatile']
  }),
  preset({
    id: 'mistral',
    name: 'Mistral',
    baseUrl: 'https://api.mistral.ai/v1',
    defaultModel: 'mistral-large-latest',
    suggestedModels: ['mistral-large-latest', 'mistral-small-latest']
  }),
  preset({
    id: 'xai',
    name: 'xAI（Grok）',
    baseUrl: 'https://api.x.ai/v1',
    defaultModel: '',
    note: '模型名以 xAI 控制台为准（grok 系列）；填入后即可使用。'
  }),
  preset({
    id: 'ollama',
    name: 'Ollama（本机）',
    baseUrl: 'http://127.0.0.1:11434/v1',
    defaultModel: 'qwen2.5:7b',
    suggestedModels: ['qwen2.5:7b', 'llama3.1'],
    note: '本机服务可以不填 API Key；模型名填 ollama list 里的名称。'
  }),
  preset({
    id: 'lmstudio',
    name: 'LM Studio（本机）',
    baseUrl: 'http://127.0.0.1:1234/v1',
    defaultModel: '',
    note: '模型名填 LM Studio 中已加载的模型；本机服务可以不填 API Key。'
  }),
  preset({ id: 'custom', name: '自定义', baseUrl: '', defaultModel: '' })
]

/** 按 id 查预设；未知 id 返回 null。 */
export function llmPresetById(id: string): LlmProviderPreset | null {
  return llmProviderPresets.find((item) => item.id === id) ?? null
}

/** 用户自己的模型服务配置。 */
export interface LlmConfigShape {
  providerId: string
  baseUrl: string
  apiKey: string
  model: string
  temperature: number
  /** 文件工具允许访问的根目录；为空时使用用户主目录。 */
  fileRoot: string
  protocol: LlmApiProtocol
  reasoningEffort: LlmReasoningEffort
}

/**
 * 用户自己的模型服务配置。
 *
 * apiKey 只保存在本机偏好文件中，不会上传到任何服务器；请求时只发往
 * baseUrl 指向的服务商。
 */
export class LlmConfig implements LlmConfigShape {
  providerId: string
  baseUrl: string
  apiKey: string
  model: string
  temperature: number
  fileRoot: string
  protocol: LlmApiProtocol
  reasoningEffort: LlmReasoningEffort

  constructor(init: Partial<LlmConfigShape> = {}) {
    this.providerId = init.providerId ?? 'custom'
    this.baseUrl = init.baseUrl ?? ''
    this.apiKey = init.apiKey ?? ''
    this.model = init.model ?? ''
    this.temperature = init.temperature ?? 0.7
    this.fileRoot = init.fileRoot ?? ''
    this.protocol = init.protocol ?? 'openAiCompatible'
    this.reasoningEffort = init.reasoningEffort ?? 'medium'
  }

  /** 是否向模型发送思考强度参数（只对明确支持推理的模型发送）。 */
  get sendsReasoningEffort(): boolean {
    if (this.reasoningEffort === 'off') return false
    const name = this.model.trim().toLowerCase()
    if (name.length === 0) return false
    return /(^o[1-9]|^gpt-[5-9]|^gpt-\d{2}|mimo|reasoner|^r1|deepseek-r|qwq|thinking|claude|gemini)/.test(
      name
    )
  }

  /** 是否已具备发起对话的最小配置（本机 Ollama 等场景可以不填 Key）。 */
  get isConfigured(): boolean {
    return this.baseUrl.trim().length > 0 && this.model.trim().length > 0
  }

  /** OpenAI 兼容协议的请求地址：去掉末尾斜杠，已带完整路径时原样使用。 */
  get endpointUrl(): string {
    const raw = this.baseUrl.trim().replace(/\/+$/, '')
    if (raw.length === 0) return ''
    if (raw.endsWith('/chat/completions')) return raw
    return `${raw}/chat/completions`
  }

  /** Anthropic Messages 的请求地址（`/v1/messages`）。 */
  get anthropicMessagesUrl(): string {
    const raw = this.baseUrl.trim().replace(/\/+$/, '')
    if (raw.length === 0) return ''
    if (raw.endsWith('/messages')) return raw
    if (raw.endsWith('/v1')) return `${raw}/messages`
    return `${raw}/v1/messages`
  }

  /** Gemini 的模型名（去掉可选的 `models/` 前缀）。 */
  get geminiModelId(): string {
    const name = this.model.trim()
    return name.startsWith('models/') ? name.slice(7) : name
  }

  /** Gemini 流式请求地址：`models/{model}:streamGenerateContent?alt=sse`。 */
  get geminiStreamUrl(): string {
    const raw = this.baseUrl.trim().replace(/\/+$/, '')
    if (raw.length === 0) return ''
    let url = raw
    if (!url.includes(':streamGenerateContent')) {
      if (this.geminiModelId.length === 0) return ''
      url = `${url}/models/${this.geminiModelId}:streamGenerateContent`
    }
    if (!url.includes('alt=')) {
      url = `${url}${url.includes('?') ? '&' : '?'}alt=sse`
    }
    return url
  }

  /** OpenAI 兼容协议的鉴权头名称（MiMo 用 api-key；自定义地址按域名兜底）。 */
  get authHeaderName(): string {
    const presetItem = llmPresetById(this.providerId)
    if (presetItem !== null && presetItem.id !== 'custom') {
      return presetItem.authHeaderName
    }
    const host = hostOf(this.baseUrl)
    return host.endsWith('xiaomimimo.com') ? 'api-key' : 'Authorization'
  }

  /** 是否指向讯飞星辰 MaaS 的新版接口。 */
  get isXfyunMaas(): boolean {
    if (this.providerId === 'xfyun') return true
    const host = hostOf(this.baseUrl)
    return host.startsWith('maas-') && host.endsWith('.xf-yun.com')
  }

  /** 是否是 OpenAI 新一代推理模型（o 系列、GPT-5 及以后）。 */
  get isReasoningModel(): boolean {
    const name = this.model.trim().toLowerCase()
    if (name.length === 0) return false
    return /^(o[1-9]|gpt-[5-9]|gpt-\d{2})/.test(name)
  }

  /** 请求体是否携带 temperature。 */
  get sendsSamplingParams(): boolean {
    if (this.protocol === 'anthropic') return false
    return !this.isXfyunMaas && !this.isReasoningModel
  }

  /** 输出上限的字段名。 */
  get maxTokensField(): string {
    return this.isXfyunMaas || this.isReasoningModel
      ? 'max_completion_tokens'
      : 'max_tokens'
  }

  /** 用于界面展示的模型名。 */
  get displayName(): string {
    return this.model.trim().length === 0 ? '未配置模型' : this.model.trim()
  }

  copyWith(patch: Partial<LlmConfigShape>): LlmConfig {
    return new LlmConfig({ ...this.toJSON(), ...patch })
  }

  toJSON(): LlmConfigShape {
    return {
      providerId: this.providerId,
      baseUrl: this.baseUrl,
      apiKey: this.apiKey,
      model: this.model,
      temperature: this.temperature,
      fileRoot: this.fileRoot,
      protocol: this.protocol,
      reasoningEffort: this.reasoningEffort
    }
  }

  static fromJSON(json: Record<string, unknown> | LlmConfigShape): LlmConfig {
    const data = json as Record<string, unknown>
    const rawTemperature = data.temperature
    const providerId = typeof data.providerId === 'string' ? data.providerId : 'custom'
    const baseUrl = typeof data.baseUrl === 'string' ? data.baseUrl : ''
    return new LlmConfig({
      providerId,
      baseUrl,
      apiKey: typeof data.apiKey === 'string' ? data.apiKey : '',
      model: typeof data.model === 'string' ? data.model : '',
      temperature:
        typeof rawTemperature === 'number'
          ? Math.min(2, Math.max(0, rawTemperature))
          : 0.7,
      fileRoot: typeof data.fileRoot === 'string' ? data.fileRoot : '',
      protocol: parseProtocol(data.protocol, providerId, baseUrl),
      reasoningEffort: parseReasoningEffort(data.reasoningEffort)
    })
  }
}

function hostOf(baseUrl: string): string {
  try {
    return new URL(baseUrl.trim()).host.toLowerCase()
  } catch {
    return ''
  }
}

/** 解析持久化的协议名；旧配置缺字段时按服务商预设或地址推断。 */
export function parseProtocol(
  raw: unknown,
  providerId: string,
  baseUrl: string
): LlmApiProtocol {
  if (
    raw === 'openAiCompatible' ||
    raw === 'anthropic' ||
    raw === 'gemini'
  ) {
    return raw
  }
  // 「自定义」预设不代表具体服务商，继续按地址推断。
  const presetItem = providerId === 'custom' ? null : llmPresetById(providerId)
  if (presetItem !== null) return presetItem.protocol
  const host = hostOf(baseUrl)
  if (host.includes('anthropic')) return 'anthropic'
  if (host.includes('generativelanguage.googleapis.com')) return 'gemini'
  return 'openAiCompatible'
}

/** 解析持久化的思考强度；旧配置默认「中」。 */
export function parseReasoningEffort(raw: unknown): LlmReasoningEffort {
  if (raw === 'off' || raw === 'low' || raw === 'medium' || raw === 'high') {
    return raw
  }
  return 'medium'
}

/** 对话消息的角色，与 OpenAI Chat Completions 对齐。 */
export type LlmRole = 'system' | 'user' | 'assistant' | 'tool'

/** 一次工具调用：模型给出名称与 JSON 参数，由客户端执行后把结果回填。 */
export interface LlmToolCall {
  id: string
  name: string
  /** 原始 JSON 字符串（流式返回时会被分片拼接）。 */
  arguments: string
  /** Gemini 思考模型返回的签名，下一轮请求必须原样带回。 */
  thoughtSignature?: string | null
}

/** 解析工具参数；非法 JSON 时返回空表，由执行器按缺参处理。 */
export function toolArgumentsMap(call: LlmToolCall): Record<string, unknown> {
  try {
    const text = call.arguments.trim()
    if (text.length === 0) return {}
    const decoded = jsonDecodeLoose(text)
    if (decoded !== null && typeof decoded === 'object' && !Array.isArray(decoded)) {
      return decoded as Record<string, unknown>
    }
  } catch {
    // 模型偶尔会返回不完整的 JSON，交给工具执行器报参数缺失。
  }
  return {}
}

export function toolCallToJson(call: LlmToolCall): Record<string, unknown> {
  return {
    id: call.id,
    type: 'function',
    function: { name: call.name, arguments: call.arguments }
  }
}

/** 供模型使用的工具定义（JSON Schema 描述参数）。 */
export interface LlmTool {
  name: string
  description: string
  parameters: Record<string, unknown>
}

export function llmToolToJson(tool: LlmTool): Record<string, unknown> {
  return {
    type: 'function',
    function: {
      name: tool.name,
      description: tool.description,
      parameters: tool.parameters
    }
  }
}

/** 对话中的一条消息（含工具调用与工具结果）。 */
export interface LlmMessage {
  role: LlmRole
  content: string
  toolCalls?: LlmToolCall[]
  /** role 为 tool 时对应的工具调用 id。 */
  toolCallId?: string | null
  /** 本轮思考过程（由客户端展示，不发送给 OpenAI 兼容接口）。 */
  reasoning?: string
}

export function llmMessageToJson(message: LlmMessage): Record<string, unknown> {
  const toolCalls = message.toolCalls ?? []
  return {
    role: message.role,
    // 带工具调用的助手消息允许 content 为空；部分服务商要求此时为 null。
    content:
      message.content.length === 0 && toolCalls.length > 0
        ? null
        : message.content,
    ...(toolCalls.length > 0
      ? { tool_calls: toolCalls.map(toolCallToJson) }
      : {}),
    ...(message.toolCallId != null ? { tool_call_id: message.toolCallId } : {})
  }
}

/** 宽松 JSON 解析：部分服务商会把参数包成 Markdown 代码块。 */
export function jsonDecodeLoose(raw: string): unknown {
  const text = raw.trim()
  const stripped = text.startsWith('```')
    ? text
        .replace(/^```[a-zA-Z]*\s*/, '')
        .replace(/\s*```$/, '')
    : text
  return JSON.parse(stripped)
}

/** token 用量（服务商返回的统计）。 */
export interface LlmUsage {
  promptTokens: number
  completionTokens: number
  cachedTokens: number
}

export function emptyUsage(): LlmUsage {
  return { promptTokens: 0, completionTokens: 0, cachedTokens: 0 }
}

export function usageTotal(usage: LlmUsage): number {
  return usage.promptTokens + usage.completionTokens
}

export function usageIsEmpty(usage: LlmUsage): boolean {
  return (
    usage.promptTokens === 0 &&
    usage.completionTokens === 0 &&
    usage.cachedTokens === 0
  )
}

export function addUsage(a: LlmUsage, b: LlmUsage): LlmUsage {
  return {
    promptTokens: a.promptTokens + b.promptTokens,
    completionTokens: a.completionTokens + b.completionTokens,
    cachedTokens: a.cachedTokens + b.cachedTokens
  }
}

/** 工具执行结果：内容回传给模型，卡片字段用于在对话里展示可点击的结果。 */
export interface ToolOutcome {
  /** 回传给模型的文本结果（模型据此继续回答）。 */
  content: string
  /** 需要展示给用户的系统卡片；为空时只回填给模型。 */
  cardTitle?: string
  cardDetail?: string
  actionRoute?: string
  actionLabel?: string
}

/** renderer 订阅的对话事件（由 main 流式转发）。 */
export type LlmChatEvent =
  | { type: 'text'; text: string }
  | { type: 'reasoning'; text: string }
  | { type: 'usage'; usage: LlmUsage; contextTokens: number }
  | { type: 'tool-started'; call: LlmToolCall }
  | { type: 'tool-finished'; call: LlmToolCall; outcome: ToolOutcome }
  | { type: 'error'; message: string }
  | { type: 'finished' }

export interface LlmChatEventEnvelope {
  requestId: string
  event: LlmChatEvent
}

export interface ChatStartPayload {
  config: LlmConfigShape
  conversation: LlmMessage[]
}

export interface LlmTestResult {
  ok: boolean
  message: string
}
