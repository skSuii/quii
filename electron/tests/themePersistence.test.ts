// @vitest-environment jsdom
import { beforeEach, expect, test } from 'vitest'
import {
  InMemoryStorageBackend,
  PersistenceManager
} from '@renderer/managers/persistence'
import { ThemeManager } from '@renderer/managers/theme'
import { AccentManager } from '@renderer/managers/accent'
import { installBridge } from './helpers/bridge'

beforeEach(() => {
  installBridge()
  // 每个用例都用全新的内存后端模拟一次「重新启动」。
  PersistenceManager.instance.setBackend(new InMemoryStorageBackend())
})

test('主题模式写入后可跨启动恢复', async () => {
  await ThemeManager.instance.setMode('dark')
  await ThemeManager.instance.init()
  expect(ThemeManager.instance.mode.value).toBe('dark')

  await ThemeManager.instance.setMode('light')
  await ThemeManager.instance.init()
  expect(ThemeManager.instance.mode.value).toBe('light')
})

test('强调色写入后可跨启动恢复，重置回到蓝色', async () => {
  await AccentManager.instance.setAccent('purple')
  await AccentManager.instance.init()
  expect(AccentManager.instance.accent.value).toBe('purple')

  await AccentManager.instance.reset()
  await AccentManager.instance.init()
  expect(AccentManager.instance.accent.value).toBe('blue')
})
