import http from 'node:http'
import type { AddressInfo } from 'node:net'
import { describe, expect, test } from 'vitest'
import type { LlmMessage, ToolOutcome } from '@shared/llm'
import {
  llmProviderPresets,
  LlmConfig,
  toolArgumentsMap
} from '@shared/llm'
import {
  LlmException,
  type LlmClient,
  type LlmStreamEvent,
  type LlmStreamOptions
} from '@main/llm/llmClient'
import { OpenAiCompatibleClient, OpenAiSseParser } from '@main/llm/openaiClient'
import {
  AnthropicClient,
  AnthropicSseParser,
  anthropicDefaultMaxTokens,
  buildAnthropicRequestBody
} from '@main/llm/anthropicClient'
import {
  GeminiClient,
  GeminiSseParser,
  buildGeminiRequestBody
} from '@main/llm/geminiClient'
import { createLlmClient } from '@main/llm/llmClientFactory'
import { ChatAgent, type ChatAgentEvent } from '@main/llm/chatAgent'
import { quoteAgentTools } from '@main/llm/quoteTools'
import { estimateMessagesTokens, estimateTokens } from '@main/llm/tokenEstimator'
import { generateChatTitle } from '@main/llm/chatTitleGenerator'

/** 构造一行 SSE data 事件。 */
function sse(payload: Record<string, unknown>): string {
  return `data: ${JSON.stringify(payload)}\n`
}

/** 按预设脚本依次返回事件的假客户端，用于验证工具调用循环。 */
class ScriptedClient implements LlmClient {
  readonly responses: LlmStreamEvent[][]
  readonly requests: LlmMessage[][] = []

  constructor(responses: LlmStreamEvent[][]) {
    this.responses = responses
  }

  async *streamChat(options: LlmStreamOptions): AsyncGenerator<LlmStreamEvent> {
    this.requests.push([...options.messages])
    const index = this.requests.length - 1
    for (const event of this.responses[index] ?? []) yield event
  }
}

async function collect(
  stream: AsyncGenerator<LlmStreamEvent>
): Promise<LlmStreamEvent[]> {
  const events: LlmStreamEvent[] = []
  for await (const event of stream) events.push(event)
  return events
}

/** 起一个本地 HTTP 服务，处理一次请求后由调用方关闭。 */
async function withServer(
  handler: (
    request: http.IncomingMessage,
    response: http.ServerResponse,
    body: string
  ) => void,
  run: (baseUrl: string) => Promise<void>
): Promise<void> {
  const server = http.createServer((request, response) => {
    const chunks: Buffer[] = []
    request.on('data', (chunk: Buffer) => chunks.push(chunk))
    request.on('end', () =>
      handler(request, response, Buffer.concat(chunks).toString('utf8'))
    )
  })
  await new Promise<void>((resolve) => server.listen(0, '127.0.0.1', resolve))
  const port = (server.address() as AddressInfo).port
  try {
    await run(`http://127.0.0.1:${port}`)
  } finally {
    await new Promise<void>((resolve) => server.close(() => resolve()))
  }
}

