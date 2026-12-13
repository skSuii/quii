import { describe, expect, test } from 'vitest'
import { ApiException } from '@renderer/api/client'

describe('ApiException', () => {
  test('携带错误码、消息与字段列表', () => {
    const exception = new ApiException({
      code: 'VALIDATION_FAILED',
      message: '配置校验失败',
      fields: ['server.port'],
      statusCode: 400
    })

    expect(exception.code).toBe('VALIDATION_FAILED')
    expect(exception.message).toBe('配置校验失败')
    expect(exception.fields).toEqual(['server.port'])
    expect(exception.toString()).toContain('VALIDATION_FAILED')
  })

  test('字段列表默认为空', () => {
    const exception = new ApiException({
      code: 'INTERNAL_ERROR',
      message: '内部错误',
      fields: [],
      statusCode: 500
    })
    expect(exception.fields).toHaveLength(0)
  })
})
