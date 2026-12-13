import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { afterEach, beforeEach, describe, expect, test } from 'vitest'
import { LocalFileTools } from '@main/llm/localFiles'
import {
  QuoteToolExecutor,
  type InquiryToolApi
} from '@main/llm/quoteTools'
import {
  parseBingResults,
  WebSearchResult,
  WebSearchService
} from '@main/llm/webSearch'

/** 固定返回结果的联网搜索，避免测试依赖真实网络。 */
class FakeWebSearch extends WebSearchService {
  override async search(
    query: string,
    _options: { maxResults?: number } = {}
  ): Promise<WebSearchResult[]> {
    return [
      {
        title: '示例结果',
        url: 'https://example.com/quote',
        snippet: `关于 ${query} 的摘要`
      }
    ]
  }
}

const fakeApi: InquiryToolApi = {
  async createInquiry() {
    return 7
  },
  async listInquiries() {
    return []
  },
  async getInquiry(id) {
    return id === 3
      ? {
          id: 3,
          status: 'DRAFT',
          sourceChannel: 'manual',
          sourceTag: 'open',
          rawRequest: '需要 2.0mm 铝板'
        }
      : null
  }
}

describe('QuoteToolExecutor 文件工具', () => {
  let tempDir: string
  let executor: QuoteToolExecutor

  beforeEach(() => {
    tempDir = fs.mkdtempSync(path.join(os.tmpdir(), 'quote_llm_tools_'))
    fs.mkdirSync(path.join(tempDir, 'sub'))
    fs.writeFileSync(
      path.join(tempDir, 'notes.md'),
      '第一行\n报价规则：按重量计算\n'
    )
    fs.writeFileSync(path.join(tempDir, 'sub', 'quote.dart'), 'void main() {}\n')
    executor = new QuoteToolExecutor({
      api: fakeApi,
      fileTools: new LocalFileTools({ root: tempDir }),
      webSearch: new FakeWebSearch()
    })
  })

  afterEach(() => {
    fs.rmSync(tempDir, { recursive: true, force: true })
  })

  test('search_files 按文件名匹配并返回路径', async () => {
    const outcome = await executor.execute({
      id: 'c1',
      name: 'search_files',
      arguments: '{"query":"*.md"}'
    })
    expect(outcome.content).toContain('notes.md')
    expect(outcome.content).not.toContain('quote.dart')
  })

  test('read_file 读取正文并在越界路径上拒绝访问', async () => {
    const outcome = await executor.execute({
      id: 'c2',
      name: 'read_file',
      arguments: '{"path":"notes.md"}'
    })
    expect(outcome.content).toContain('报价规则：按重量计算')

    const blocked = await executor.execute({
      id: 'c3',
      name: 'read_file',
      arguments: '{"path":"../outside.txt"}'
    })
    expect(blocked.content).toContain('不在文件工作目录内')
  })

  test('search_file_content 返回文件、行号与预览', async () => {
    const outcome = await executor.execute({
      id: 'c4',
      name: 'search_file_content',
      arguments: '{"query":"报价","file_extension":"md"}'
    })
    expect(outcome.content).toContain('notes.md:2')
    expect(outcome.content).toContain('报价规则')
  })

  test('未知工具返回提示而不是抛错', async () => {
    const outcome = await executor.execute({
      id: 'c5',
      name: 'unknown_tool',
      arguments: '{}'
    })
    expect(outcome.content).toContain('未知工具')
  })

  test('业务工具：创建 / 列表 / 详情 / 工作区入口', async () => {
    const created = await executor.execute({
      id: 'b1',
      name: 'create_inquiry',
      arguments: '{"raw_request":"304 不锈钢法兰 DN50 100 件"}'
    })
    expect(created.content).toContain('#7')
    expect(created.cardTitle).toBe('询价任务已创建')

    const listed = await executor.execute({
      id: 'b2',
      name: 'list_inquiries',
      arguments: '{}'
    })
    expect(listed.content).toContain('还没有询价任务')

    const detail = await executor.execute({
      id: 'b3',
      name: 'get_inquiry',
      arguments: '{"id":3}'
    })
    expect(detail.content).toContain('DRAFT')
    expect(detail.content).toContain('需要 2.0mm 铝板')

    const missing = await executor.execute({
      id: 'b4',
      name: 'get_inquiry',
      arguments: '{"id":999}'
    })
    expect(missing.content).toContain('没有找到')

    const workbench = await executor.execute({
      id: 'b5',
      name: 'open_workbench',
      arguments: '{}'
    })
    expect(workbench.actionRoute).toBe('workspace:open')
  })
})

describe('QuoteToolExecutor 联网搜索', () => {
  test('web_search 格式化标题、链接与摘要', async () => {
    const executor = new QuoteToolExecutor({
      api: fakeApi,
      fileTools: new LocalFileTools({ root: os.tmpdir() }),
      webSearch: new FakeWebSearch()
    })
    const outcome = await executor.execute({
      id: 'w1',
      name: 'web_search',
      arguments: '{"query":"铝板价格","max_results":3}'
    })
    expect(outcome.content).toContain('示例结果')
    expect(outcome.content).toContain('https://example.com/quote')
    expect(outcome.content).toContain('铝板价格')
  })
})

describe('parseBingResults', () => {
  test('从结果页 HTML 提取标题、链接与摘要', () => {
    const html = `
<li class="b_algo"><h2><a href="https://example.com/a">结果一</a></h2>
<p>摘要一</p></li>
<li class="b_algo"><h2><a href="https://example.com/b">结果二</a></h2>
<p>摘要二</p></li>
`
    const results = parseBingResults(html, { maxResults: 5 })
    expect(results).toHaveLength(2)
    expect(results[0]!.title).toBe('结果一')
    expect(results[0]!.url).toBe('https://example.com/a')
    expect(results[0]!.snippet).toBe('摘要一')
  })

  test('遵守 maxResults 上限', () => {
    const html = `
<li class="b_algo"><h2><a href="https://example.com/a">结果一</a></h2></li>
<li class="b_algo"><h2><a href="https://example.com/b">结果二</a></h2></li>
`
    expect(parseBingResults(html, { maxResults: 1 })).toHaveLength(1)
  })
})
