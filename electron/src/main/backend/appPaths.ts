/** 应用目录解析：开发时为项目根目录，打包后为可执行文件所在目录。 */

import fs from 'node:fs'
import path from 'node:path'

export class AppPaths {
  /** 配置与数据目录的基准。 */
  readonly baseDir: string

  constructor(baseDir: string) {
    this.baseDir = baseDir
  }

  get configFile(): string {
    return path.join(this.baseDir, 'config', 'server.json')
  }

  get dataDir(): string {
    return path.join(this.baseDir, 'data')
  }

  /**
   * 解析基准目录。
   *
   * 开发时从当前目录向上查找项目根（包含 package.json 与 electron.vite.config.ts）；
   * 发布时为可执行文件所在目录。由 main 入口传入平台信息，便于脱离 Electron 测试。
   */
  static resolve(options: {
    isPackaged: boolean
    executableDir: string
    cwd: string
  }): AppPaths {
    if (options.isPackaged) return new AppPaths(options.executableDir)
    let directory = path.resolve(options.cwd)
    for (let depth = 0; depth < 8; depth++) {
      if (
        fs.existsSync(path.join(directory, 'package.json')) &&
        fs.existsSync(path.join(directory, 'electron.vite.config.ts'))
      ) {
        return new AppPaths(directory)
      }
      const parent = path.dirname(directory)
      if (parent === directory) break
      directory = parent
    }
    return new AppPaths(options.executableDir)
  }
}

export function ensureDirectory(directoryPath: string): string {
  fs.mkdirSync(directoryPath, { recursive: true })
  return directoryPath
}
