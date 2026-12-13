/** 测试用 preload bridge 假实现：默认全部成功，可覆盖单个方法。 */

import type { ApiResult, QuoteBridge } from '@shared/ipc'
import type { TaskRunInfo } from '@shared/models'

function ok<T>(value: T): Promise<ApiResult<T>> {
  return Promise.resolve({ ok: true, value })
}

export const sampleTaskRun: TaskRunInfo = {
  id: 1,
  traceId: 'run_20261213_0001',
  kind: 'analyze',
  state: 'queued',
  inquiryId: 1,
  attempts: 0,
  errorCode: null,
  candidateJson: null,
  createdAt: '2026-12-13T00:00:00.000Z'
}

export function installBridge(
  overrides: Partial<QuoteBridge> = {}
): QuoteBridge {
  const bridge: QuoteBridge = {
    bootstrap: () =>
      ok({
        appVersion: '0.1.0',
        schemaVersion: 4,
        databasePath: 'data/pricepair.db',
        loadedFromDefault: true,
        migrationsApplied: 0,
        traceId: 'http_20261213_0000'
      }),
    health: () =>
      ok({
        ok: true,
        appVersion: '0.1.0',
        schemaVersion: 4,
        traceId: 'http_20261213_0001'
      }),
    configInfo: () =>
      ok({
        host: '127.0.0.1',
        port: 8443,
        databasePath: 'data/pricepair.db',
        attachmentsDir: 'data/attachments',
        workerThreads: 4,
        modelEnabled: true,
        loadedFromDefault: true
      }),
    listInquiries: () => ok([]),
    createInquiry: () => ok(1),
    getInquiry: () => ok(null),
    analyzeInquiry: () => ok(sampleTaskRun),
    getTaskRun: () => ok(sampleTaskRun),
    llmChat: () => ok(undefined),
    llmStop: () => ok(undefined),
    onLlmEvent: () => () => undefined,
    llmTest: () => ok({ ok: true, message: '连接成功，可以开始对话了' }),
    llmGenerateTitle: () => ok(null),
    prefsGet: () => ok(null),
    prefsSet: () => ok(undefined),
    prefsRemove: () => ok(undefined),
    prefsClear: () => ok(undefined),
    pickAttachments: () => ok([]),
    resolveAttachments: () => ok([]),
    readImageDataUrl: () => ok(null),
    lanStart: () => ok({ running: false, urls: [] }),
    lanStop: () => ok({ running: false, urls: [] }),
    lanState: () => ok({ running: false, urls: [] }),
    windowSetTitle: () => ok(undefined),
    windowSetTheme: () => ok(undefined),
    exportConversation: () => ok('C:/Users/test/Documents/Quote/会话.md')
  }
  window.quoteBridge = { ...bridge, ...overrides }
  return window.quoteBridge
}