describe('LlmConfig', () => {
  test('JSON 往返保留配置', () => {
    const config = new LlmConfig({
      providerId: 'deepseek',
      baseUrl: 'https://api.deepseek.com/v1',
      apiKey: 'sk-test',
      model: 'deepseek-chat',
      temperature: 0.3,
      fileRoot: 'D:\\报价资料',
      protocol: 'openAiCompatible',
      reasoningEffort: 'high'
    })

    const restored = LlmConfig.fromJSON(config.toJSON())

    expect(restored.providerId).toBe('deepseek')
    expect(restored.baseUrl).toBe('https://api.deepseek.com/v1')
    expect(restored.apiKey).toBe('sk-test')
    expect(restored.model).toBe('deepseek-chat')
    expect(restored.temperature).toBe(0.3)
    expect(restored.fileRoot).toBe('D:\\报价资料')
    expect(restored.protocol).toBe('openAiCompatible')
    expect(restored.reasoningEffort).toBe('high')
  })

  test('思考强度按模型能力决定，旧配置默认中', () => {
    const legacy = LlmConfig.fromJSON({ model: 'deepseek-chat' })
    expect(legacy.reasoningEffort).toBe('medium')

    const mimo = new LlmConfig({ model: 'mimo-v2.6-pro' })
    expect(mimo.sendsReasoningEffort).toBe(true)

    const plain = new LlmConfig({ model: 'deepseek-chat' })
    expect(plain.sendsReasoningEffort).toBe(false)

    const off = new LlmConfig({
      model: 'mimo-v2.6-pro',
      reasoningEffort: 'off'
    })
    expect(off.sendsReasoningEffort).toBe(false)
  })

  test('旧配置缺协议字段时按服务商预设推断', () => {
    const anthropic = LlmConfig.fromJSON({
      providerId: 'anthropic',
      baseUrl: 'https://api.anthropic.com',
      model: 'claude-sonnet-5-5'
    })
    expect(anthropic.protocol).toBe('anthropic')

    const custom = LlmConfig.fromJSON({
      baseUrl: 'https://generativelanguage.googleapis.com/v1beta',
      model: 'gemini-3.8-flash'
    })
    expect(custom.protocol).toBe('gemini')

    const plain = LlmConfig.fromJSON({ baseUrl: 'https://api.deepseek.com/v1' })
    expect(plain.protocol).toBe('openAiCompatible')
  })

  test('endpointUrl 去掉末尾斜杠并补全路径', () => {
    expect(
      new LlmConfig({ baseUrl: 'https://api.deepseek.com/v1/' }).endpointUrl
    ).toBe('https://api.deepseek.com/v1/chat/completions')
    expect(
      new LlmConfig({ baseUrl: 'https://example.com/v1/chat/completions' })
        .endpointUrl
    ).toBe('https://example.com/v1/chat/completions')
    expect(new LlmConfig().endpointUrl).toBe('')
  })

  test('Anthropic 与 Gemini 的请求地址', () => {
    expect(
      new LlmConfig({ baseUrl: 'https://api.anthropic.com' })
        .anthropicMessagesUrl
    ).toBe('https://api.anthropic.com/v1/messages')
    expect(
      new LlmConfig({ baseUrl: 'https://api.anthropic.com/v1/' })
        .anthropicMessagesUrl
    ).toBe('https://api.anthropic.com/v1/messages')
    expect(
      new LlmConfig({
        baseUrl: 'https://generativelanguage.googleapis.com/v1beta',
        model: 'gemini-3.8-flash'
      }).geminiStreamUrl
    ).toBe(
      'https://generativelanguage.googleapis.com/v1beta/models/' +
        'gemini-3.8-flash:streamGenerateContent?alt=sse'
    )
    // 允许带 models/ 前缀，也允许直接粘贴完整地址。
    expect(
      new LlmConfig({
        baseUrl: 'https://generativelanguage.googleapis.com/v1beta',
        model: 'models/gemini-3.8-flash'
      }).geminiStreamUrl
    ).toContain('/models/gemini-3.8-flash:streamGenerateContent')
    expect(
      new LlmConfig({
        baseUrl:
          'https://proxy.example.com/v1beta/models/x:streamGenerateContent'
      }).geminiStreamUrl
    ).toBe(
      'https://proxy.example.com/v1beta/models/x:streamGenerateContent?alt=sse'
    )
    expect(
      new LlmConfig({ baseUrl: 'https://x/v1beta', model: '' }).geminiStreamUrl
    ).toBe('')
  })

  test('isConfigured 只要求地址与模型（本机模型可不填 Key）', () => {
    expect(new LlmConfig().isConfigured).toBe(false)
    expect(
      new LlmConfig({ baseUrl: 'http://127.0.0.1:11434/v1', model: 'qwen' })
        .isConfigured
    ).toBe(true)
  })

  test('讯飞星辰预设指向 MaaS 地址并默认 spark-x2.6-4b', () => {
    const preset = llmProviderPresets.find((item) => item.id === 'xfyun')!
    expect(preset.baseUrl).toBe('https://maas-api.cn-huabei-1.xf-yun.com/v2')
    expect(preset.defaultModel).toBe('spark-x2.6-4b')
    expect(preset.suggestedModels).toContain('spark-x2.6')
    expect(
      new LlmConfig({ providerId: preset.id, baseUrl: preset.baseUrl })
        .endpointUrl
    ).toBe('https://maas-api.cn-huabei-1.xf-yun.com/v2/chat/completions')
  })

  test('讯飞星辰省略采样参数并改用 max_completion_tokens', () => {
    const presetConfig = new LlmConfig({
      providerId: 'xfyun',
      baseUrl: 'https://maas-api.cn-huabei-1.xf-yun.com/v2',
      model: 'spark-x2.6-4b',
      temperature: 0.7
    })
    expect(presetConfig.isXfyunMaas).toBe(true)
    expect(presetConfig.sendsSamplingParams).toBe(false)
    expect(presetConfig.maxTokensField).toBe('max_completion_tokens')

    // 自定义服务商手动填了 MaaS 域名时同样生效。
    const custom = new LlmConfig({
      baseUrl: 'https://maas-api.cn-huabei-1.xf-yun.com/v2'
    })
    expect(custom.isXfyunMaas).toBe(true)

    // 其他服务商保持原样。
    const deepseek = new LlmConfig({ baseUrl: 'https://api.deepseek.com/v1' })
    expect(deepseek.isXfyunMaas).toBe(false)
    expect(deepseek.sendsSamplingParams).toBe(true)
    expect(deepseek.maxTokensField).toBe('max_tokens')
  })

  test('推理模型省略采样参数并改用 max_completion_tokens', () => {
    const reasoning = new LlmConfig({
      baseUrl: 'https://api.openai.com/v1',
      model: 'gpt-6.2-sol'
    })
    expect(reasoning.isReasoningModel).toBe(true)
    expect(reasoning.sendsSamplingParams).toBe(false)
    expect(reasoning.maxTokensField).toBe('max_completion_tokens')

    const oSeries = new LlmConfig({ model: 'o4-mini' })
    expect(oSeries.isReasoningModel).toBe(true)

    const regular = new LlmConfig({ model: 'deepseek-chat' })
    expect(regular.isReasoningModel).toBe(false)
    expect(regular.sendsSamplingParams).toBe(true)
    expect(regular.maxTokensField).toBe('max_tokens')
  })

  test('小米 MiMo 预设使用 api-key 鉴权头', () => {
    const preset = llmProviderPresets.find((item) => item.id === 'mimo')!
    expect(preset.baseUrl).toBe('https://api.xiaomimimo.com/v1')
    expect(preset.authHeaderName).toBe('api-key')
    expect(
      new LlmConfig({ providerId: 'mimo', baseUrl: preset.baseUrl })
        .authHeaderName
    ).toBe('api-key')
    // 自定义服务商手动填了 MiMo 域名时同样生效。
    expect(
      new LlmConfig({ baseUrl: 'https://api.xiaomimimo.com/v1' }).authHeaderName
    ).toBe('api-key')
    expect(
      new LlmConfig({ baseUrl: 'https://api.deepseek.com/v1' }).authHeaderName
    ).toBe('Authorization')
  })

  test('Anthropic 协议不发送 temperature', () => {
    const config = new LlmConfig({
      protocol: 'anthropic',
      model: 'claude-sonnet-5-5'
    })
    expect(config.sendsSamplingParams).toBe(false)
  })

  test('服务商预设 id 唯一，并覆盖三类协议', () => {
    const ids = llmProviderPresets.map((preset) => preset.id)
    expect(new Set(ids).size).toBe(ids.length)
    expect(
      llmProviderPresets.some((preset) => preset.protocol === 'anthropic')
    ).toBe(true)
    expect(llmProviderPresets.some((preset) => preset.protocol === 'gemini')).toBe(
      true
    )
    expect(
      llmProviderPresets.some((preset) => preset.protocol === 'openAiCompatible')
    ).toBe(true)
  })
})

