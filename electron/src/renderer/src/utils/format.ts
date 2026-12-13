/** 对话统计与展示用的小工具。 */

import type { ChatStats, ChatAttachment } from '@shared/chat'
import { attachmentExtension } from '@shared/chat'

/** 按附件扩展名选择图标。 */
export function attachmentIcon(attachment: ChatAttachment): string {
  switch (attachmentExtension(attachment)) {
    case 'pdf':
      return 'file-pdf'
    case 'doc':
    case 'docx':
      return 'file-doc'
    case 'xls':
    case 'xlsx':
    case 'csv':
      return 'file-excel'
    default:
      return 'file-doc'
  }
}

/** 千级 token 的紧凑展示。 */
export function compactTokens(value: number): string {
  if (value < 1000) return `${value}`
  const k = value / 1000
  return k >= 100 ? `${k.toFixed(0)}k` : `${k.toFixed(1)}k`
}

/** 输出速度（token/s）：按输出 token ÷ 耗时计算，流式期间实时增长。 */
export function tokensPerSecond(stats: ChatStats): number {
  if (stats.durationMs <= 0) return 0
  return (stats.completionTokens * 1000) / stats.durationMs
}

/** 速度文案：常规保留一位小数，极快时取整避免按钮过宽。 */
export function formatTokenRate(stats: ChatStats): string {
  const rate = tokensPerSecond(stats)
  if (rate <= 0) return '0.0'
  return rate >= 100 ? rate.toFixed(0) : rate.toFixed(1)
}

/** 缓存命中率：命中 token 占输入 token 的百分比。 */
export function cacheHitRate(stats: ChatStats): number {
  if (stats.promptTokens <= 0 || stats.cachedTokens <= 0) return 0
  const rate = Math.round((stats.cachedTokens * 100) / stats.promptTokens)
  return Math.min(100, Math.max(0, rate))
}

/** 毫秒耗时的人类可读形式。 */
export function formatDuration(ms: number): string {
  if (ms < 1000) return `${ms} ms`
  const seconds = ms / 1000
  if (seconds < 60) return `${seconds.toFixed(1)} 秒`
  return `${Math.floor(seconds / 60)} 分 ${Math.round(seconds % 60)} 秒`
}

/** 格式化工具参数 JSON，失败时原样显示。 */
export function prettyJson(raw: string): string {
  const text = raw.trim()
  if (text.length === 0) return '—'
  try {
    return JSON.stringify(JSON.parse(text), null, 2)
  } catch {
    return text
  }
}

/** 把工具名翻译成用户能看懂的标签，并保留具体名称。 */
export function toolLabel(name: string): string {
  const labels: Record<string, string> = {
    create_inquiry: '创建询价任务',
    list_inquiries: '查询任务列表',
    get_inquiry: '查看任务详情',
    open_workbench: '打开工作台',
    search_files: '搜索本地文件',
    read_file: '读取本地文件',
    search_file_content: '检索文件内容',
    web_search: '联网搜索'
  }
  const label = labels[name]
  return label === undefined ? name : `${label} · ${name}`
}
