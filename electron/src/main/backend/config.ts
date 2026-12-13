/**
 * 配置模型与校验（对应详细设计 01 §5.2）。
 *
 * 纯逻辑 + path 工具；文件读取在 configLoader.ts。
 */

import path from 'node:path'
import { AppError } from './errors'

export const defaultConfigPath = 'config/server.json'

export class ServerConfig {
  host: string
  port: number
  tlsCert: string | null
  tlsKey: string | null
  httpThreads: number
  requestTimeoutMs: number
  /** 桌面端默认信任本机回环请求，免登录直接使用本机管理员身份。 */
  localTrust: boolean

  constructor(init: Partial<ServerConfig> = {}) {
    this.host = init.host ?? '127.0.0.1'
    this.port = init.port ?? 8443
    this.tlsCert = init.tlsCert ?? null
    this.tlsKey = init.tlsKey ?? null
    this.httpThreads = init.httpThreads ?? 8
    this.requestTimeoutMs = init.requestTimeoutMs ?? 30000
    this.localTrust = init.localTrust ?? true
  }
}

export class WorkerConfig {
  threads: number
  maxAttempts: number
  heartbeatMs: number

  constructor(init: Partial<WorkerConfig> = {}) {
    this.threads = init.threads ?? 4
    this.maxAttempts = init.maxAttempts ?? 3
    this.heartbeatMs = init.heartbeatMs ?? 5000
  }
}

export class DatabaseConfig {
  path: string
  readConnections: number
  busyTimeoutMs: number

  constructor(init: Partial<DatabaseConfig> = {}) {
    this.path = init.path ?? 'data/pricepair.db'
    this.readConnections = init.readConnections ?? 4
    this.busyTimeoutMs = init.busyTimeoutMs ?? 5000
  }
}

export class StorageConfig {
  attachmentsDir: string
  thumbDir: string
  maxUploadMb: number
  allowedExt: string[]

  constructor(init: Partial<StorageConfig> = {}) {
    this.attachmentsDir = init.attachmentsDir ?? 'data/attachments'
    this.thumbDir = init.thumbDir ?? 'data/thumbs'
    this.maxUploadMb = init.maxUploadMb ?? 20
    this.allowedExt = init.allowedExt ?? ['.png', '.jpg', '.jpeg', '.webp']
  }
}

export class ModelConfig {
  enabled: boolean
  primary: string
  backup: string | null
  timeoutMs: number
  dailyLimit: number
  monthlyLimit: number
  uploadMaskedOnly: boolean
  localPrimaryPath: string | null
  localBackupPath: string | null

  constructor(init: Partial<ModelConfig> = {}) {
    this.enabled = init.enabled ?? true
    this.primary = init.primary ?? 'qwen-vl'
    this.backup = init.backup ?? 'minicpm-v'
    this.timeoutMs = init.timeoutMs ?? 15000
    this.dailyLimit = init.dailyLimit ?? 300
    this.monthlyLimit = init.monthlyLimit ?? 6000
    this.uploadMaskedOnly = init.uploadMaskedOnly ?? true
    this.localPrimaryPath = init.localPrimaryPath ?? null
    this.localBackupPath = init.localBackupPath ?? null
  }
}

export class OcrConfig {
  engine: string
  lang: string
  maxImageSide: number

  constructor(init: Partial<OcrConfig> = {}) {
    this.engine = init.engine ?? 'tesseract'
    this.lang = init.lang ?? 'chi_sim+eng'
    this.maxImageSide = init.maxImageSide ?? 1600
  }
}

export class SearchConfig {
  maxCandidates: number
  weightsFile: string

  constructor(init: Partial<SearchConfig> = {}) {
    this.maxCandidates = init.maxCandidates ?? 20
    this.weightsFile = init.weightsFile ?? 'config/rank_weights.json'
  }
}

export class SecurityConfig {
  argon2MemKib: number
  argon2Ops: number
  tokenTtlMin: number
  maxLoginAttempts: number
  lockMinutes: number

  constructor(init: Partial<SecurityConfig> = {}) {
    this.argon2MemKib = init.argon2MemKib ?? 65536
    this.argon2Ops = init.argon2Ops ?? 3
    this.tokenTtlMin = init.tokenTtlMin ?? 480
    this.maxLoginAttempts = init.maxLoginAttempts ?? 5
    this.lockMinutes = init.lockMinutes ?? 15
  }
}