describe('OpenAiSseParser', () => {
  test('跨分片解析文本增量并在 DONE 时收尾', () => {
    const parser = new OpenAiSseParser()
    const events: LlmStreamEvent[] = []

    events.push(
      ...parser.addChunk(
        sse({ choices: [{ delta: { content: '你' } }] })
      )
    )
    events.push(
      ...parser.addChunk(
        sse({
          choices: [{ delta: { content: '好' }, finish_reason: 'stop' }]
        })
      )
    )
    events.push(...parser.addChunk('data: [DONE]\n'))

    expect(
      events
        .filter((event) => event.type === 'text')
        .map((event) => (event as { text: string }).text)
        .join('')
    ).toBe('你好')
    const done = events.filter((event) => event.type === 'done')
    expect(done).toHaveLength(1)
    expect((done[0] as { finishReason?: string }).finishReason).toBe('stop')
    expect(events.some((event) => event.type === 'tool-calls')).toBe(false)
  })

  test('一行被拆成多个分片时先缓存再解析', () => {
    const parser = new OpenAiSseParser()
    const line = sse({ choices: [{ delta: { content: '片段' } }] })
    const events: LlmStreamEvent[] = []

    events.push(...parser.addChunk(line.substring(0, 18)))
    expect(events).toHaveLength(0)

    events.push(...parser.addChunk(line.substring(18)))
    expect((events[0] as { text: string }).text).toBe('片段')
  })

  test('拼接分片的工具调用参数', () => {
    const parser = new OpenAiSseParser()
    const events: LlmStreamEvent[] = []

    events.push(
      ...parser.addChunk(
        sse({
          choices: [
            {
              delta: {
                tool_calls: [
                  {
                    index: 0,
                    id: 'call_1',
                    function: {
                      name: 'create_inquiry',
                      arguments: '{"raw_'
                    }
                  }
                ]
              }
            }
          ]
        })
      )
    )
    events.push(
      ...parser.addChunk(
        sse({
          choices: [
            {
              delta: {
                tool_calls: [
                  {
                    index: 0,
                    function: { arguments: 'request": "2.0mm 铝板"}' }
                  }
                ]
              }
            }
          ]
        })
      )
    )
    events.push(...parser.finish())

    const calls = events.find((event) => event.type === 'tool-calls') as {
      calls: Array<{ id: string; name: string; arguments: string }>
    }
    const call = calls.calls[0]!
    expect(call.id).toBe('call_1')
    expect(call.name).toBe('create_inquiry')
    expect(toolArgumentsMap(call).raw_request).toBe('2.0mm 铝板')
  })

  test('解析 reasoning_content 思考增量', () => {
    const parser = new OpenAiSseParser()
    const events = parser.addChunk(
      sse({
        choices: [
          { delta: { reasoning_content: '先确认规格', content: '' } }
        ]
      })
    )
    expect(
      events
        .filter((event) => event.type === 'reasoning')
        .map((event) => (event as { text: string }).text)
        .join('')
    ).toBe('先确认规格')
    expect(events.some((event) => event.type === 'text')).toBe(false)
  })

  test('解析 usage（含缓存命中）', () => {
    const parser = new OpenAiSseParser()
    const events: LlmStreamEvent[] = []
    events.push(
      ...parser.addChunk(
        sse({
          choices: [],
          usage: {
            prompt_tokens: 120,
            completion_tokens: 30,
            prompt_tokens_details: { cached_tokens: 80 }
          }
        })
      )
    )
    events.push(...parser.finish())

    const done = events.find((event) => event.type === 'done') as {
      usage: { promptTokens: number; completionTokens: number; cachedTokens: number }
    }
    expect(done.usage.promptTokens).toBe(120)
    expect(done.usage.completionTokens).toBe(30)
    expect(done.usage.cachedTokens).toBe(80)
  })

  test('忽略注释行与非法 JSON', () => {
    const parser = new OpenAiSseParser()
    const events: LlmStreamEvent[] = []
    events.push(...parser.addChunk(': keep-alive\n'))
    events.push(...parser.addChunk('data: {oops\n'))
    events.push(...parser.finish())

    expect(events.some((event) => event.type === 'text')).toBe(false)
    expect(events.some((event) => event.type === 'tool-calls')).toBe(false)
    expect(events.filter((event) => event.type === 'done')).toHaveLength(1)
  })
})

