import { describe, expect, test } from 'vitest'
import {
  chatConversationFromJSON,
  chatMessageFromJSON,
  type ChatConversation,
  type ChatMessage
} from '@shared/chat'

/** 模拟落盘再读回。 */
function roundTrip<T>(value: T): Record<string, unknown> {
  return JSON.parse(JSON.stringify(value)) as Record<string, unknown>
}

describe('聊天消息与对话序列化', () => {
  test('ChatMessage JSON 往返保留附件与卡片信息', () => {
    const message: ChatMessage = {
      id: 'm1',
      role: 'user',
      content: '需要 2.0mm 铝板',
      createdAt: '2026-12-06T10:30:00.000',
      attachments: [
        { name: '需求.pdf', path: 'C:/tmp/需求.pdf', size: 1024 }
      ],
      cardTitle: '询价任务已创建',
      cardDetail: '任务编号 #1',
      actionRoute: '/work',
      actionLabel: '前往工作台',
      failed: false,
      reasoning: '',
      toolRecords: []
    }

    const restored = chatMessageFromJSON(roundTrip(message))

    expect(restored.id).toBe('m1')
    expect(restored.role).toBe('user')
    expect(restored.content).toBe('需要 2.0mm 铝板')
    expect(restored.createdAt).toBe('2026-12-06T10:30:00.000')
    expect(restored.attachments[0]!.name).toBe('需求.pdf')
    expect(restored.attachments[0]!.size).toBe(1024)
    expect(restored.cardTitle).toBe('询价任务已创建')
    expect(restored.cardDetail).toBe('任务编号 #1')
    expect(restored.actionRoute).toBe('/work')
    expect(restored.actionLabel).toBe('前往工作台')
  })

  test('ChatMessage JSON 往返保留运行统计与失败标记', () => {
    const message: ChatMessage = {
      id: 'm2',
      role: 'assistant',
      content: '已创建任务',
      createdAt: '2026-12-06T10:31:00.000',
      attachments: [],
      stats: {
        promptTokens: 1200,
        completionTokens: 300,
        cachedTokens: 800,
        contextTokens: 1000,
        durationMs: 4200,
        tools: ['web_search', 'read_file']
      },
      failed: true,
      reasoning: '',
      toolRecords: []
    }

    const restored = chatMessageFromJSON(roundTrip(message))

    expect(restored.failed).toBe(true)
    const stats = restored.stats!
    expect(stats.promptTokens).toBe(1200)
    expect(stats.completionTokens).toBe(300)
    expect(stats.cachedTokens).toBe(800)
    expect(stats.contextTokens).toBe(1000)
    expect(stats.durationMs).toBe(4200)
    expect(stats.tools).toEqual(['web_search', 'read_file'])
  })

  test('ChatMessage JSON 往返保留思考过程与工具记录', () => {
    const message: ChatMessage = {
      id: 'm3',
      role: 'assistant',
      content: '已查询',
      createdAt: '2026-12-06T10:32:00.000',
      attachments: [],
      failed: false,
      reasoning: '先列出任务再确认',
      toolRecords: [
        {
          name: 'list_inquiries',
          arguments: '{"limit":5}',
          result: '最近的询价任务（共 2 条）',
          finished: true
        },
        { name: 'read_file', arguments: '{"path":"a.txt"}', result: '', finished: false }
      ]
    }

    const restored = chatMessageFromJSON(roundTrip(message))

    expect(restored.reasoning).toBe('先列出任务再确认')
    expect(restored.toolRecords).toHaveLength(2)
    expect(restored.toolRecords[0]!.finished).toBe(true)
    expect(restored.toolRecords[0]!.result).toContain('2 条')
    expect(restored.toolRecords[1]!.finished).toBe(false)
    expect(restored.toolRecords[1]!.arguments).toBe('{"path":"a.txt"}')
  })

  test('ChatConversation JSON 往返保留消息与时间', () => {
    const conversation: ChatConversation = {
      id: 'c1',
      title: '铝板询价',
      createdAt: '2026-12-06T10:00:00.000',
      updatedAt: '2026-12-06T10:05:00.000',
      pinned: true,
      modelTitled: false,
      messages: [
        {
          id: 'm1',
          role: 'assistant',
          content: '请补充数量',
          createdAt: '2026-12-06T10:01:00.000',
          attachments: [],
          failed: false,
          reasoning: '',
          toolRecords: []
        }
      ]
    }

    const restored = chatConversationFromJSON(roundTrip(conversation))

    expect(restored.id).toBe('c1')
    expect(restored.title).toBe('铝板询价')
    expect(restored.createdAt).toBe('2026-12-06T10:00:00.000')
    expect(restored.updatedAt).toBe('2026-12-06T10:05:00.000')
    expect(restored.pinned).toBe(true)
    expect(restored.messages[0]!.role).toBe('assistant')
    expect(restored.messages[0]!.content).toBe('请补充数量')
  })
})
