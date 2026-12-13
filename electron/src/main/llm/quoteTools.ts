import type { LlmTool, LlmToolCall, ToolOutcome } from '@shared/llm'
import { toolArgumentsMap } from '@shared/llm'
import { AppRoutes } from '@shared/routes'
import { LocalFileTools, LocalToolException } from './localFiles'
import { WebSearchService, WebSearchException } from './webSearch'

/** 工具执行器依赖的业务接口（main 进程里由 QuoteBackend 适配）。 */
export interface InquiryToolApi {
  createInquiry(input: {
    sourceChannel: string
    rawRequest: string
    sourceTag: string
  }): Promise<number>
  listInquiries(options: { limit: number }): Promise<
    Array<{
      id: number
      status: string
      sourceChannel: string
      startedAt: string
    }>
  >
  getInquiry(id: number): Promise<{
    id: number
    status: string
    sourceChannel: string
    sourceTag: string
    rawRequest: string | null
  } | null>
}

/**
 * 对话助手可用的业务工具。
 *
 * 工具只做「读取 / 创建询价任务」这类业务动作，金额计算、审核、导出等
 * 高风险操作不开放给模型，仍须人工在工作台完成。
 */
export const quoteAgentTools: LlmTool[] = [
  {
    name: 'create_inquiry',
    description:
      '创建一个询价任务并放入对话内工作区。只有用户需求已包含明确的物料、规格和数量时才调用；信息不足时先向用户追问，不要凭空编造。',
    parameters: {
      type: 'object',
      properties: {
        raw_request: {
          type: 'string',
          description: '整理后的原始询价需求：物料、规格、数量、交期等已知信息。'
        }
      },
      required: ['raw_request']
    }
  },
  {
    name: 'list_inquiries',
    description:
      '列出最近的询价任务，用于回答「我有哪些任务」「刚才的任务进度」等问题。',
    parameters: {
      type: 'object',
      properties: {
        limit: {
          type: 'integer',
          description: '返回条数，1~50，默认 10。',
          minimum: 1,
          maximum: 50
        }
      }
    }
  },
  {
    name: 'get_inquiry',
    description: '按任务编号查看单个询价任务的详情（状态、来源、原始需求等）。',
    parameters: {
      type: 'object',
      properties: {
        id: {
          type: 'integer',
          description: '询价任务编号。'
        }
      },
      required: ['id']
    }
  },
  {
    name: 'open_workbench',
    description:
      '在对话里展示「打开工作区」的入口，让用户查看当前询价任务与运行结果。',
    parameters: { type: 'object', properties: {} }
  },
  {
    name: 'search_files',
    description:
      '在「文件工作目录」内按文件名搜索文件（支持 * / ? 通配符，不区分大小写）。',
    parameters: {
      type: 'object',
      properties: {
        query: {
          type: 'string',
          description: '文件名关键词或通配符，例如 *.dart、报价。'
        },
        directory: {
          type: 'string',
          description: '要搜索的子目录（相对工作目录）；省略时从工作目录根开始。'
        },
        max_results: {
          type: 'integer',
          description: '最多返回条数，1~50，默认 20。',
          minimum: 1,
          maximum: 50
        }
      },
      required: ['query']
    }
  },
  {
    name: 'read_file',
    description: '读取「文件工作目录」内文本文件的内容（过长时自动截断）。',
    parameters: {
      type: 'object',
      properties: {
        path: {
          type: 'string',
          description: '文件路径：相对工作目录，或工作目录内的绝对路径。'
        },
        max_chars: {
          type: 'integer',
          description: '最多返回的字符数，1~30000，默认 12000。',
          minimum: 1,
          maximum: 30000
        }
      },
      required: ['path']
    }
  },
  {
    name: 'search_file_content',
    description:
      '在「文件工作目录」内的文件内容中搜索文本（不区分大小写），返回文件、行号与预览。',
    parameters: {
      type: 'object',
      properties: {
        query: {
          type: 'string',
          description: '要搜索的文本。'
        },
        directory: {
          type: 'string',
          description: '要搜索的子目录（相对工作目录）；省略时从工作目录根开始。'
        },
        file_extension: {
          type: 'string',
          description: '只搜索该扩展名的文件，例如 dart、md（可省略）。'
        },
        max_results: {
          type: 'integer',
          description: '最多返回条数，1~50，默认 10。',
          minimum: 1,
          maximum: 50
        }
      },
      required: ['query']
    }
  },
  {
    name: 'web_search',
    description: '联网搜索最新的公开信息（新闻、文档、价格等）。回答时请注明来源链接。',
    parameters: {
      type: 'object',
      properties: {
        query: {
          type: 'string',
          description: '搜索关键词。'
        },
        max_results: {
          type: 'integer',
          description: '最多返回条数，1~10，默认 5。',
          minimum: 1,
          maximum: 10
        }
      },
      required: ['query']
    }
  }
]