describe('Anthropic', () => {
  test('请求体：system 提取、工具调用与结果、max_tokens 必填', () => {
    const body = buildAnthropicRequestBody({
      config: new LlmConfig({
        protocol: 'anthropic',
        model: 'claude-sonnet-5-5',
        reasoningEffort: 'off'
      }),
      messages: [
        { role: 'system', content: '系统提示' },
        { role: 'user', content: '你好' },
        {
          role: 'assistant',
          content: '',
          toolCalls: [
            {
              id: 'toolu_1',
              name: 'get_inquiry',
              arguments: '{"id":3}'
            }
          ]
        },
        { role: 'tool', content: '任务 #3', toolCallId: 'toolu_1' }
      ],
      tools: quoteAgentTools.slice(0, 1)
    })

    expect(body.system).toBe('系统提示')
    expect(body.max_tokens).toBe(anthropicDefaultMaxTokens)
    expect('temperature' in body).toBe(false)

    const messages = body.messages as Array<{ role: string; content: Array<Record<string, unknown>> }>
    expect(messages).toHaveLength(3)
    const assistant = messages[1]!
    const toolUse = assistant.content[assistant.content.length - 1]!
    expect(toolUse.type).toBe('tool_use')
    expect(toolUse.id).toBe('toolu_1')
    expect(toolUse.input).toEqual({ id: 3 })

    const toolResult = messages[2]!.content[0]!
    expect(toolResult.type).toBe('tool_result')
    expect(toolResult.tool_use_id).toBe('toolu_1')
    expect(toolResult.content).toBe('任务 #3')

    const tools = body.tools as Array<Record<string, unknown>>
    expect(tools[0]!.name).toBe('create_inquiry')
    expect(tools[0]!.input_schema).toBeTypeOf('object')
  })

  test('思考强度映射到 thinking.budget_tokens 并回传思考块', () => {
    const body = buildAnthropicRequestBody({
      config: new LlmConfig({
        protocol: 'anthropic',
        model: 'claude-sonnet-5-5',
        reasoningEffort: 'high'
      }),
      messages: [
        { role: 'assistant', content: '答案', reasoning: '先确认数量' }
      ]
    })
    const thinking = body.thinking as Record<string, unknown>
    expect(thinking.type).toBe('enabled')
    expect(thinking.budget_tokens).toBe(12000)
    expect(body.max_tokens).toBe(anthropicDefaultMaxTokens + 12000)

    const assistant = (body.messages as Array<{ content: Array<Record<string, unknown>> }>)[0]!
    expect(assistant.content[0]!.type).toBe('thinking')
    expect(assistant.content[0]!.thinking).toBe('先确认数量')
  })

  test('连续同类消息合并成一个 turn', () => {
    const body = buildAnthropicRequestBody({
      config: new LlmConfig({ model: 'claude-sonnet-5-5' }),
      messages: [
        { role: 'user', content: '第一句' },
        { role: 'user', content: '第二句' }
      ]
    })
    const messages = body.messages as Array<{ content: unknown[] }>
    expect(messages).toHaveLength(1)
    expect(messages[0]!.content).toHaveLength(2)
  })

  test('SSE 解析文本增量、工具调用与 stop_reason', () => {
    const parser = new AnthropicSseParser()
    const events: LlmStreamEvent[] = []
    events.push(
      ...parser.addChunk(
        sse({
          type: 'message_start',
          message: {
            usage: {
              input_tokens: 100,
              cache_read_input_tokens: 800,
              cache_creation_input_tokens: 50,
              output_tokens: 1
            }
          }
        })
      )
    )
    events.push(
      ...parser.addChunk(
        sse({
          type: 'content_block_start',
          index: 0,
          content_block: { type: 'text', text: '' }
        })
      )
    )
    events.push(
      ...parser.addChunk(
        sse({
          type: 'content_block_delta',
          index: 0,
          delta: { type: 'text_delta', text: '你好' }
        })
      )
    )
    events.push(
      ...parser.addChunk(
        sse({
          type: 'content_block_start',
          index: 1,
          content_block: {
            type: 'tool_use',
            id: 'toolu_1',
            name: 'get_inquiry',
            input: {}
          }
        })
      )
    )
    events.push(
      ...parser.addChunk(
        sse({
          type: 'content_block_delta',
          index: 1,
          delta: { type: 'input_json_delta', partial_json: '{"id": 3}' }
        })
      )
    )
    events.push(
      ...parser.addChunk(
        sse({
          type: 'message_delta',
          delta: { stop_reason: 'tool_use' },
          usage: { output_tokens: 25 }
        })
      )
    )
    events.push(...parser.addChunk(sse({ type: 'message_stop' })))

    const text = events.find((event) => event.type === 'text') as { text: string }
    expect(text.text).toBe('你好')
    const toolCalls = events.find((event) => event.type === 'tool-calls') as {
      calls: Array<{ id: string; name: string; arguments: string }>
    }
    const call = toolCalls.calls[0]!
    expect(call.id).toBe('toolu_1')
    expect(call.name).toBe('get_inquiry')
    expect(toolArgumentsMap(call).id).toBe(3)
    const done = events.find((event) => event.type === 'done') as {
      finishReason: string
      usage: { promptTokens: number; cachedTokens: number; completionTokens: number }
    }
    expect(done.finishReason).toBe('tool_calls')
    expect(done.usage.promptTokens).toBe(950)
    expect(done.usage.cachedTokens).toBe(800)
    expect(done.usage.completionTokens).toBe(25)
  })

  test('错误事件转成 LlmException', () => {
    const parser = new AnthropicSseParser()
    expect(() =>
      parser.addChunk(
        sse({
          type: 'error',
          error: { type: 'overloaded_error', message: '服务繁忙' }
        })
      )
    ).toThrow(LlmException)
  })
})

