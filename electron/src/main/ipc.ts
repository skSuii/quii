/**
 * IPC 注册：把 renderer 的调用转成后端 / 对话 / 存储 / 局域网操作。
 *
 * 所有业务通道统一返回 ApiResult，错误不会以异常形式跨进程丢失字段。
 */

import fs from 'node:fs'
import path from 'node:path'
import {
  dialog,
  ipcMain,
  nativeTheme,
  type BrowserWindow,
  type OpenDialogOptions
} from 'electron'
import { IpcChannels, type ApiResult } from '@shared/ipc'
import type {
  ApiErrorPayload,
  BootstrapResult,
  ConfigInfo,
  HealthResult,
  InquiryDetail,
  InquirySummary,
  LanAccessState,
  TaskRunInfo
} from '@shared/models'
import type {
  ChatStartPayload,
  LlmChatEventEnvelope,
  LlmConfigShape,
  LlmMessage,
  LlmTestResult
} from '@shared/llm'
import type { ChatConversation, ChatAttachment } from '@shared/chat'
import type { BackendHost } from './backendHost'
import type { FileStorageBackend } from './managers/persistence'
import { AppError } from './backend/errors'
import { exportConversationMarkdown } from './managers/conversationExporter'

function errorPayload(error: unknown): ApiErrorPayload {
  if (error instanceof AppError) return error.toPayload()
  return {
    code: 'INTERNAL_ERROR',
    message: error instanceof Error ? error.message : String(error),
    fields: [],
    statusCode: 500
  }
}

/** 注册一个通道，把异常转换成结构化错误。 */
function handle<T>(
  channel: string,
  action: (...args: unknown[]) => Promise<T> | T
): void {
  ipcMain.handle(
    channel,
    async (_event, ...args: unknown[]): Promise<ApiResult<T>> => {
      try {
        return { ok: true, value: await action(...args) }
      } catch (error) {
        return { ok: false, error: errorPayload(error) }
      }
    }
  )
}