/**
 * 工具执行器：桥接业务后端 / 本地文件 / 联网搜索，把模型参数变成真实动作。
 *
 * 文件工具只在 fileRoot（或注入的 LocalFileTools）范围内工作。
 */
export class QuoteToolExecutor {
  private readonly fileTools: LocalFileTools
  private readonly webSearch: WebSearchService
  private readonly api: InquiryToolApi

  constructor(options: {
    api: InquiryToolApi
    fileRoot?: string
    fileTools?: LocalFileTools
    webSearch?: WebSearchService
  }) {
    this.api = options.api
    this.fileTools =
      options.fileTools ?? new LocalFileTools({ root: options.fileRoot ?? '' })
    this.webSearch = options.webSearch ?? new WebSearchService()
  }

  async execute(call: LlmToolCall): Promise<ToolOutcome> {
    const args = toolArgumentsMap(call)
    switch (call.name) {
      case 'create_inquiry':
        return this.createInquiry(args)
      case 'list_inquiries':
        return this.listInquiries(args)
      case 'get_inquiry':
        return this.getInquiry(args)
      case 'open_workbench':
        return {
          content: '已向用户展示工作区入口。',
          cardTitle: '打开工作区',
          cardDetail: '查看当前询价任务与运行结果',
          actionRoute: AppRoutes.workspaceAction,
          actionLabel: '前往工作区'
        }
      case 'search_files':
        return this.searchFiles(args)
      case 'read_file':
        return this.readFile(args)
      case 'search_file_content':
        return this.searchFileContent(args)
      case 'web_search':
        return this.webSearchTool(args)
      default:
        return { content: `未知工具：${call.name}` }
    }
  }

  private async createInquiry(args: Record<string, unknown>): Promise<ToolOutcome> {
    const raw = args.raw_request ?? args.rawRequest
    const rawRequest = typeof raw === 'string' ? raw.trim() : ''
    if (rawRequest.length === 0) {
      return { content: '缺少参数 raw_request，任务未创建。' }
    }
    const id = await this.api.createInquiry({
      sourceChannel: 'chat_export',
      rawRequest,
      sourceTag: 'open'
    })
    return {
      content: `已创建询价任务 #${id}，状态为待分析。`,
      cardTitle: '询价任务已创建',
      cardDetail: `任务编号 #${id} · 来自对话`,
      actionRoute: AppRoutes.workspaceAction,
      actionLabel: '前往工作区'
    }
  }

  private async listInquiries(args: Record<string, unknown>): Promise<ToolOutcome> {
    const limit = intArg(args, 'limit', 10, 1, 50)
    const items = await this.api.listInquiries({ limit })
    if (items.length === 0) {
      return { content: '当前还没有询价任务。' }
    }
    const lines = items.map(
      (item) =>
        `#${item.id} · 状态 ${item.status} · 渠道 ${item.sourceChannel} · 创建于 ${item.startedAt}`
    )
    return {
      content: `最近的询价任务（共 ${items.length} 条）：\n${lines.join('\n')}`
    }
  }

  private async getInquiry(args: Record<string, unknown>): Promise<ToolOutcome> {
    const rawId = args.id
    const id =
      typeof rawId === 'number'
        ? Math.trunc(rawId)
        : Number.parseInt(rawId == null ? '' : String(rawId), 10)
    if (Number.isNaN(id)) {
      return { content: '缺少有效的任务编号 id。' }
    }
    const detail = await this.api.getInquiry(id)
    if (detail === null) {
      return { content: `没有找到编号为 #${id} 的询价任务。` }
    }
    const raw = detail.rawRequest?.trim()
    return {
      content:
        `任务 #${detail.id}：状态 ${detail.status}，来源 ${detail.sourceChannel}，数据分级 ${detail.sourceTag}。\n` +
        `原始需求：${raw != null && raw.length > 0 ? raw : '（未填写）'}`
    }
  }