describe('Gemini', () => {
  test('请求体：systemInstruction、角色映射与 functionResponse 名称', () => {
    const body = buildGeminiRequestBody({
      config: new LlmConfig({
        protocol: 'gemini',
        model: 'gemini-3.8-flash'
      }),
      messages: [
        { role: 'system', content: '系统提示' },
        { role: 'user', content: '你好' },
        {
          role: 'assistant',
          content: '',
          toolCalls: [
            {
              id: 'call_0',
              name: 'get_inquiry',
              arguments: '{"id":3}',
              thoughtSignature: 'sig-1'
            }
          ]
        },
        { role: 'tool', content: '任务 #3', toolCallId: 'call_0' }
      ],
      tools: quoteAgentTools.slice(0, 1),
      maxTokens: 128
    })

    const system = body.systemInstruction as { parts: Array<Record<string, unknown>> }
    expect(system.parts[0]).toEqual({ text: '系统提示' })

    const contents = body.contents as Array<{
      role: string
      parts: Array<Record<string, unknown>>
    }>
    expect(contents[0]!.role).toBe('user')
    expect(contents[1]!.role).toBe('model')
    const callPart = contents[1]!.parts[contents[1]!.parts.length - 1]!
    expect(callPart.thoughtSignature).toBe('sig-1')
    const functionCall = callPart.functionCall as Record<string, unknown>
    expect(functionCall.name).toBe('get_inquiry')
    expect(functionCall.args).toEqual({ id: 3 })

    const response = contents[2]!.parts[0]!.functionResponse as Record<
      string,
      unknown
    >
    expect(response.name).toBe('get_inquiry')

    const generation = body.generationConfig as Record<string, unknown>
    expect(generation.maxOutputTokens).toBe(128)

    const declarations = (
      (body.tools as Array<Record<string, unknown>>)[0]!
        .functionDeclarations as Array<Record<string, unknown>>
    )
    const parameters = declarations[0]!.parameters as Record<string, unknown>
    // minimum / maximum 不在 Gemini 支持的字段里，应被剔除。
    expect(JSON.stringify(parameters)).not.toContain('minimum')
    expect(parameters.type).toBe('object')
  })

  test('无参数工具省略 parameters', () => {
    const body = buildGeminiRequestBody({
      config: new LlmConfig({ model: 'gemini-3.8-flash' }),
      messages: [{ role: 'user', content: 'hi' }],
      tools: [quoteAgentTools.find((tool) => tool.name === 'open_workbench')!]
    })
    const declaration = (
      (body.tools as Array<Record<string, unknown>>)[0]!
        .functionDeclarations as Array<Record<string, unknown>>
    )[0]!
    expect('parameters' in declaration).toBe(false)
  })

  test('SSE 解析文本、functionCall 与 finishReason', () => {
    const parser = new GeminiSseParser()
    const events: LlmStreamEvent[] = []
    events.push(
      ...parser.addChunk(
        sse({
          candidates: [
            {
              content: {
                role: 'model',
                parts: [{ text: '你好' }]
              }
            }
          ]
        })
      )
    )
    events.push(
      ...parser.addChunk(
        sse({
          candidates: [
            {
              content: {
                role: 'model',
                parts: [
                  {
                    functionCall: { name: 'list_inquiries', args: { limit: 5 } },
                    thoughtSignature: 'sig-1'
                  }
                ]
              },
              finishReason: 'STOP'
            }
          ],
          usageMetadata: {
            promptTokenCount: 90,
            candidatesTokenCount: 12,
            cachedContentTokenCount: 40
          }
        })
      )
    )
    events.push(...parser.finish())

    expect((events.find((event) => event.type === 'text') as { text: string }).text).toBe(
      '你好'
    )
    const calls = events.find((event) => event.type === 'tool-calls') as {
      calls: Array<{ name: string; arguments: string; thoughtSignature?: string | null }>
    }
    const call = calls.calls[0]!
    expect(call.name).toBe('list_inquiries')
    expect(JSON.parse(call.arguments)).toEqual({ limit: 5 })
    expect(call.thoughtSignature).toBe('sig-1')
    const done = events.find((event) => event.type === 'done') as {
      finishReason: string
      usage: { promptTokens: number; completionTokens: number; cachedTokens: number }
    }
    expect(done.finishReason).toBe('stop')
    expect(done.usage.promptTokens).toBe(90)
    expect(done.usage.completionTokens).toBe(12)
    expect(done.usage.cachedTokens).toBe(40)
  })

  test('思考增量来自 thought part，强度映射到 thinkingConfig', () => {
    const body = buildGeminiRequestBody({
      config: new LlmConfig({
        protocol: 'gemini',
        model: 'gemini-3.8-flash',
        reasoningEffort: 'low'
      }),
      messages: [{ role: 'user', content: 'hi' }]
    })
    const thinking = (body.generationConfig as Record<string, unknown>)
      .thinkingConfig as Record<string, unknown>
    expect(thinking.thinkingBudget).toBe(1024)
    expect(thinking.includeThoughts).toBe(true)

    const parser = new GeminiSseParser()
    const events = parser.addChunk(
      sse({
        candidates: [
          {
            content: {
              parts: [
                { text: '先拆解需求', thought: true },
                { text: '最终答案' }
              ]
            }
          }
        ]
      })
    )
    expect(
      events
        .filter((event) => event.type === 'reasoning')
        .map((event) => (event as { text: string }).text)
        .join('')
    ).toBe('先拆解需求')
    expect((events.find((event) => event.type === 'text') as { text: string }).text).toBe(
      '最终答案'
    )
  })

  test('安全拦截转成可读异常', () => {
    const parser = new GeminiSseParser()
    expect(() =>
      parser.addChunk(sse({ promptFeedback: { blockReason: 'SAFETY' } }))
    ).toThrow(LlmException)
  })
})