export class BackupConfig {
  dir: string
  intervalHours: number
  keep: number

  constructor(init: Partial<BackupConfig> = {}) {
    this.dir = init.dir ?? 'backup'
    this.intervalHours = init.intervalHours ?? 24
    this.keep = init.keep ?? 14
  }
}

export class Config {
  server: ServerConfig
  worker: WorkerConfig
  database: DatabaseConfig
  storage: StorageConfig
  model: ModelConfig
  ocr: OcrConfig
  search: SearchConfig
  security: SecurityConfig
  backup: BackupConfig
  /** 相对路径的基准目录（桌面端为项目 / 可执行文件目录）。 */
  baseDir: string
  loadedFromDefault: boolean

  constructor(init: {
    server: ServerConfig
    worker: WorkerConfig
    database: DatabaseConfig
    storage: StorageConfig
    model: ModelConfig
    ocr: OcrConfig
    search: SearchConfig
    security: SecurityConfig
    backup: BackupConfig
    baseDir: string
    loadedFromDefault?: boolean
  }) {
    this.server = init.server
    this.worker = init.worker
    this.database = init.database
    this.storage = init.storage
    this.model = init.model
    this.ocr = init.ocr
    this.search = init.search
    this.security = init.security
    this.backup = init.backup
    this.baseDir = init.baseDir
    this.loadedFromDefault = init.loadedFromDefault ?? true
  }

  static defaults(baseDir = '.'): Config {
    return new Config({
      server: new ServerConfig(),
      worker: new WorkerConfig(),
      database: new DatabaseConfig(),
      storage: new StorageConfig(),
      model: new ModelConfig(),
      ocr: new OcrConfig(),
      search: new SearchConfig(),
      security: new SecurityConfig(),
      backup: new BackupConfig(),
      baseDir
    })
  }

  resolvePath(raw: string): string {
    return path.isAbsolute(raw) ? raw : path.join(this.baseDir, raw)
  }

  get databasePath(): string {
    return this.resolvePath(this.database.path)
  }

  get attachmentsDir(): string {
    return this.resolvePath(this.storage.attachmentsDir)
  }

  get logDir(): string {
    return this.resolvePath('data/logs')
  }

  get backupDir(): string {
    return this.resolvePath(this.backup.dir)
  }

  validate(): void {
    const fields: string[] = []
    const problems: string[] = []

    const fail = (field: string, problem: string): void => {
      if (!fields.includes(field)) fields.push(field)
      problems.push(problem)
    }

    if (this.server.port < 1024 || this.server.port > 65535) {
      fail('server.port', '端口必须在 1024..=65535')
    }
    if (this.server.httpThreads < 2 || this.server.httpThreads > 64) {
      fail('server.http_threads', 'http_threads 必须在 2..=64')
    }
    if (this.server.requestTimeoutMs <= 0) {
      fail('server.request_timeout_ms', 'request_timeout_ms 必须大于 0')
    }

    const tlsCert = (this.server.tlsCert ?? '').trim()
    const tlsKey = (this.server.tlsKey ?? '').trim()
    if ((tlsCert.length > 0) !== (tlsKey.length > 0)) {
      fail('server.tls_cert', '证书与私钥必须同时配置')
      fail('server.tls_key', '证书与私钥必须同时配置')
    }

    if (
      this.worker.threads < 1 ||
      this.worker.threads > 16 ||
      this.worker.maxAttempts < 1 ||
      this.worker.maxAttempts > 5
    ) {
      fail('worker.threads', '工作线程数 1..=16、最大重试次数 1..=5')
      fail('worker.max_attempts', '工作线程数 1..=16、最大重试次数 1..=5')
    }
    if (
      this.database.path.trim().length === 0 ||
      this.database.readConnections < 1 ||
      this.database.readConnections > 16
    ) {
      fail('database.path', '数据库路径不能为空且读连接数必须在 1..=16')
      fail(
        'database.read_connections',
        '数据库路径不能为空且读连接数必须在 1..=16'
      )
    }
    if (
      this.storage.maxUploadMb < 1 ||
      this.storage.maxUploadMb > 100 ||
      this.storage.allowedExt.length === 0
    ) {
      fail('storage.max_upload_mb', '上传大小 1..=100MB，允许扩展名不能为空')
      fail('storage.allowed_ext', '上传大小 1..=100MB，允许扩展名不能为空')
    }
    if (
      this.model.timeoutMs < 1000 ||
      this.model.timeoutMs > 60000 ||
      this.model.dailyLimit > this.model.monthlyLimit
    ) {
      fail('model.timeout_ms', '模型超时 1000..=60000ms，日限额不能高于月限额')
      fail('model.daily_limit', '模型超时 1000..=60000ms，日限额不能高于月限额')
    }
    if (this.ocr.maxImageSide <= 0) {
      fail('ocr.max_image_side', 'max_image_side 必须大于 0')
    }
    if (
      this.security.argon2MemKib <= 0 ||
      this.security.argon2Ops <= 0 ||
      this.security.tokenTtlMin < 30 ||
      this.security.tokenTtlMin > 1440 ||
      this.security.maxLoginAttempts <= 0
    ) {
      fail('security', '安全参数必须大于 0')
    }
    if (this.backup.keep <= 0 || this.backup.intervalHours <= 0) {
      fail('backup', '备份周期与保留份数必须大于 0')
    }

    if (fields.length > 0) {
      throw AppError.validation(
        fields,
        `配置校验失败: ${problems.join('；')}`
      )
    }
  }

