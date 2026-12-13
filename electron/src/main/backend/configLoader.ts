/** 配置文件加载：路径为空时尝试默认路径，文件缺失则使用内置默认值。 */

import fs from 'node:fs'
import path from 'node:path'
import { Config, defaultConfigPath } from './config'
import { AppError } from './errors'
import { environment } from './environment'

export function loadConfig(options: {
  path?: string | null
  baseDir: string
}): Config {
  const explicit = options.path != null
  const rawPath =
    options.path ?? environment().PQ_SERVER_CONFIG ?? defaultConfigPath
  const configFile = path.isAbsolute(rawPath)
    ? rawPath
    : `${options.baseDir}${path.sep}${rawPath}`
  let loadedFromDefault = true

  let contents = ''
  if (fs.existsSync(configFile)) {
    try {
      contents = fs.readFileSync(configFile, 'utf8')
    } catch (error) {
      throw AppError.config(`配置文件读取失败: ${configFile}`).withCause(
        String(error)
      )
    }
    loadedFromDefault = false
  } else if (explicit) {
    throw AppError.config(`配置文件不存在: ${configFile}`)
  }

  if (contents.trim().length === 0) {
    const config = Config.defaults(options.baseDir)
    config.loadedFromDefault = loadedFromDefault
    config.validate()
    return config
  }

  let parsed: unknown
  try {
    parsed = JSON.parse(contents)
  } catch (error) {
    throw AppError.config(`配置文件 ${configFile} 解析失败: ${String(error)}`)
  }
  if (typeof parsed !== 'object' || parsed === null || Array.isArray(parsed)) {
    throw AppError.config(`配置文件 ${configFile} 顶层必须是对象`)
  }

  const config = Config.fromJson(parsed as Record<string, unknown>, options.baseDir)
  config.loadedFromDefault = loadedFromDefault
  return config
}