describe('OpenAiCompatibleClient', () => {
  test('流式请求携带鉴权头并解析 SSE 响应', async () => {
    const received: string[] = []
    await withServer(
      (request, response, body) => {
        received.push(request.headers.authorization ?? '')
        received.push(body)
        response.setHeader('content-type', 'text/event-stream')
        response.write(sse({ choices: [{ delta: { content: '你好' } }] }))
        response.write(
          sse({ choices: [{ delta: {}, finish_reason: 'stop' }] })
        )
        response.write('data: [DONE]\n')
        response.end()
      },
      async (baseUrl) => {
        const events = await collect(
          new OpenAiCompatibleClient().streamChat({
            config: new LlmConfig({
              baseUrl: `${baseUrl}/v1`,
              apiKey: 'sk-test',
              model: 'demo-model'
            }),
            messages: [{ role: 'user', content: 'hi' }]
          })
        )
        expect(
          (events.find((event) => event.type === 'text') as { text: string }).text
        ).toBe('你好')
        expect(
          (events.find((event) => event.type === 'done') as { finishReason: string })
            .finishReason
        ).toBe('stop')
        expect(received[0]).toBe('Bearer sk-test')
        expect(received[1]).toContain('"model":"demo-model"')
        expect(received[1]).toContain('"stream":true')
        expect(received[1]).toContain('"stream_options"')
        expect(received[1]).toContain('"include_usage":true')
      }
    )
  })

  test('讯飞星辰请求省略 temperature 并发送 max_completion_tokens', async () => {
    let requestBody = ''
    await withServer(
      (_request, response, body) => {
        requestBody = body
        response.setHeader('content-type', 'text/event-stream')
        response.write('data: [DONE]\n')
        response.end()
      },
      async (baseUrl) => {
        await collect(
          new OpenAiCompatibleClient().streamChat({
            config: new LlmConfig({
              providerId: 'xfyun',
              baseUrl: `${baseUrl}/v2`,
              apiKey: 'ak-test',
              model: 'spark-x2.6-4b'
            }),
            messages: [{ role: 'user', content: 'hi' }],
            maxTokens: 16
          })
        )
      }
    )
    const body = JSON.parse(requestBody) as Record<string, unknown>
    expect('temperature' in body).toBe(false)
    expect(body.max_completion_tokens).toBe(16)
    expect('max_tokens' in body).toBe(false)
    expect(body.model).toBe('spark-x2.6-4b')
  })

  test('MiMo 使用 api-key 请求头而不是 Bearer', async () => {
    let apiKey: string | undefined
    let authorization: string | undefined
    let requestBody = ''
    await withServer(
      (request, response, body) => {
        apiKey = request.headers['api-key'] as string | undefined
        authorization = request.headers.authorization
        requestBody = body
        response.setHeader('content-type', 'text/event-stream')
        response.write('data: [DONE]\n')
        response.end()
      },
      async (baseUrl) => {
        await collect(
          new OpenAiCompatibleClient().streamChat({
            config: new LlmConfig({
              providerId: 'mimo',
              baseUrl: `${baseUrl}/v1`,
              apiKey: 'mimo-key',
              model: 'mimo-v2.6-pro'
            }),
            messages: [{ role: 'user', content: 'hi' }]
          })
        )
      }
    )
    expect(apiKey).toBe('mimo-key')
    expect(authorization).toBeUndefined()
    const body = JSON.parse(requestBody) as Record<string, unknown>
    expect(body.reasoning_effort).toBe('medium')
  })

  test('HTTP 错误映射为可读的 LlmException', async () => {
    await withServer(
      (_request, response) => {
        response.statusCode = 401
        response.write(JSON.stringify({ error: { message: 'Invalid API key' } }))
        response.end()
      },
      async (baseUrl) => {
        await expect(
          collect(
            new OpenAiCompatibleClient().streamChat({
              config: new LlmConfig({
                baseUrl: `${baseUrl}/v1`,
                apiKey: 'bad-key',
                model: 'demo-model'
              }),
              messages: [{ role: 'user', content: 'hi' }]
            })
          )
        ).rejects.toMatchObject({
          message: 'Invalid API key',
          statusCode: 401
        })
      }
    )
  })
})

