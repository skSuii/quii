/**
 * 检索文本归一化与中文切分。
 *
 * FTS5 的 unicode61 会把一整段连续汉字当成一个 token，直接用整段查询
 * 命中率很低。这里把汉字串展开成 bigram 写入索引，查询时也用 bigram
 * 组合成 AND 表达式，从而近似「包含」语义。
 */

function isCjk(codePoint: number): boolean {
  return (
    (codePoint >= 0x4e00 && codePoint <= 0x9fff) ||
    (codePoint >= 0x3400 && codePoint <= 0x4dbf) ||
    (codePoint >= 0xf900 && codePoint <= 0xfaff)
  )
}

/** 全角转半角、英文小写、压缩空白。 */
export function normalizeSearchText(input: string): string {
  let buffer = ''
  for (const char of input) {
    let value = char.codePointAt(0)!
    if (value === 0x3000) {
      value = 0x20
    } else if (value >= 0xff01 && value <= 0xff5e) {
      value -= 0xfee0
    }
    if (value >= 0x41 && value <= 0x5a) value += 0x20
    buffer += String.fromCodePoint(value)
  }
  return buffer.replace(/\s+/g, ' ').trim()
}

/** 写入 FTS 的文本：原文 + 每个汉字连续段的 bigram。 */
export function expandForIndex(input: string): string {
  const normalized = normalizeSearchText(input)
  if (normalized.length === 0) return ''

  const extra: string[] = []
  let run = ''
  const flush = (): void => {
    if (run.length > 1) {
      for (let i = 0; i + 1 < run.length; i++) {
        extra.push(run.substring(i, i + 2))
      }
    }
    run = ''
  }

  for (const char of normalized) {
    if (isCjk(char.codePointAt(0)!)) {
      run += char
    } else {
      flush()
    }
  }
  flush()

  return extra.length === 0 ? normalized : `${normalized} ${extra.join(' ')}`
}

/** 从文本中抽出数字（含小数），用于 normalized_numbers 列。 */
export function extractNumbers(input: string): string {
  const matches = normalizeSearchText(input).match(/[0-9]+(?:\.[0-9]+)?/g) ?? []
  const unique = new Set<string>()
  for (const match of matches) unique.add(match)
  return [...unique].join(' ')
}

function quoteTerm(term: string): string {
  if (term.endsWith('*')) {
    // 单字前缀匹配：汉字是合法 bareword，直接 `铝*`。
    return term
  }
  return `"${term}"`
}

/** 把用户输入转成 FTS5 查询表达式；没有可用词时返回空串。 */
export function buildFtsQuery(input: string): string {
  const normalized = normalizeSearchText(input)
  if (normalized.length === 0) return ''

  const terms: string[] = []
  const seen = new Set<string>()
  const add = (term: string): void => {
    if (term.length === 0 || seen.has(term)) return
    seen.add(term)
    terms.push(term)
  }

  let cjk = ''
  let ascii = ''

  const flushCjk = (): void => {
    if (cjk.length === 0) return
    if (cjk.length === 1) {
      add(`${cjk}*`)
    } else {
      for (let i = 0; i + 1 < cjk.length; i++) {
        add(cjk.substring(i, i + 2))
      }
    }
    cjk = ''
  }

  const flushAscii = (): void => {
    if (ascii.length === 0) return
    for (const token of ascii.split(/[^a-z0-9]+/)) {
      add(token)
    }
    ascii = ''
  }

  for (const char of normalized) {
    const codePoint = char.codePointAt(0)!
    if (isCjk(codePoint)) {
      flushAscii()
      cjk += char
    } else if (
      (codePoint >= 0x61 && codePoint <= 0x7a) ||
      (codePoint >= 0x30 && codePoint <= 0x39)
    ) {
      flushCjk()
      ascii += char
    } else {
      flushCjk()
      flushAscii()
    }
  }
  flushCjk()
  flushAscii()

  return terms.map(quoteTerm).join(' AND ')
}
