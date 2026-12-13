import fs from 'node:fs'
import fsp from 'node:fs/promises'
import path from 'node:path'

/** 文件工具的可读错误：越界路径、文件不存在、二进制文件等。 */
export class LocalToolException extends Error {
  constructor(message: string) {
    super(message)
    this.name = 'LocalToolException'
  }
}

/** 读取文件的结果：正文 + 是否被截断。 */
export interface FileReadResult {
  text: string
  truncated: boolean
  totalChars: number
}

/** 内容检索命中的一行。 */
export interface ContentMatch {
  path: string
  line: number
  preview: string
}

/**
 * 本地文件工具：只在受限的「文件工作目录」内搜索文件名、读取内容、按内容检索。
 *
 * 该目录来自模型设置（LlmConfig.fileRoot），未配置时使用用户主目录。
 * 所有路径都会先规范化再校验是否在目录内，防止 `..` 穿越到其他位置。
 */
export class LocalFileTools {
  private readonly _root: string

  constructor(options: { root?: string | null } = {}) {
    const raw = options.root
    this._root = LocalFileTools.normalize(
      raw == null || raw.trim().length === 0 ? LocalFileTools.defaultRoot() : raw.trim()
    )
  }

  /** 允许访问的根目录（绝对路径）。 */
  get root(): string {
    return this._root
  }

  private static defaultRoot(): string {
    return process.env.USERPROFILE ?? process.env.HOME ?? process.cwd()
  }

  private static normalize(target: string): string {
    return path.normalize(path.resolve(target))
  }

  private static contains(root: string, candidate: string): boolean {
    const caseInsensitive = process.platform === 'win32'
    const normalizedRoot = caseInsensitive ? root.toLowerCase() : root
    const normalizedCandidate = caseInsensitive ? candidate.toLowerCase() : candidate
    return (
      normalizedCandidate === normalizedRoot ||
      normalizedCandidate.startsWith(`${normalizedRoot}${path.sep}`)
    )
  }

  /** 把路径解析为工作目录内的绝对路径；越界返回 null。 */
  resolve(target: string): string | null {
    const raw = target.trim()
    if (raw.length === 0) return null
    const combined = path.isAbsolute(raw) ? raw : path.join(this._root, raw)
    const normalized = LocalFileTools.normalize(combined)
    return LocalFileTools.contains(this._root, normalized) ? normalized : null
  }

  /** 最多扫描的文件数，避免在超大目录里长时间阻塞。 */
  private static readonly maxScanEntries = 20000
  /** 单个文件读取上限：5 MB。 */
  private static readonly maxReadBytes = 5 * 1024 * 1024
  /** 内容检索时单个文件上限：1 MB。 */
  private static readonly maxSearchFileBytes = 1024 * 1024

  private static readonly skippedDirectories = new Set([
    '.git',
    '.svn',
    '.hg',
    'node_modules',
    'build',
    'target',
    '.dart_tool',
    '.idea',
    '.vscode',
    '__pycache__',
    '.venv',
    'venv',
    'AppData',
    'Windows',
    'Program Files',
    'Program Files (x86)',
    'ProgramData',
    'System Volume Information',
    '$Recycle.Bin'
  ])

  /** 广度优先遍历文件；跳过隐藏目录与常见的依赖 / 系统目录。 */
  private async *walkFiles(root: string, maxDepth = 8): AsyncGenerator<string> {
    const queue: Array<{ directory: string; depth: number }> = [
      { directory: root, depth: 0 }
    ]
    let visited = 0
    while (queue.length > 0) {
      const entry = queue.shift()!
      let children: fs.Dirent[]
      try {
        children = await fsp.readdir(entry.directory, { withFileTypes: true })
      } catch {
        continue
      }
      for (const child of children) {
        visited++
        if (visited > LocalFileTools.maxScanEntries) return
        const name = child.name
        const fullPath = path.join(entry.directory, name)
        if (child.isDirectory()) {
          if (entry.depth >= maxDepth) continue
          if (name.startsWith('.') || LocalFileTools.skippedDirectories.has(name)) {
            continue
          }
          queue.push({ directory: fullPath, depth: entry.depth + 1 })
        } else if (child.isFile()) {
          yield fullPath
        }
      }
    }
  }

  private requireDirectory(target?: string | null): string {
    const resolved =
      target == null || target.trim().length === 0
        ? this._root
        : this.resolve(target.trim())
    if (resolved === null) {
      throw new LocalToolException(
        `目录不在文件工作目录内：${target ?? this._root}`
      )
    }
    let stat: fs.Stats
    try {
      stat = fs.statSync(resolved)
    } catch {
      throw new LocalToolException(`目录不存在：${resolved}`)
    }
    if (!stat.isDirectory()) {
      throw new LocalToolException(`目录不存在：${resolved}`)
    }
    return resolved
  }