export function registerIpc(options: {
  host: BackendHost
  storage: FileStorageBackend
  getWindow: () => BrowserWindow | null
}): void {
  const { host, storage, getWindow } = options

  // ---- 应用与后端 ----

  handle(IpcChannels.bootstrap, async () => {
    const backend = await host.ensure()
    return backend.bootstrap() as unknown as BootstrapResult
  })
  handle(IpcChannels.health, async () => {
    const backend = await host.ensure()
    return backend.health() as unknown as HealthResult
  })
  handle(IpcChannels.configInfo, async () => {
    const backend = await host.ensure()
    return backend.configInfo() as unknown as ConfigInfo
  })

  // ---- 询价 ----

  handle(IpcChannels.inquiryList, async (rawOptions) => {
    const backend = await host.ensure()
    const input =
      rawOptions !== null && typeof rawOptions === 'object'
        ? (rawOptions as { limit?: number })
        : {}
    const data = backend.listInquiries({ limit: input.limit ?? 20 })
    const items = Array.isArray(data.items) ? data.items : []
    return items as unknown as InquirySummary[]
  })
  handle(IpcChannels.inquiryCreate, async (rawInput) => {
    const backend = await host.ensure()
    const data = backend.createInquiry(
      rawInput as {
        customerId?: number | null
        sourceChannel: string
        ownerId?: number | null
        rawRequest?: string | null
        sourceTag?: string | null
      }
    )
    return Number(data.id ?? 0)
  })
  handle(IpcChannels.inquiryGet, async (rawId) => {
    const backend = await host.ensure()
    return backend.getInquiry(Number(rawId)) as unknown as InquiryDetail | null
  })
  handle(IpcChannels.inquiryAnalyze, async (rawId) => {
    const backend = await host.ensure()
    const id = Number(rawId)
    const data = backend.analyze(id)
    return {
      id: Number(data.taskRunId ?? 0),
      traceId: String(data.traceId ?? ''),
      kind: 'analyze',
      state: 'queued',
      inquiryId: id,
      attempts: 0,
      errorCode: null,
      candidateJson: null,
      createdAt: ''
    } satisfies TaskRunInfo
  })
  handle(IpcChannels.taskRunGet, async (rawId) => {
    const backend = await host.ensure()
    return backend.taskRun(Number(rawId)) as unknown as TaskRunInfo
  })

  // ---- 大模型对话 ----

  handle(IpcChannels.llmChatStart, async (rawRequestId, rawPayload) => {
    await host.ensure()
    host.llm.start(String(rawRequestId), rawPayload as ChatStartPayload)
  })
  handle(IpcChannels.llmChatStop, async (rawId) => {
    host.llm.stop(String(rawId))
  })
  handle(IpcChannels.llmTest, async (rawConfig) => {
    await host.ensure()
    return host.llm.test(rawConfig as LlmConfigShape) as Promise<LlmTestResult>
  })
  handle(IpcChannels.llmTitle, async (rawConfig, rawConversation) => {
    await host.ensure()
    return host.llm.generateTitle(
      rawConfig as LlmConfigShape,
      rawConversation as LlmMessage[]
    )
  })

  // ---- 本机偏好存储 ----

  handle(IpcChannels.prefsGet, (key) => storage.read(String(key)))
  handle(IpcChannels.prefsSet, async (key, value) => {
    await storage.write(String(key), String(value))
  })
  handle(IpcChannels.prefsRemove, async (key) => {
    await storage.remove(String(key))
  })
  handle(IpcChannels.prefsClear, async () => {
    await storage.clear()
  })

  // ---- 本机文件 ----

  handle(IpcChannels.filesPickAttachments, async () => {
    const dialogOptions: OpenDialogOptions = {
      title: '添加附件',
      properties: ['openFile', 'multiSelections'],
      filters: [
        {
          name: '图片文件',
          extensions: ['png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp']
        },
        { name: 'PDF 文件', extensions: ['pdf'] },
        {
          name: '文档文件',
          extensions: ['doc', 'docx', 'xls', 'xlsx', 'csv', 'txt']
        },
        { name: '所有文件', extensions: ['*'] }
      ]
    }
    const window = getWindow()
    const result =
      window === null
        ? await dialog.showOpenDialog(dialogOptions)
        : await dialog.showOpenDialog(window, dialogOptions)
    if (result.canceled) return [] as ChatAttachment[]
    return toAttachments(result.filePaths)
  })
  handle(IpcChannels.filesResolveAttachments, (rawPaths) => {
    return toAttachments(
      Array.isArray(rawPaths) ? rawPaths.map((item) => String(item)) : []
    )
  })
  handle(IpcChannels.filesReadImage, (rawPath) => {
    const filePath = String(rawPath)
    const mimeByExtension: Record<string, string> = {
      '.png': 'image/png',
      '.jpg': 'image/jpeg',
      '.jpeg': 'image/jpeg',
      '.webp': 'image/webp',
      '.gif': 'image/gif',
      '.bmp': 'image/bmp'
    }
    const mime = mimeByExtension[path.extname(filePath).toLowerCase()]
    if (mime === undefined) return null
    try {
      const stat = fs.statSync(filePath)
      if (!stat.isFile() || stat.size > 20 * 1024 * 1024) return null
      return `data:${mime};base64,${fs.readFileSync(filePath).toString('base64')}`
    } catch {
      return null
    }
  })

  // ---- 局域网 ----

  handle(IpcChannels.lanStart, async () => {
    await host.ensure()
    return host.lan.start() as Promise<LanAccessState>
  })
  handle(IpcChannels.lanStop, async () => {
    await host.ensure()
    return host.lan.stop() as Promise<LanAccessState>
  })
  handle(IpcChannels.lanState, async () => {
    await host.ensure()
    return host.lan.state
  })

  // ---- 原生窗口 ----

  handle(IpcChannels.windowSetTitle, (title) => {
    getWindow()?.setTitle(String(title))
  })
  handle(IpcChannels.windowSetTheme, (mode) => {
    nativeTheme.themeSource =
      mode === 'dark' || mode === 'light' ? mode : 'system'
  })

  // ---- 会话导出 ----

  handle(IpcChannels.conversationExport, (rawConversation) => {
    return exportConversationMarkdown(rawConversation as ChatConversation)
  })
}

/** 把文件路径转成附件元数据；不存在或不是普通文件时跳过。 */
function toAttachments(paths: string[]): ChatAttachment[] {
  const attachments: ChatAttachment[] = []
  for (const filePath of paths) {
    try {
      const stat = fs.statSync(filePath)
      if (!stat.isFile()) continue
      attachments.push({
        name: path.basename(filePath),
        path: filePath,
        size: stat.size
      })
    } catch {
      // 文件已被移动 / 删除：跳过。
    }
  }
  return attachments
}

/** 供 main 转发 LLM 流式事件时复用。 */
export type LlmEventSender = (event: LlmChatEventEnvelope) => void
