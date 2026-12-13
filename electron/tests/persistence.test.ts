import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { afterEach, beforeEach, describe, expect, test } from 'vitest'
import {
  FileStorageBackend
} from '@main/managers/persistence'
import {
  InMemoryStorageBackend,
  PersistenceKeys,
  PersistenceManager
} from '@renderer/managers/persistence'
import { ChatHistoryManager } from '@renderer/managers/chatHistory'

describe('文件存储后端', () => {
  let directory: string

  beforeEach(() => {
    directory = fs.mkdtempSync(path.join(os.tmpdir(), 'quote_storage_'))
  })

  afterEach(() => {
    fs.rmSync(directory, { recursive: true, force: true })
  })

  test('写入后可重新打开读取，损坏文件不阻断启动', async () => {
    const first = await FileStorageBackend.open(directory)
    await first.write('theme_mode', 'dark')
    await first.write('accent_color', 'purple')

    const reopened = await FileStorageBackend.open(directory)
    expect(await reopened.read('theme_mode')).toBe('dark')
    expect(await reopened.read('accent_color')).toBe('purple')

    // 文件损坏时返回空数据而不是抛异常，应用仍可正常启动。
    fs.writeFileSync(path.join(directory, 'preferences.json'), '{broken json')
    const recovered = await FileStorageBackend.open(directory)
    expect(await recovered.read('theme_mode')).toBeNull()
  })
})

describe('对话历史恢复', () => {
  beforeEach(() => {
    // 每个用例都用全新的内存后端模拟一次「重新启动」。
    PersistenceManager.instance.setBackend(new InMemoryStorageBackend())
  })

  test('对话历史、当前会话与置顶状态可从存储恢复', async () => {
    const payload = JSON.stringify([
      {
        id: 'c1',
        title: '铝板询价',
        createdAt: '2026-12-06T10:00:00',
        updatedAt: '2026-12-06T10:05:00',
        messages: [],
        modelTitled: true,
        pinned: false
      },
      {
        id: 'c2',
        title: '包装报价',
        createdAt: '2026-12-06T09:00:00',
        updatedAt: '2026-12-06T09:30:00',
        messages: [],
        modelTitled: false,
        pinned: true
      }
    ])
    await PersistenceManager.instance.setString(
      PersistenceKeys.chatConversations,
      payload
    )
    await PersistenceManager.instance.setString(
      PersistenceKeys.chatActiveConversation,
      'c2'
    )

    const manager = new ChatHistoryManager()
    await manager.init()

    expect(manager.items.value).toHaveLength(2)
    expect(manager.activeId.value).toBe('c2')
    expect(manager.active.title).toBe('包装报价')
    // 置顶会话排在列表最前面，即使它不是最近更新的。
    expect(manager.sorted[0]!.id).toBe('c2')
    expect(manager.byId('c2')?.pinned).toBe(true)
    expect(manager.byId('c1')?.modelTitled).toBe(true)
  })
})
