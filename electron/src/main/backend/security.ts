/** 密码哈希（Argon2id）与 HMAC-SHA256 令牌。 */

import {
  createHmac,
  randomBytes as nodeRandomBytes,
  timingSafeEqual
} from 'node:crypto'
import { argon2id } from 'hash-wasm'
import { AppError } from './errors'
import { newTraceId } from './timeUtil'

export interface Claims {
  sub: number
  username: string
  role: string
  iat: number
  exp: number
  jti: string
}

export function randomBytes(length: number): Buffer {
  return nodeRandomBytes(length)
}

function b64(data: Uint8Array): string {
  return Buffer.from(data).toString('base64')
}

function constantTimeEquals(a: Uint8Array, b: Uint8Array): boolean {
  if (a.length !== b.length) return false
  return timingSafeEqual(Buffer.from(a), Buffer.from(b))
}

async function deriveArgon2(
  password: string,
  salt: Uint8Array,
  options: { memoryKib: number; timeCost: number; parallelism: number; hashLength: number }
): Promise<Uint8Array> {
  return argon2id({
    password,
    salt,
    memorySize: options.memoryKib,
    iterations: options.timeCost,
    parallelism: options.parallelism,
    hashLength: options.hashLength,
    outputType: 'binary'
  })
}

export async function hashPassword(
  password: string,
  options: { memoryKib?: number; timeCost?: number } = {}
): Promise<string> {
  const memoryKib = options.memoryKib ?? 65536
  const timeCost = options.timeCost ?? 3
  const salt = randomBytes(16)
  const hash = await deriveArgon2(password, salt, {
    memoryKib: Math.max(8, memoryKib),
    timeCost: Math.max(1, timeCost),
    parallelism: 1,
    hashLength: 32
  })
  return `$argon2id$v=19$m=${memoryKib},t=${timeCost},p=1$${b64(salt)}$${b64(hash)}`
}

export async function verifyPassword(
  password: string,
  encoded: string
): Promise<boolean> {
  try {
    const parts = encoded.split('$')
    // ["", "argon2id", "v=19", "m=...,t=...,p=...", salt, hash]
    if (parts.length !== 6 || parts[1] !== 'argon2id') return false
    const params: Record<string, number> = {}
    for (const item of parts[3]!.split(',')) {
      const pair = item.split('=')
      if (pair.length === 2) {
        const value = Number.parseInt(pair[1]!, 10)
        if (!Number.isNaN(value)) params[pair[0]!] = value
      }
    }
    const memory = params.m
    const iterations = params.t
    const parallelism = params.p
    if (memory == null || iterations == null || parallelism == null) {
      return false
    }
    const salt = Buffer.from(parts[4]!, 'base64')
    const expected = Buffer.from(parts[5]!, 'base64')
    const actual = await deriveArgon2(password, salt, {
      memoryKib: memory,
      timeCost: iterations,
      parallelism,
      hashLength: expected.length
    })
    return constantTimeEquals(actual, expected)
  } catch {
    return false
  }
}

export class TokenService {
  readonly ttlMin: number
  private readonly secret: Buffer
  private readonly revoked = new Set<string>()
  usedDevelopmentSecret = false

  constructor(ttlMin: number, options: { secret?: string | null } = {}) {
    this.ttlMin = ttlMin
    const raw = options.secret
    this.secret = Buffer.from(
      raw == null || raw.length === 0 ? 'pq-dev-secret-change-me' : raw,
      'utf8'
    )
  }

  private sign(payload: string): Buffer {
    return createHmac('sha256', this.secret).update(payload, 'ascii').digest()
  }

  issue(userId: number, username: string, role: string): string {
    const now = Math.floor(Date.now() / 1000)
    const claims: Claims = {
      sub: userId,
      username,
      role,
      iat: now,
      exp: now + this.ttlMin * 60,
      jti: newTraceId('tok')
    }
    const payload = Buffer.from(JSON.stringify(claims), 'utf8').toString(
      'base64url'
    )
    const signature = this.sign(payload).toString('base64url')
    return `${payload}.${signature}`
  }

  verify(token: string): Claims {
    const invalid = AppError.unauthenticated('令牌无效或已过期')
    const parts = token.split('.')
    if (parts.length !== 2) throw invalid
    const payload = parts[0]!
    const signature = parts[1]!
    if (this.revoked.has(token)) throw invalid

    const actual = Buffer.from(signature, 'base64url')
    const expected = this.sign(payload)
    if (!constantTimeEquals(actual, expected)) throw invalid

    try {
      const data = JSON.parse(
        Buffer.from(payload, 'base64url').toString('utf8')
      ) as Record<string, unknown>
      if (typeof data !== 'object' || data === null) throw invalid
      const claims: Claims = {
        sub: data.sub as number,
        username: data.username as string,
        role: data.role as string,
        iat: data.iat as number,
        exp: data.exp as number,
        jti: data.jti as string
      }
      const now = Math.floor(Date.now() / 1000)
      if (claims.exp <= now) throw invalid
      return claims
    } catch (error) {
      if (error instanceof AppError) throw error
      throw invalid
    }
  }

  revoke(token: string): void {
    this.revoked.add(token)
  }
}
