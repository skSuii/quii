/**
 * 局域网访问服务：桌面端监听端口，手机扫码后用浏览器访问。
 *
 * 所有 /api/* 请求都需要 token（二维码 URL 中携带），避免同一网络内的
 * 其他设备直接读取报价数据。
 */

import { createServer, type IncomingMessage, type Server, type ServerResponse } from 'node:http'
import { networkInterfaces } from 'node:os'
import { randomBytes, timingSafeEqual } from 'node:crypto'
import type { LanApi } from './lanApi'

const tokenHeader = 'x-lan-token'

export class LanServer {
  private readonly httpServer: Server
  readonly token: string
  /** 可访问的局域网地址（已带令牌），首个为主地址。 */
  readonly urls: string[]

  private constructor(httpServer: Server, token: string, urls: string[]) {
    this.httpServer = httpServer
    this.token = token
    this.urls = urls
  }

  get port(): number {
    const address = this.httpServer.address()
    return typeof address === 'object' && address !== null ? address.port : 0
  }

  get url(): string {
    return this.urls[0]!
  }

  static async start(options: {
    api: LanApi
    port?: number
    attempts?: number
    indexHtml?: string
    bindAddress?: string
  }): Promise<LanServer> {
    const port = options.port ?? 8787
    const attempts = options.attempts ?? 10
    const token = randomToken()
    const page = options.indexHtml ?? '<h1>Quote</h1>'
    const handler = buildHandler({ api: options.api, token, page })
    const bindAddress = options.bindAddress ?? '0.0.0.0'

    let httpServer: Server | null = null
    for (let i = 0; i < attempts; i++) {
      const candidate = port === 0 ? 0 : port + i
      const server = createServer(handler)
      try {
        await listen(server, candidate, bindAddress)
        httpServer = server
        break
      } catch {
        server.close()
        if (port === 0) throw new Error('无法绑定本地端口')
      }
    }
    if (httpServer === null) {
      throw new Error(`端口 ${port}..${port + attempts - 1} 均被占用`)
    }

    const port_ = (httpServer.address() as { port: number }).port
    const urls = lanUrls(port_, token)
    return new LanServer(httpServer, token, urls)
  }

  async stop(): Promise<void> {
    await new Promise<void>((resolve) => {
      this.httpServer.close(() => resolve())
      this.httpServer.closeAllConnections()
    })
  }
}

function listen(server: Server, port: number, host: string): Promise<void> {
  return new Promise((resolve, reject) => {
    server.once('error', reject)
    server.listen(port, host, () => {
      server.removeListener('error', reject)
      resolve()
    })
  })
}

function randomToken(): string {
  return randomBytes(18).toString('base64url')
}

function constantTimeEquals(a: string, b: string): boolean {
  const left = Buffer.from(a)
  const right = Buffer.from(b)
  if (left.length !== right.length) return false
  return timingSafeEqual(left, right)
}

function json(
  response: ServerResponse,
  data: unknown,
  status = 200
): void {
  response.writeHead(status, {
    'content-type': 'application/json; charset=utf-8'
  })
  response.end(JSON.stringify(data))
}

function buildHandler(options: {
  api: LanApi
  token: string
  page: string
}): (request: IncomingMessage, response: ServerResponse) => void {
  const { api, token, page } = options
  return (request, response) => {
    try {
      const url = new URL(request.url ?? '/', 'http://localhost')
      const pathname = url.pathname

      if (pathname === '/' && request.method === 'GET') {
        response.writeHead(200, {
          'content-type': 'text/html; charset=utf-8'
        })
        response.end(page)
        return
      }

      if (pathname.startsWith('/api/')) {
        const provided =
          request.headers[tokenHeader] ??
          url.searchParams.get('token')
        const headerValue = Array.isArray(provided) ? provided[0] : provided
        if (headerValue == null || !constantTimeEquals(headerValue, token)) {
          json(response, { error: 'UNAUTHORIZED', message: '访问令牌无效' }, 401)
          return
        }
      }

      if (pathname === '/api/health' && request.method === 'GET') {
        json(response, api.health())
        return
      }
      if (pathname === '/api/bootstrap' && request.method === 'GET') {
        json(response, api.bootstrap())
        return
      }
      if (pathname === '/api/inquiries' && request.method === 'GET') {
        const raw = url.searchParams.get('limit')
        const parsed = raw === null ? Number.NaN : Number.parseInt(raw, 10)
        const limit = Math.min(100, Math.max(1, Number.isNaN(parsed) ? 20 : parsed))
        json(response, api.listInquiries({ limit }))
        return
      }
      const match = /^\/api\/inquiries\/([^/]+)$/.exec(pathname)
      if (match !== null && request.method === 'GET') {
        const id = Number.parseInt(match[1]!, 10)
        const data = api.getInquiry(Number.isNaN(id) ? -1 : id)
        if (data === null) {
          json(response, { error: 'NOT_FOUND', message: '询价任务不存在' }, 404)
          return
        }
        json(response, data)
        return
      }

      json(response, { error: 'NOT_FOUND', message: '接口不存在' }, 404)
    } catch (error) {
      json(response, { error: 'INTERNAL_ERROR', message: String(error) }, 500)
    }
  }
}

/** 枚举可用的局域网 IPv4 地址；家庭 / 办公网段优先。 */
function lanUrls(port: number, token: string): string[] {
  const candidates: string[] = []
  try {
    const interfaces = networkInterfaces()
    for (const entries of Object.values(interfaces)) {
      for (const entry of entries ?? []) {
        if (entry.family !== 'IPv4' || entry.internal) continue
        if (!isPrivateIPv4(entry.address)) continue
        candidates.push(entry.address)
      }
    }
  } catch {
    // 忽略：退化为回环地址。
  }
  candidates.sort((a, b) => priority(a) - priority(b))
  return [
    ...candidates.map((ip) => `http://${ip}:${port}/?token=${token}`),
    `http://127.0.0.1:${port}/?token=${token}`
  ]
}

function priority(ip: string): number {
  if (ip.startsWith('192.168.')) return 0
  if (ip.startsWith('10.')) return 1
  if (ip.startsWith('172.')) return 2
  return 3
}

function isPrivateIPv4(ip: string): boolean {
  const parts = ip.split('.')
  if (parts.length !== 4) return false
  const values = parts.map((part) => Number.parseInt(part, 10))
  if (values.some((value) => Number.isNaN(value))) return false
  const [a, b] = values as [number, number, number, number]
  if (a === 10) return true
  if (a === 192 && b === 168) return true
  if (a === 172 && b >= 16 && b <= 31) return true
  if (a === 100 && b >= 64 && b <= 127) return true
  return false
}