  static fromJson(data: Record<string, unknown>, baseDir = '.'): Config {
    const section = (name: string): Record<string, unknown> => {
      const value = data[name]
      return typeof value === 'object' && value !== null && !Array.isArray(value)
        ? (value as Record<string, unknown>)
        : {}
    }

    const asInt = (value: unknown, _fallback: number): number => {
      if (typeof value === 'number' && Number.isInteger(value)) return value
      if (typeof value === 'number') return Math.trunc(value)
      const text = value == null ? '' : String(value).trim()
      if (!/^[+-]?\d+$/.test(text)) {
        throw AppError.config(`配置项必须是整数: ${String(value)}`)
      }
      return Number.parseInt(text, 10)
    }

    const optionalString = (value: unknown): string | null => {
      const text = value == null ? '' : String(value).trim()
      return text.length === 0 ? null : text
    }

    const serverRaw = section('server')
    const workerRaw = section('worker')
    const databaseRaw = section('database')
    const storageRaw = section('storage')
    const modelRaw = section('model')
    const ocrRaw = section('ocr')
    const searchRaw = section('search')
    const securityRaw = section('security')
    const backupRaw = section('backup')

    const serverDefaults = new ServerConfig()
    const workerDefaults = new WorkerConfig()
    const databaseDefaults = new DatabaseConfig()
    const storageDefaults = new StorageConfig()
    const modelDefaults = new ModelConfig()
    const ocrDefaults = new OcrConfig()
    const searchDefaults = new SearchConfig()
    const securityDefaults = new SecurityConfig()
    const backupDefaults = new BackupConfig()

    const allowedExtRaw = storageRaw.allowed_ext
    const config = new Config({
      server: new ServerConfig({
        host:
          serverRaw.host == null
            ? serverDefaults.host
            : String(serverRaw.host),
        port: asInt(serverRaw.port, serverDefaults.port),
        tlsCert: optionalString(serverRaw.tls_cert),
        tlsKey: optionalString(serverRaw.tls_key),
        httpThreads: asInt(serverRaw.http_threads, serverDefaults.httpThreads),
        requestTimeoutMs: asInt(
          serverRaw.request_timeout_ms,
          serverDefaults.requestTimeoutMs
        ),
        localTrust:
          typeof serverRaw.local_trust === 'boolean'
            ? serverRaw.local_trust
            : serverDefaults.localTrust
      }),
      worker: new WorkerConfig({
        threads: asInt(workerRaw.threads, workerDefaults.threads),
        maxAttempts: asInt(workerRaw.max_attempts, workerDefaults.maxAttempts),
        heartbeatMs: asInt(workerRaw.heartbeat_ms, workerDefaults.heartbeatMs)
      }),
      database: new DatabaseConfig({
        path:
          databaseRaw.path == null
            ? databaseDefaults.path
            : String(databaseRaw.path),
        readConnections: asInt(
          databaseRaw.read_connections,
          databaseDefaults.readConnections
        ),
        busyTimeoutMs: asInt(
          databaseRaw.busy_timeout_ms,
          databaseDefaults.busyTimeoutMs
        )
      }),
      storage: new StorageConfig({
        attachmentsDir:
          storageRaw.attachments_dir == null
            ? storageDefaults.attachmentsDir
            : String(storageRaw.attachments_dir),
        thumbDir:
          storageRaw.thumb_dir == null
            ? storageDefaults.thumbDir
            : String(storageRaw.thumb_dir),
        maxUploadMb: asInt(storageRaw.max_upload_mb, storageDefaults.maxUploadMb),
        allowedExt: Array.isArray(allowedExtRaw)
          ? allowedExtRaw.map((item) => String(item))
          : storageDefaults.allowedExt
      }),
      model: new ModelConfig({
        enabled:
          typeof modelRaw.enabled === 'boolean'
            ? modelRaw.enabled
            : modelDefaults.enabled,
        primary:
          modelRaw.primary == null
            ? modelDefaults.primary
            : String(modelRaw.primary),
        backup:
          optionalString(modelRaw.backup) ?? modelDefaults.backup ?? undefined,
        timeoutMs: asInt(modelRaw.timeout_ms, modelDefaults.timeoutMs),
        dailyLimit: asInt(modelRaw.daily_limit, modelDefaults.dailyLimit),
        monthlyLimit: asInt(modelRaw.monthly_limit, modelDefaults.monthlyLimit),
        uploadMaskedOnly:
          typeof modelRaw.upload_masked_only === 'boolean'
            ? modelRaw.upload_masked_only
            : modelDefaults.uploadMaskedOnly,
        localPrimaryPath: optionalString(modelRaw.local_primary_path),
        localBackupPath: optionalString(modelRaw.local_backup_path)
      }),
      ocr: new OcrConfig({
        engine:
          ocrRaw.engine == null ? ocrDefaults.engine : String(ocrRaw.engine),
        lang: ocrRaw.lang == null ? ocrDefaults.lang : String(ocrRaw.lang),
        maxImageSide: asInt(ocrRaw.max_image_side, ocrDefaults.maxImageSide)
      }),
      search: new SearchConfig({
        maxCandidates: asInt(
          searchRaw.max_candidates,
          searchDefaults.maxCandidates
        ),
        weightsFile:
          searchRaw.weights_file == null
            ? searchDefaults.weightsFile
            : String(searchRaw.weights_file)
      }),
      security: new SecurityConfig({
        argon2MemKib: asInt(
          securityRaw.argon2_mem_kib,
          securityDefaults.argon2MemKib
        ),
        argon2Ops: asInt(securityRaw.argon2_ops, securityDefaults.argon2Ops),
        tokenTtlMin: asInt(
          securityRaw.token_ttl_min,
          securityDefaults.tokenTtlMin
        ),
        maxLoginAttempts: asInt(
          securityRaw.max_login_attempts,
          securityDefaults.maxLoginAttempts
        ),
        lockMinutes: asInt(securityRaw.lock_minutes, securityDefaults.lockMinutes)
      }),
      backup: new BackupConfig({
        dir: backupRaw.dir == null ? backupDefaults.dir : String(backupRaw.dir),
        intervalHours: asInt(
          backupRaw.interval_hours,
          backupDefaults.intervalHours
        ),
        keep: asInt(backupRaw.keep, backupDefaults.keep)
      }),
      baseDir,
      loadedFromDefault: false
    })

    Config.normalizeWithWarnings(config)
    config.validate()
    return config
  }

  static normalizeWithWarnings(config: Config): void {
    const defaults = Config.defaults(config.baseDir)
    if (config.search.maxCandidates < 1 || config.search.maxCandidates > 100) {
      console.warn(
        `[WARN] search.max_candidates=${config.search.maxCandidates} 超出 1..=100，取默认 20`
      )
      config.search.maxCandidates = defaults.search.maxCandidates
    }
    if (config.backup.keep < 3 || config.backup.keep > 90) {
      console.warn(
        `[WARN] backup.keep=${config.backup.keep} 超出 3..=90，取默认 14`
      )
      config.backup.keep = defaults.backup.keep
    }
  }
}
