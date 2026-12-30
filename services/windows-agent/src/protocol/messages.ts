import { z } from 'zod';
import { randomUUID } from 'node:crypto';

export const PROTOCOL_VERSION = 1 as const;

const base = {
  version: z.literal(PROTOCOL_VERSION),
  requestId: z.string().min(1).max(128),
  sessionId: z.string().uuid().optional()
};

const envelope = <K extends string, T extends z.ZodRawShape>(type: K, payload: z.ZodObject<T>) =>
  z.object({ ...base, type: z.literal(type), payload }).strict();

export const clientMessageSchema = z.discriminatedUnion('type', [
  envelope('auth.authenticate', z.object({
    pairingCode: z.string().min(20).max(128).optional(),
    deviceName: z.string().trim().min(1).max(64).regex(/^[^\p{Cc}]+$/u).optional(),
    token: z.string().min(40).max(128).optional()
  }).strict().refine(v => {
    if (v.token) return !v.pairingCode && !v.deviceName;
    return Boolean(v.pairingCode && v.deviceName);
  })),
  envelope('session.create', z.object({
    name: z.string().trim().min(1).max(64),
    shell: z.enum(['powershell', 'cmd']),
    cwd: z.string().max(1024).optional()
  }).strict()),
  envelope('session.list', z.object({}).strict()),
  envelope('session.rename', z.object({ name: z.string().trim().min(1).max(64) }).strict()),
  envelope('session.attach', z.object({
    afterSeq: z.number().int().nonnegative().optional(),
    compactReplay: z.boolean().optional()
  }).strict()),
  envelope('session.detach', z.object({}).strict()),
  envelope('session.close', z.object({}).strict()),
  envelope('terminal.input', z.object({ data: z.string().min(1).max(16384) }).strict()),
  envelope('terminal.resize', z.object({
    cols: z.number().int().min(20).max(300),
    rows: z.number().int().min(5).max(120)
  }).strict()),
  envelope('terminal.signal', z.object({ signal: z.enum(['SIGINT', 'SIGTERM', 'SIGBREAK']) }).strict()),
  envelope('agent.ping', z.object({}).strict())
]);

export type ClientMessage = z.infer<typeof clientMessageSchema>;
export type ClientMessageType = ClientMessage['type'];

export interface ServerMessage {
  version: typeof PROTOCOL_VERSION;
  type: string;
  requestId: string;
  sessionId?: string;
  payload: Record<string, unknown>;
}

export function parseClientMessage(raw: string): ClientMessage {
  let value: unknown;
  try {
    value = JSON.parse(raw);
  } catch {
    throw new Error('INVALID_JSON');
  }
  const result = clientMessageSchema.safeParse(value);
  if (!result.success) throw new Error('INVALID_MESSAGE');
  const scoped = !['auth.authenticate', 'session.create', 'session.list', 'agent.ping'].includes(result.data.type);
  if (scoped !== Boolean(result.data.sessionId)) throw new Error('INVALID_MESSAGE');
  return result.data;
}

export function createServerMessage(
  type: string,
  requestId: string,
  payload: Record<string, unknown>,
  sessionId?: string
): ServerMessage {
  return {
    version: PROTOCOL_VERSION,
    type,
    requestId: requestId || randomUUID(),
    ...(sessionId ? { sessionId } : {}),
    payload
  };
}