describe('AnthropicClient / GeminiClient 传输', () => {
  test('Anthropic 请求 /v1/messages 并携带 x-api-key 与版本头', async () => {
    let requestPath = ''
    let apiKey: string | undefined
    let version: string | undefined
    let requestBody = ''
    await withServer(
      (request, response, body) => {
        requestPath = request.url ?? ''
        apiKey = request.headers['x-api-key'] as string | undefined
        version = request.headers['anthropic-version'] as string | undefined
        requestBody = body
        response.setHeader('content-type', 'text/event-stream')
        response.write(sse({ type: 'message_stop' }))
        response.end()
      },
      async (baseUrl) => {
        const events = await collect(
          new AnthropicClient().streamChat({
            config: new LlmConfig({
              protocol: 'anthropic',
              baseUrl,
              apiKey: 'sk-ant-test',
              model: 'claude-sonnet-5-5',
              reasoningEffort: 'off'
            }),
            messages: [{ role: 'user', content: 'hi' }]
          })
        )
        expect(events.filter((event) => event.type === 'done')).toHaveLength(1)
      }
    )
    expect(requestPath).toBe('/v1/messages')
    expect(apiKey).toBe('sk-ant-test')
    expect(version).toBe('2023-06-01')
    const request = JSON.parse(requestBody) as Record<string, unknown>
    expect(request.model).toBe('claude-sonnet-5-5')
    expect(request.max_tokens).toBe(anthropicDefaultMaxTokens)
  })

  test('Gemini 请求 streamGenerateContent?alt=sse 并携带 x-goog-api-key', async () => {
    let requestPath = ''
    let query = ''
    let apiKey: string | undefined
    await withServer(
      (request, response) => {
        requestPath = request.url?.split('?')[0] ?? ''
        query = new URL(request.url ?? '/', 'http://localhost').searchParams.toString()
        apiKey = request.headers['x-goog-api-key'] as string | undefined
        response.setHeader('content-type', 'text/event-stream')
        response.write(
          sse({
            candidates: [
              {
                content: { role: 'model', parts: [{ text: 'ok' }] },
                finishReason: 'STOP'
              }
            ]
          })
        )
        response.end()
      },
      async (baseUrl) => {
        const events = await collect(
          new GeminiClient().streamChat({
            config: new LlmConfig({
              protocol: 'gemini',
              baseUrl: `${baseUrl}/v1beta`,
              apiKey: 'gem-key',
              model: 'gemini-3.8-flash'
            }),
            messages: [{ role: 'user', content: 'hi' }]
          })
        )
        expect(
          (events.find((event) => event.type === 'text') as { text: string }).text
        ).toBe('ok')
      }
    )
    expect(requestPath).toBe('/v1beta/models/gemini-3.8-flash:streamGenerateContent')
    expect(query).toBe('alt=sse')
    expect(apiKey).toBe('gem-key')
  })
})

describe('客户端工厂', () => {
  test('按协议返回对应客户端', () => {
    expect(
      createLlmClient(new LlmConfig({ protocol: 'anthropic' }))
    ).toBeInstanceOf(AnthropicClient)
    expect(createLlmClient(new LlmConfig({ protocol: 'gemini' }))).toBeInstanceOf(
      GeminiClient
    )
    expect(
      createLlmClient(new LlmConfig({ protocol: 'openAiCompatible' }))
    ).toBeInstanceOf(OpenAiCompatibleClient)
  })
})

