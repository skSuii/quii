/**
 * 统一错误模型：错误码、面向用户消息与字段列表。
 *
 * SQL、文件路径和内部异常只写日志，不进入 UI。
 */

import type { ApiErrorPayload, ErrorCode } from '@shared/models'
import { ERROR_CODES } from '@shared/models'

export class AppError extends Error {
  readonly code: ErrorCode
  readonly fields: string[]
  readonly cause?: string

  constructor(
    code: ErrorCode,
    message: string,
    options: { fields?: string[]; cause?: string } = {}
  ) {
    super(message)
    this.name = 'AppError'
    this.code = code
    this.fields = options.fields ?? []
    this.cause = options.cause
  }

  static validation(fields: string[], message: string): AppError {
    return new AppError('VALIDATION_FAILED', message, { fields })
  }

  static config(message: string): AppError {
    return new AppError('VALIDATION_FAILED', message)
  }

  static notFound(message: string): AppError {
    return new AppError('VALIDATION_FAILED', message)
  }

  static permissionDenied(message: string): AppError {
    return new AppError('PERMISSION_DENIED', message)
  }

  static unauthenticated(message = '未登录或令牌失效'): AppError {
    return new AppError('UNAUTHENTICATED', message)
  }

  static internal(message = '内部服务错误'): AppError {
    return new AppError('INTERNAL_ERROR', message)
  }

  withCause(cause: string): AppError {
    return new AppError(this.code, this.message, {
      fields: this.fields,
      cause
    })
  }

  get diagnostic(): string {
    return this.cause === undefined
      ? `${this.code}: ${this.message}`
      : `${this.code}: ${this.message} (${this.cause})`
  }

  get httpStatus(): number {
    return ERROR_CODES[this.code]
  }

  toPayload(): ApiErrorPayload {
    return {
      code: this.code,
      message: this.message,
      fields: this.fields,
      statusCode: this.httpStatus
    }
  }
}

/** 把任意异常收敛成 AppError；已是的原样返回。 */
export function asAppError(error: unknown, fallback = '内部服务错误'): AppError {
  if (error instanceof AppError) return error
  return AppError.internal(fallback).withCause(String(error))
}
