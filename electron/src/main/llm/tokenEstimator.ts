/**
 * 本地 token 估算：服务商只在流末尾给出真实 usage 时，用它在流式期间
 * 实时展示输入 / 输出 token 的增长；真实用量到达后再由 ChatAgent 校正。
 */

import type { LlmMessage, LlmTool } from '@shared/llm'

/** 粗略估算一段文本的 token 数。 */
export function estimateTokens(text: string): number {
  if (text.length === 0) return 0
  let count = 0
  let word = ''

  const flushWord = (): void => {
    if (word.length === 0) return
    count += Math.ceil(word.length / 4)
    word = ''
  }

  for (const char of text) {
    const rune = char.codePointAt(0)!
    if (isCjk(rune)) {
      flushWord()
      count++
    } else if (isWordChar(rune)) {
      word += char
    } else {
      flushWord()
    }
  }
  flushWord()
  return count
}

function isWordChar(rune: number): boolean {
  return (
    (rune >= 0x30 && rune <= 0x39) ||
    (rune >= 0x41 && rune <= 0x5a) ||
    (rune >= 0x61 && rune <= 0x7a) ||
    rune === 0x5f
  )
}

function isCjk(rune: number): boolean {
  return (
    (rune >= 0x4e00 && rune <= 0x9fff) ||
    (rune >= 0x3400 && rune <= 0x4dbf) ||
    (rune >= 0x3000 && rune <= 0x303f) ||
    (rune >= 0xff00 && rune <= 0xffef)
  )
}

/** 估算一次请求实际发出的上下文规模（含 system、工具定义与工具结果）。 */
export function estimateMessagesTokens(
  messages: LlmMessage[],
  tools: LlmTool[] = []
): number {
  let total = 3
  for (const message of messages) {
    // role / 分隔等格式开销。
    total += 4
    total += estimateTokens(message.content)
    total += estimateTokens(message.reasoning ?? '')
    for (const call of message.toolCalls ?? []) {
      total += 4 + estimateTokens(call.name) + estimateTokens(call.arguments)
    }
    if (message.toolCallId != null) total += 2
  }
  for (const tool of tools) {
    total +=
      6 +
      estimateTokens(tool.name) +
      estimateTokens(tool.description) +
      estimateTokens(JSON.stringify(tool.parameters))
  }
  return total
}
