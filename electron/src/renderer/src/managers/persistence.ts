/**
 * 持久化管理器：所有跨页面 / 跨启动保存的数据都走这里。
 *
 * 默认内存后端；renderer 启动时注入 IpcStorageBackend，把数据写到
 * main 进程的 preferences.json（与旧版客户端同一目录）。
 */

import { api } from '../api/client'

/** 持久化存储后端接口。 */
export interface StorageBackend {
  read(key: string): Promise<string | null>
  write(key: string, value: string): Promise<void>
  remove(key: string): Promise<void>
  clear(): Promise<void>
}

/** 默认后端：仅保存在内存中，应用重启后失效。 */
export class InMemoryStorageBackend implements StorageBackend {
  private data = new Map<string, string>()

  async read(key: string): Promise<string | null> {
    return this.data.get(key) ?? null
  }

  async write(key: string, value: string): Promise<void> {
    this.data.set(key, value)
  }

  async remove(key: string): Promise<void> {
    this.data.delete(key)
  }

  async clear(): Promise<void> {
    this.data.clear()
  }
}

/** 通过 IPC 写到 main 进程的 preferences.json。 */
export class IpcStorageBackend implements StorageBackend {
  read(key: string): Promise<string | null> {
    return api.prefsGet(key)
  }

  write(key: string, value: string): Promise<void> {
    return api.prefsSet(key, value)
  }

  remove(key: string): Promise<void> {
    return api.prefsRemove(key)
  }

  clear(): Promise<void> {
    return api.prefsClear()
  }
}

/** 常用键名，集中管理避免拼写错误。 */
export const PersistenceKeys = {
  themeMode: 'theme_mode',
  accentColor: 'accent_color',
  llmConfig: 'llm_config',
  chatConversations: 'chat_conversations',
  chatActiveConversation: 'chat_active_conversation',
  chatDrafts: 'chat_drafts'
} as const

export class PersistenceManager {
  static readonly instance = new PersistenceManager()
  private backend: StorageBackend = new InMemoryStorageBackend()

  private constructor() {}

  /** 替换存储后端（renderer 启动时接入 IPC 后端）。 */
  setBackend(backend: StorageBackend): void {
    this.backend = backend
  }

  async getString(key: string, defaultValue?: string): Promise<string | null> {
    const value = await this.backend.read(key)
    return value ?? defaultValue ?? null
  }

  setString(key: string, value: string): Promise<void> {
    return this.backend.write(key, value)
  }

  async getBool(key: string, defaultValue = false): Promise<boolean> {
    const value = await this.backend.read(key)
    if (value === null) return defaultValue
    return value === 'true' || value === '1'
  }

  setBool(key: string, value: boolean): Promise<void> {
    return this.backend.write(key, value.toString())
  }

  async getInt(key: string, defaultValue = 0): Promise<number> {
    const value = await this.backend.read(key)
    const parsed = Number.parseInt(value ?? '', 10)
    return Number.isNaN(parsed) ? defaultValue : parsed
  }

  setInt(key: string, value: number): Promise<void> {
    return this.backend.write(key, value.toString())
  }

  remove(key: string): Promise<void> {
    return this.backend.remove(key)
  }

  clear(): Promise<void> {
    return this.backend.clear()
  }
}
