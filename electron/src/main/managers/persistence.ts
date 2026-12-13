/**
 * 文件持久化后端：所有键值对保存在一个 JSON 文件里。
 *
 * 默认路径为 Electron userData 下的 preferences.json
 * （Windows：%APPDATA%/quote/preferences.json，与旧版 Flutter 客户端一致）。
 */

import fs from 'node:fs'
import fsp from 'node:fs/promises'
import path from 'node:path'

/** 持久化存储后端接口。 */
export interface StorageBackend {
  read(key: string): Promise<string | null>
  write(key: string, value: string): Promise<void>
  remove(key: string): Promise<void>
  clear(): Promise<void>
}

export class FileStorageBackend implements StorageBackend {
  private readonly file: string
  private readonly data: Map<string, string>
  /** 串行化写盘：高频保存不会并发覆盖同一个临时文件。 */
  private pending: Promise<void> = Promise.resolve()

  private constructor(file: string, data: Map<string, string>) {
    this.file = file
    this.data = data
  }

  /** 打开存储；测试可传入 directory 指向临时目录。 */
  static async open(directory: string): Promise<FileStorageBackend> {
    await fsp.mkdir(directory, { recursive: true })
    const file = path.join(directory, 'preferences.json')
    const data = new Map<string, string>()
    if (fs.existsSync(file)) {
      try {
        const decoded = JSON.parse(await fsp.readFile(file, 'utf8')) as unknown
        if (decoded !== null && typeof decoded === 'object' && !Array.isArray(decoded)) {
          for (const [key, value] of Object.entries(decoded as Record<string, unknown>)) {
            data.set(key, String(value))
          }
        }
      } catch {
        // 文件损坏时忽略旧内容，避免应用无法启动；旧文件保留待人工排查。
      }
    }
    return new FileStorageBackend(file, data)
  }

  private flush(): Promise<void> {
    const snapshot = Object.fromEntries(this.data)
    this.pending = this.pending
      .catch(() => undefined)
      .then(() => this.writeSnapshot(snapshot))
    return this.pending
  }

  private async writeSnapshot(snapshot: Record<string, string>): Promise<void> {
    const temporary = `${this.file}.tmp`
    await fsp.writeFile(temporary, JSON.stringify(snapshot), { flush: true })
    if (fs.existsSync(this.file)) {
      await fsp.unlink(this.file)
    }
    await fsp.rename(temporary, this.file)
  }

  async read(key: string): Promise<string | null> {
    return this.data.get(key) ?? null
  }

  async write(key: string, value: string): Promise<void> {
    this.data.set(key, value)
    await this.flush()
  }

  async remove(key: string): Promise<void> {
    this.data.delete(key)
    await this.flush()
  }

  async clear(): Promise<void> {
    this.data.clear()
    await this.flush()
  }
}
