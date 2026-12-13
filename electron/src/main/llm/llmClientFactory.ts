import type { LlmConfig } from '@shared/llm'
import type { LlmClient } from './llmClient'
import { OpenAiCompatibleClient } from './openaiClient'
import { AnthropicClient } from './anthropicClient'
import { GeminiClient } from './geminiClient'

/**
 * 按配置选择协议客户端。
 *
 * 默认走 OpenAI 兼容协议；Claude 走 Anthropic Messages，
 * Gemini 走 Google generateContent。
 */
export function createLlmClient(config: LlmConfig): LlmClient {
  switch (config.protocol) {
    case 'anthropic':
      return new AnthropicClient()
    case 'gemini':
      return new GeminiClient()
    case 'openAiCompatible':
    default:
      return new OpenAiCompatibleClient()
  }
}