  private async searchFiles(args: Record<string, unknown>): Promise<ToolOutcome> {
    const query = stringArg(args, 'query')
    if (query === null) {
      return { content: '缺少参数 query，未执行文件搜索。' }
    }
    try {
      const results = await this.fileTools.searchFiles({
        query,
        directory: stringArg(args, 'directory'),
        maxResults: intArg(args, 'max_results', 20, 1, 50)
      })
      if (results.length === 0) {
        return {
          content: `在 ${this.fileTools.root} 下没有找到匹配「${query}」的文件。`
        }
      }
      return {
        content:
          `文件工作目录：${this.fileTools.root}\n` +
          `匹配「${query}」的文件（${results.length} 个）：\n` +
          results.map((item) => `- ${item}`).join('\n')
      }
    } catch (error) {
      if (error instanceof LocalToolException) {
        return { content: `文件搜索失败：${error.message}` }
      }
      throw error
    }
  }

  private async readFile(args: Record<string, unknown>): Promise<ToolOutcome> {
    const target = stringArg(args, 'path')
    if (target === null) {
      return { content: '缺少参数 path，未读取文件。' }
    }
    try {
      const result = await this.fileTools.readFile(target, {
        maxChars: intArg(args, 'max_chars', 12000, 1, 30000)
      })
      const summary =
        `文件：${target}（共 ${result.totalChars} 字符` +
        `${result.truncated ? '，已截断' : ''}）`
      return { content: `${summary}\n\n${result.text}` }
    } catch (error) {
      if (error instanceof LocalToolException) {
        return { content: `读取文件失败：${error.message}` }
      }
      throw error
    }
  }

  private async searchFileContent(
    args: Record<string, unknown>
  ): Promise<ToolOutcome> {
    const query = stringArg(args, 'query')
    if (query === null) {
      return { content: '缺少参数 query，未执行内容检索。' }
    }
    try {
      const matches = await this.fileTools.searchContent({
        query,
        directory: stringArg(args, 'directory'),
        fileExtension: stringArg(args, 'file_extension'),
        maxResults: intArg(args, 'max_results', 10, 1, 50)
      })
      if (matches.length === 0) {
        return { content: `在文件内容中没有找到「${query}」。` }
      }
      const lines = matches.map(
        (match) => `${match.path}:${match.line}: ${match.preview}`
      )
      return {
        content: `内容检索「${query}」命中 ${matches.length} 处：\n${lines.join('\n')}`
      }
    } catch (error) {
      if (error instanceof LocalToolException) {
        return { content: `内容检索失败：${error.message}` }
      }
      throw error
    }
  }

  private async webSearchTool(args: Record<string, unknown>): Promise<ToolOutcome> {
    const query = stringArg(args, 'query')
    if (query === null) {
      return { content: '缺少参数 query，未执行联网搜索。' }
    }
    try {
      const results = await this.webSearch.search(query, {
        maxResults: intArg(args, 'max_results', 5, 1, 10)
      })
      if (results.length === 0) {
        return { content: `联网搜索「${query}」没有返回结果。` }
      }
      const lines = results.map(
        (item, index) =>
          `${index + 1}. ${item.title}\n   ${item.url}\n   ${item.snippet}`
      )
      return {
        content: `联网搜索「${query}」的结果：\n${lines.join('\n')}`
      }
    } catch (error) {
      if (error instanceof WebSearchException) {
        return { content: `联网搜索失败：${error.message}` }
      }
      throw error
    }
  }
}

function stringArg(args: Record<string, unknown>, key: string): string | null {
  const raw = args[key]
  if (typeof raw !== 'string') return null
  const trimmed = raw.trim()
  return trimmed.length === 0 ? null : trimmed
}

function intArg(
  args: Record<string, unknown>,
  key: string,
  fallback: number,
  min: number,
  max: number
): number {
  const raw = args[key]
  const value =
    typeof raw === 'number'
      ? Math.trunc(raw)
      : Number.parseInt(raw == null ? '' : String(raw), 10)
  const resolved = Number.isNaN(value) ? fallback : value
  return Math.min(max, Math.max(min, resolved))
}