  /** 按文件名搜索（支持 `*` / `?` 通配符，不区分大小写）。 */
  async searchFiles(options: {
    query: string
    directory?: string | null
    maxResults?: number
  }): Promise<string[]> {
    const root = this.requireDirectory(options.directory)
    const matcher = LocalFileTools.nameMatcher(options.query)
    if (matcher === null) {
      throw new LocalToolException('搜索关键词不能为空')
    }
    const maxResults = options.maxResults ?? 20
    const results: string[] = []
    for await (const file of this.walkFiles(root)) {
      if (!matcher(path.basename(file))) continue
      results.push(file)
      if (results.length >= maxResults) break
    }
    return results
  }

  /** 读取文本文件内容（按字符截断）。 */
  async readFile(
    target: string,
    options: { maxChars?: number } = {}
  ): Promise<FileReadResult> {
    const resolved = this.resolve(target)
    if (resolved === null) {
      throw new LocalToolException(`路径不在文件工作目录内：${target}`)
    }
    let stat: fs.Stats
    try {
      stat = await fsp.stat(resolved)
    } catch {
      throw new LocalToolException(`文件不存在：${resolved}`)
    }
    if (!stat.isFile()) {
      throw new LocalToolException(`文件不存在：${resolved}`)
    }
    if (stat.size > LocalFileTools.maxReadBytes) {
      throw new LocalToolException(
        `文件过大（${(stat.size / 1024 / 1024).toFixed(1)} MB），请读取更小的文件`
      )
    }
    const bytes = await fsp.readFile(resolved)
    if (bytes.includes(0)) {
      throw new LocalToolException('这是二进制文件，暂不支持读取')
    }
    const text = bytes.toString('utf8')
    const limit = Math.min(30000, Math.max(1, options.maxChars ?? 12000))
    return {
      text: text.length > limit ? text.substring(0, limit) : text,
      truncated: text.length > limit,
      totalChars: text.length
    }
  }

  /** 在文件内容中搜索普通文本（不区分大小写），返回文件、行号与预览。 */
  async searchContent(options: {
    query: string
    directory?: string | null
    fileExtension?: string | null
    maxResults?: number
  }): Promise<ContentMatch[]> {
    const needle = options.query.trim().toLowerCase()
    if (needle.length === 0) {
      throw new LocalToolException('搜索关键词不能为空')
    }
    const root = this.requireDirectory(options.directory)
    const extension = LocalFileTools.normalizeExtension(options.fileExtension)
    const maxResults = options.maxResults ?? 10
    const matches: ContentMatch[] = []

    for await (const file of this.walkFiles(root)) {
      if (extension !== null && !file.toLowerCase().endsWith(`.${extension}`)) {
        continue
      }
      let stat: fs.Stats
      try {
        stat = await fsp.stat(file)
      } catch {
        continue
      }
      if (stat.size === 0 || stat.size > LocalFileTools.maxSearchFileBytes) continue
      const bytes = await fsp.readFile(file)
      if (bytes.includes(0)) continue
      const text = bytes.toString('utf8')
      const lines = text.split(/\r\n|\n|\r/)
      for (let index = 0; index < lines.length; index++) {
        const line = lines[index]!
        if (!line.toLowerCase().includes(needle)) continue
        const preview = line.trim()
        matches.push({
          path: file,
          line: index + 1,
          preview:
            preview.length > 200 ? `${preview.substring(0, 200)}…` : preview
        })
        if (matches.length >= maxResults) return matches
      }
    }
    return matches
  }

  private static normalizeExtension(raw?: string | null): string | null {
    if (raw == null) return null
    const trimmed = raw.trim().toLowerCase().replace(/^\./, '')
    return trimmed.length === 0 ? null : trimmed
  }

  private static nameMatcher(query: string): ((name: string) => boolean) | null {
    const trimmed = query.trim()
    if (trimmed.length === 0) return null
    if (!trimmed.includes('*') && !trimmed.includes('?')) {
      const needle = trimmed.toLowerCase()
      return (name) => name.toLowerCase().includes(needle)
    }
    const pattern = [...trimmed]
      .map((char) => {
        if (char === '*') return '.*'
        if (char === '?') return '.'
        return char.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
      })
      .join('')
    const regex = new RegExp(`^${pattern}$`, 'i')
    return (name) => regex.test(name)
  }
}
