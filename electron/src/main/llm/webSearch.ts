/** 联网搜索失败（网络不可达、被限流、页面结构变化等）。 */
export class WebSearchException extends Error {
  constructor(message: string) {
    super(message)
    this.name = 'WebSearchException'
  }
}

/** 一条搜索结果。 */
export interface WebSearchResult {
  title: string
  url: string
  snippet: string
}

/**
 * 联网搜索：请求 Bing 搜索结果页并提取标题 / 链接 / 摘要。
 *
 * 不需要额外的搜索 API Key；在无法访问 Bing 的网络里会抛出
 * WebSearchException，由对话层提示用户。
 */
export class WebSearchService {
  private static readonly userAgent =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 ' +
    '(KHTML, like Gecko) Chrome/124.0 Safari/537.36'

  async search(query: string, options: { maxResults?: number } = {}): Promise<
    WebSearchResult[]
  > {
    const trimmed = query.trim()
    if (trimmed.length === 0) {
      throw new WebSearchException('搜索关键词不能为空')
    }
    try {
      const url = new URL('https://cn.bing.com/search')
      url.searchParams.set('q', trimmed)
      const response = await fetch(url, {
        headers: {
          'user-agent': WebSearchService.userAgent,
          'accept-language': 'zh-CN,zh;q=0.9,en;q=0.8'
        },
        signal: AbortSignal.timeout(20000)
      })
      if (response.status !== 200) {
        throw new WebSearchException(`搜索服务返回 HTTP ${response.status}`)
      }
      const html = await response.text()
      return parseBingResults(html, { maxResults: options.maxResults ?? 5 })
    } catch (error) {
      if (error instanceof WebSearchException) throw error
      if (error instanceof Error && error.name === 'TimeoutError') {
        throw new WebSearchException('搜索请求超时')
      }
      throw new WebSearchException(`无法连接搜索服务：${String(error)}`)
    }
  }
}

/** 从 Bing 结果页 HTML 中提取结果（独立出来便于单元测试）。 */
export function parseBingResults(
  html: string,
  options: { maxResults?: number } = {}
): WebSearchResult[] {
  const maxResults = options.maxResults ?? 5
  const results: WebSearchResult[] = []
  const blocks = html.split('<li class="b_algo"')
  const titlePattern = /<h2[^>]*>\s*<a[^>]*href="([^"]+)"[^>]*>(.*?)<\/a>/gs
  const snippetPattern = /<p[^>]*>(.*?)<\/p>/gs

  for (let index = 1; index < blocks.length; index++) {
    if (results.length >= maxResults) break
    const block = blocks[index]!
    const titleMatch = titlePattern.exec(block)
    titlePattern.lastIndex = 0
    if (titleMatch === null) continue
    const url = decodeHtml(titleMatch[1] ?? '')
    const title = stripTags(titleMatch[2] ?? '')
    if (url.length === 0 || title.length === 0) continue
    const snippetMatch = snippetPattern.exec(block)
    snippetPattern.lastIndex = 0
    results.push({
      title,
      url,
      snippet:
        snippetMatch === null ? '' : stripTags(snippetMatch[1] ?? '')
    })
  }
  return results
}

function stripTags(html: string): string {
  return decodeHtml(html.replace(/<[^>]+>/g, ' '))
    .replace(/\s+/g, ' ')
    .trim()
}

function decodeHtml(text: string): string {
  let result = text
    .replace(/&amp;/g, '&')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'")
    .replace(/&apos;/g, "'")
    .replace(/&nbsp;/g, ' ')
  result = result.replace(/&#(\d+);/g, (_, code: string) =>
    String.fromCodePoint(Number.parseInt(code, 10))
  )
  result = result.replace(/&#x([0-9a-fA-F]+);/g, (_, code: string) =>
    String.fromCodePoint(Number.parseInt(code, 16))
  )
  return result
}
