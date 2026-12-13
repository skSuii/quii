/**
 * 把一段会话导出为 Markdown 文件，返回保存路径。
 *
 * 保存到用户文档目录下的 Quote 文件夹（Windows 为
 * C:\Users\<用户>\Documents\Quote）。
 */

import fsp from 'node:fs/promises'
import path from 'node:path'
import type { ChatConversation } from '@shared/chat'

export async function exportConversationMarkdown(
  conversation: ChatConversation
): Promise<string> {
  const home = process.env.USERPROFILE ?? process.env.HOME ?? process.cwd()
  const directory = path.join(home, 'Documents', 'Quote')
  await fsp.mkdir(directory, { recursive: true })

  const fileName = `${safeFileName(conversation.title)}.md`
  const file = path.join(directory, fileName)
  await fsp.writeFile(file, markdown(conversation), 'utf8')
  return file
}

function markdown(conversation: ChatConversation): string {
  const lines: string[] = []
  lines.push(`# ${conversation.title}`, '')
  lines.push(`> 由 Quote 导出 · ${formatDateTime(new Date())}`, '')
  lines.push('---', '')

  for (const message of conversation.messages) {
    if (message.role === 'user') {
      lines.push(`## 我 · ${formatDateTime(new Date(message.createdAt))}`, '')
      lines.push(message.content)
      for (const attachment of message.attachments) {
        lines.push('', `> 附件：${attachment.name}（${sizeLabel(attachment.size)}）`)
      }
    } else if (message.role === 'assistant') {
      lines.push(
        `## Quote 助手 · ${formatDateTime(new Date(message.createdAt))}`,
        ''
      )
      if (message.reasoning.trim().length > 0) {
        lines.push('### 思考过程', '', message.reasoning, '')
      }
      lines.push(message.content)
      for (const tool of message.toolRecords) {
        lines.push('', `### 工具：${tool.name}`, '', '```json')
        lines.push(tool.arguments, '```')
        if (tool.result.trim().length > 0) {
          lines.push('', '```', tool.result, '```')
        }
      }
    } else {
      lines.push(
        `## 系统 · ${formatDateTime(new Date(message.createdAt))}`,
        ''
      )
      lines.push(message.content)
    }
    lines.push('', '---', '')
  }
  return `${lines.join('\n')}\n`
}

function sizeLabel(size: number): string {
  if (size >= 1024 * 1024) return `${(size / (1024 * 1024)).toFixed(1)} MB`
  return `${(size / 1024).toFixed(0)} KB`
}

function formatDateTime(time: Date): string {
  const two = (value: number): string => `${value}`.padStart(2, '0')
  return (
    `${time.getFullYear()}-${two(time.getMonth() + 1)}-${two(time.getDate())} ` +
    `${two(time.getHours())}:${two(time.getMinutes())}`
  )
}

function safeFileName(title: string): string {
  const normalized = title
    .replace(/[\\/:*?"<>|]/g, '')
    .replace(/\s+/g, ' ')
    .trim()
  const base = normalized.length === 0 ? '会话' : normalized
  return base.length <= 40 ? base : base.substring(0, 40)
}
