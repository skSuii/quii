/**
 * 只读资源读取：开发时读项目目录，打包后读 resources 目录。
 *
 * 迁移 SQL 与手机页面属于运行时资源，由 electron-builder 的
 * extraResources 复制到 resourcesPath 下。
 */

import fs from 'node:fs'
import path from 'node:path'
import { migrationAssets } from './backend/migrations'

/** 资源根目录：打包后为 resourcesPath，开发时为项目根目录。 */
export function resourceRoot(options: {
  isPackaged: boolean
  resourcesPath: string
  baseDir: string
}): string {
  return options.isPackaged ? options.resourcesPath : options.baseDir
}

/** 按 migrationAssets 顺序读取迁移 SQL 内容。 */
export function readMigrationSql(root: string): string[] {
  return migrationAssets.map((asset) =>
    fs.readFileSync(path.join(root, asset), 'utf8')
  )
}

/** 手机端局域网页面。 */
export function readPhonePage(root: string): string {
  return fs.readFileSync(
    path.join(root, 'assets', 'phone_web', 'index.html'),
    'utf8'
  )
}

/**
 * 打包运行时：首次启动把随包的配置样例复制到用户目录。
 *
 * 配置与数据库放在可写的 userData 下（%APPDATA%/quote），
 * 而不是只读的安装目录。
 */
export function ensureDefaultConfig(baseDir: string, root: string): void {
  const target = path.join(baseDir, 'config', 'server.json')
  if (fs.existsSync(target)) return
  const example = path.join(root, 'config', 'server.example.json')
  if (!fs.existsSync(example)) return
  fs.mkdirSync(path.dirname(target), { recursive: true })
  fs.copyFileSync(example, target)
}