describe('ChatAgent', () => {
  test('工具调用后把结果回填并继续生成', async () => {
    const client = new ScriptedClient([
      [
        { type: 'reasoning', text: '先确认需求是否完整。' },
        { type: 'text', text: '我来帮你创建任务。' },
        {
          type: 'tool-calls',
          calls: [
            {
              id: 'call_1',
              name: 'create_inquiry',
              arguments: '{"raw_request":"304 不锈钢法兰 DN50 100 件"}'
            }
          ]
        },
        {
          type: 'done',
          finishReason: 'tool_calls',
          usage: { promptTokens: 100, completionTokens: 10, cachedTokens: 60 }
        }
      ],
      [
        { type: 'text', text: '任务已创建，编号 #7。' },
        {
          type: 'done',
          finishReason: 'stop',
          usage: { promptTokens: 150, completionTokens: 20, cachedTokens: 0 }
        }
      ]
    ])
    const executed: string[] = []

    const events: ChatAgentEvent[] = []
    for await (const event of new ChatAgent({
      client,
      maxToolRounds: 2
    }).run({
      config: new LlmConfig({ baseUrl: 'http://localhost/v1', model: 'demo' }),
      conversation: [
        { role: 'user', content: '询价 304 不锈钢法兰 DN50 100 件' }
      ],
      tools: quoteAgentTools,
      executeTool: async (call) => {
        executed.push(call.name)
        return {
          content: '已创建询价任务 #7',
          cardTitle: '询价任务已创建'
        }
      }
    })) {
      events.push(event)
    }

    expect(executed).toEqual(['create_inquiry'])
    expect(
      events
        .filter((event) => event.type === 'reasoning')
        .map((event) => (event as { text: string }).text)
        .join('')
    ).toBe('先确认需求是否完整。')
    const assistantMessage = client.requests[1]!.find(
      (message) => message.role === 'assistant'
    )!
    expect(assistantMessage.reasoning).toBe('先确认需求是否完整。')
    expect(
      events
        .filter((event) => event.type === 'text')
        .map((event) => (event as { text: string }).text)
        .join('')
    ).toBe('我来帮你创建任务。任务已创建，编号 #7。')
    const toolFinished = events.find((event) => event.type === 'tool-finished') as {
      outcome: ToolOutcome
    }
    expect(toolFinished.outcome.cardTitle).toBe('询价任务已创建')
    expect(events[events.length - 1]!.type).toBe('finished')

    // 多轮用量累加；上下文取最后一轮的输入规模。
    const usageEvent = [...events]
      .reverse()
      .find((event) => event.type === 'usage') as {
      usage: { promptTokens: number; completionTokens: number; cachedTokens: number }
      contextTokens: number
    }
    expect(usageEvent.usage.promptTokens).toBe(250)
    expect(usageEvent.usage.completionTokens).toBe(30)
    expect(usageEvent.usage.cachedTokens).toBe(60)
    expect(usageEvent.contextTokens).toBe(150)

    // 第二次请求应包含助手工具调用与工具结果，模型才能接着回答。
    const second = client.requests[1]!
    expect(
      second.some(
        (message) => message.role === 'assistant' && (message.toolCalls ?? []).length > 0
      )
    ).toBe(true)
    expect(
      second.some(
        (message) => message.role === 'tool' && message.toolCallId === 'call_1'
      )
    ).toBe(true)
  })
})

describe('本地 token 估算', () => {
  test('中文按字、英文按 4 字符一词估算', () => {
    expect(estimateTokens('你好世界')).toBe(4)
    expect(estimateTokens('abcd efgh')).toBe(2)
    expect(estimateTokens('')).toBe(0)
  })

  test('把 system、工具定义计入输入规模', () => {
    const plain = estimateMessagesTokens([
      { role: 'user', content: '你好' }
    ])
    const withTool = estimateMessagesTokens(
      [{ role: 'user', content: '你好' }],
      quoteAgentTools
    )
    expect(withTool).toBeGreaterThan(plain)
  })
})

describe('ChatAgent 实时用量', () => {
  test('输出 token 随文本增长，服务商未返回 usage 时保留估算', async () => {
    const client = new ScriptedClient([
      [
        { type: 'text', text: '你好' },
        { type: 'text', text: '世界' },
        { type: 'done', finishReason: 'stop' }
      ]
    ])

    const events: ChatAgentEvent[] = []
    for await (const event of new ChatAgent({ client }).run({
      config: new LlmConfig({ baseUrl: 'http://localhost/v1', model: 'demo' }),
      conversation: [{ role: 'user', content: '你好' }],
      tools: [],
      executeTool: async () => ({ content: '' })
    })) {
      events.push(event)
    }

    const usages = events.filter((event) => event.type === 'usage') as Array<{
      usage: { promptTokens: number; completionTokens: number }
    }>
    expect(usages.length).toBeGreaterThan(2)
    expect(usages[0]!.usage.promptTokens).toBeGreaterThan(0)
    expect(usages[0]!.usage.completionTokens).toBe(0)
    expect(usages[1]!.usage.completionTokens).toBe(2)
    expect(usages[usages.length - 1]!.usage.completionTokens).toBe(4)
    expect(events[events.length - 1]!.type).toBe('finished')
  })
})

describe('会话标题生成', () => {
  test('根据模型回复生成标题并去掉引号', async () => {
    await withServer(
      (_request, response) => {
        response.setHeader('content-type', 'text/event-stream')
        response.write(sse({ choices: [{ delta: { content: '“铝板报价”' } }] }))
        response.write('data: [DONE]\n')
        response.end()
      },
      async (baseUrl) => {
        const title = await generateChatTitle({
          config: new LlmConfig({ baseUrl: `${baseUrl}/v1`, model: 'demo-model' }),
          conversation: [{ role: 'user', content: '帮我问 2.0mm 铝板的价格' }]
        })
        expect(title).toBe('铝板报价')
      }
    )
  })

  test('模型未返回内容时返回 null', async () => {
    const title = await generateChatTitle({
      config: new LlmConfig(),
      conversation: []
    })
    expect(title).toBeNull()
  })
})

describe('工具参数解析', () => {
  test('兼容 Markdown 代码块包裹的 JSON', () => {
    const call = {
      id: 'c1',
      name: 'get_inquiry',
      arguments: '```json\n{"id": 3}\n```'
    }
    expect(toolArgumentsMap(call).id).toBe(3)
  })

  test('非法 JSON 返回空表', () => {
    const call = { id: 'c1', name: 'get_inquiry', arguments: '{oops' }
    expect(toolArgumentsMap(call)).toEqual({})
  })
})
