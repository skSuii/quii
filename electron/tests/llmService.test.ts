import fs from 'node:fs'
import http from 'node:http'
import type { AddressInfo } from 'node:net'
import os from 'node:os'
import path from 'node:path'
import { afterEach, beforeEach, describe, expect, test } from 'vitest'
import type { LlmChatEvent, LlmChatEventEnvelope } from '@shared/llm'
import { LlmConfig } from '@shared/llm'
import { QuoteBackend } from '@main/backend/backend'
import { LlmService } from '@main/managers/llmService'
import { migrationSql } from './helpers/fixtures'

function sse(payload: Record<string, unknown>): string {
  return `data: ${JSON.stringify(payload)}\n`
}

describe('LlmService（main 进程对话服务）', () => {
  let baseDir: string
  let backend: QuoteBackend
  let server: http.Server
  let baseUrl: string
  let requestCount: number
  let requestBodies: string[]

  beforeEach(async () => {
    baseDir = fs.mkdtempSync(path.join(os.tmpdir(), 'quote_llm_service_'))
    backend = await QuoteBackend.open({ baseDir, migrationSql: migrationSql() })
    requestCount = 0
    requestBodies = []

    server = http.createServer((request, response) => {
      const chunks: Buffer[] = []
      request.on('data', (chunk: Buffer) => chunks.push(chunk))
      request.on('end', () => {
        requestCount++
        requestBodies.push(Buffer.concat(chunks).toString('utf8'))
        response.setHeader('content-type', 'text/event-stream')
        if (requestCount === 1) {
          // 第一轮：模型要求调用 list_inquiries。
          response.write(
            sse({
              choices: [
                {
                  delta: {
                    tool_calls: [
                      {
                        index: 0,
                        id: 'call_1',
                        function: { name: 'list_inquiries', arguments: '{}' }
                      }
                    ]
                  }
                }
              ]
            })
          )
          response.write(
            sse({ choices: [{ delta: {}, finish_reason: 'tool_calls' }] })
          )
        } else {
          // 第二轮：拿到工具结果后给出最终回答。
          response.write(
            sse({ choices: [{ delta: { content: '好的，目前没有任务。' } }] })
          )
          response.write(
            sse({ choices: [{ delta: {}, finish_reason: 'stop' }] })
          )
        }
        response.write('data: [DONE]\n')
        response.end()
      })
    })
    await new Promise<void>((resolve) => server.listen(0, '127.0.0.1', resolve))
    baseUrl = `http://127.0.0.1:${(server.address() as AddressInfo).port}`
  })

  afterEach(async () => {
    backend.close()
    await new Promise<void>((resolve) => server.close(() => resolve()))
    fs.rmSync(baseDir, { recursive: true, force: true })
  })

  test('流式对话执行工具并回填结果', async () => {
    const events: LlmChatEvent[] = []
    let finished: () => void = () => undefined
    const done = new Promise<void>((resolve) => {
      finished = resolve
    })
    const service = new LlmService(backend, (envelope: LlmChatEventEnvelope) => {
      if (envelope.requestId !== 'req-1') return
      events.push(envelope.event)
      if (envelope.event.type === 'finished') finished()
    })

    service.start('req-1', {
      config: new LlmConfig({
        baseUrl: `${baseUrl}/v1`,
        model: 'demo-model'
      }).toJSON(),
      conversation: [{ role: 'user', content: '列出最近的任务' }]
    })

    await done

    const toolFinished = events.find((event) => event.type === 'tool-finished')
    expect(toolFinished).toBeDefined()
    if (toolFinished?.type === 'tool-finished') {
      expect(toolFinished.outcome.content).toContain('还没有询价任务')
    }
    const text = events
      .filter((event) => event.type === 'text')
      .map((event) => (event.type === 'text' ? event.text : ''))
      .join('')
    expect(text).toContain('好的，目前没有任务。')

    // 第二次请求应带上工具结果，模型才能接着回答。
    expect(requestCount).toBe(2)
    expect(requestBodies[1]).toContain('还没有询价任务')
  })

  test('测试连接会真实发起一次请求', async () => {
    const service = new LlmService(backend, () => undefined)
    const result = await service.test(
      new LlmConfig({ baseUrl: `${baseUrl}/v1`, model: 'demo-model' }).toJSON()
    )
    expect(result.ok).toBe(true)
    expect(result.message).toContain('连接成功')
  })
})
