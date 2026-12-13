import { describe, expect, test } from 'vitest'
import type { LanApi } from '@main/server/lanApi'
import { LanServer } from '@main/server/lanServer'

class FakeLanApi implements LanApi {
  health(): Record<string, unknown> {
    return { ok: true }
  }

  bootstrap(): Record<string, unknown> {
    return { schemaVersion: 4 }
  }

  listInquiries(options: { limit?: number } = {}): Record<string, unknown> {
    return {
      items: [{ id: 7, title: '测试询价' }],
      limit: options.limit ?? 20
    }
  }

  getInquiry(id: number): Record<string, unknown> | null {
    return id === 7 ? { id: 7, title: '测试询价' } : null
  }
}

describe('局域网服务', () => {
  test('手机页面可访问，API 需要令牌', async () => {
    const server = await LanServer.start({
      api: new FakeLanApi(),
      port: 0,
      indexHtml: '<h1>phone</h1>',
      bindAddress: '127.0.0.1'
    })
    try {
      const base = `http://127.0.0.1:${server.port}`

      const page = await fetch(`${base}/`)
      expect(page.status).toBe(200)
      expect(await page.text()).toContain('phone')

      const denied = await fetch(`${base}/api/health`)
      expect(denied.status).toBe(401)

      const wrong = await fetch(`${base}/api/health?token=wrong`)
      expect(wrong.status).toBe(401)

      const health = await fetch(`${base}/api/health?token=${server.token}`)
      expect(health.status).toBe(200)
      expect(await health.json()).toEqual({ ok: true })

      const inquiries = await fetch(`${base}/api/inquiries?limit=5`, {
        headers: { 'X-Lan-Token': server.token }
      })
      expect(inquiries.status).toBe(200)
      const payload = (await inquiries.json()) as Record<string, unknown>
      expect(payload.limit).toBe(5)

      const missing = await fetch(
        `${base}/api/inquiries/999?token=${server.token}`
      )
      expect(missing.status).toBe(404)

      const found = await fetch(`${base}/api/inquiries/7?token=${server.token}`)
      expect(found.status).toBe(200)
      expect(await found.json()).toEqual({ id: 7, title: '测试询价' })
    } finally {
      await server.stop()
    }
  })
})
