import type { LlmConfig, LlmMessage } from '@shared/llm'
import { createLlmClient } from './llmClientFactory'

/** 根据对话内容生成会话标题（而非截取第一条用户消息）。 */
export const chatTitleSystemPrompt =
  '你是会话标题生成器。根据下面的对话，生成一个简短、准确的中文标题。\n' +
  '要求：不超过 14 个字；只输出标题本身，不要引号、编号、解释或 Markdown；' +
  '不要原样复述用户第一句话，要概括整段对话的主题与任务；' +
  '不要用「新对话」「对话」「你好」这类空泛词。'

/** 用用户配置的模型生成标题；失败或模型未返回时返回 null，保持原标题。 */
export async function generateChatTitle(options: {
  config: LlmConfig
  conversation: LlmMessage[]
  signal?: AbortSignal
}): Promise<string | null> {
  const { config, conversation } = options
  if (!config.isConfigured || conversation.length === 0) return null
  const client = createLlmClient(config)
  let buffer = ''

  try {
    for await (const event of client.streamChat({
      config,
      messages: [
        { role: 'system', content: chatTitleSystemPrompt },
        ...conversation
      ],
      maxTokens: 32,
      signal: options.signal
    })) {
      if (event.type === 'text') {
        buffer += event.text
      } else if (event.type === 'done') {
        break
      }
    }
  } catch {
    // 标题失败不影响对话本身，调用方保留原标题。
    return null
  }

  const title = buffer
    .replace(/["“”「」\n\r]/g, '')
    .replace(/^\s*\d+[.、)]\s*/, '')
    .trim()
  if (title.length === 0) return null
  return title.length <= 14 ? title : `${title.substring(0, 14)}…`
}
