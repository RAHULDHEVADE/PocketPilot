import { rm } from 'node:fs/promises';
import { after, before, test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { WebSocket } from 'ws';
import { AgentDatabase } from '../src/storage/database';
import { PairingService } from '../src/security/pairing';
import { PathPolicy } from '../src/security/path-policy';
import { PtyManager } from '../src/terminal/pty-manager';
import { SessionManager } from '../src/sessions/session-manager';
import { AgentServer } from '../src/server/agent-server';
import { AgentConfig } from '../src/server/config';

const skip = process.platform !== 'win32';
const root = mkdtempSync(join(tmpdir(), 'pocketpilot-security-'));
let database: AgentDatabase;
let pairing: PairingService;
let sessions: SessionManager;
let server: AgentServer;
let port = 0;

const config: AgentConfig = {
  host: '127.0.0.1', port: 0, websocketPath: '/ws', maxConnections: 2,
  maxMessageBytes: 32768, authenticationTimeoutMs: 1500,
  heartbeatIntervalMs: 15000, heartbeatTimeoutMs: 10000,
  maxRequestsPerMinute: 240, maxAuthAttemptsPerMinute: 8, version: 'test'
};

function message(type: string, payload: Record<string, unknown>, sessionId?: string): string {
  return JSON.stringify({ version: 1, type, requestId: `security-${Date.now()}-${Math.random()}`, ...(sessionId ? { sessionId } : {}), payload });
}

function receive(socket: WebSocket, type: string): Promise<Record<string, unknown>> {
  return new Promise((resolve, reject) => {
    const timeout = setTimeout(() => reject(new Error(`Missing ${type}`)), 5000);
    const handler = (data: Buffer): void => {
      const parsed = JSON.parse(data.toString()) as Record<string, unknown>;
      if (parsed.type !== type && parsed.type !== 'terminal.error') return;
      clearTimeout(timeout);
      socket.off('message', handler);
      resolve(parsed);
    };
    socket.on('message', handler);
  });
}

function connect(): Promise<WebSocket> {
  return new Promise((resolve, reject) => {
    const socket = new WebSocket(`ws://127.0.0.1:${port}/ws`);
    socket.once('open', () => resolve(socket));
    socket.once('error', reject);
  });
}

function close(socket: WebSocket): Promise<void> {
  return new Promise(resolve => {
    if (socket.readyState === WebSocket.CLOSED) return resolve();
    socket.once('close', () => resolve());
    socket.close();
  });
}

before(async () => {
  if (skip) return;
  database = new AgentDatabase(join(root, 'security.sqlite'));
  pairing = new PairingService(database);
  const policy = new PathPolicy(root);
  const pty = new PtyManager({ pathPolicy: policy, maxSessions: 3 });
  sessions = new SessionManager(database, pty);
  server = new AgentServer({ config, database, pairing, sessions });
  await server.start();
  const address = server['httpServer'].address();
  assert.ok(address && typeof address !== 'string');
  port = address.port;
});

after(async () => {
  if (!skip) {
    await server.stop();
    database.close();
  }
  await rm(root, { recursive: true, force: true, maxRetries: 12, retryDelay: 100 });
});

test('rejects browser Origin headers during WebSocket upgrade', { skip }, async () => {
  const result = await new Promise<{ status: number }>((resolve, reject) => {
    const socket = new WebSocket(`ws://127.0.0.1:${port}/ws`, { origin: 'https://example.invalid' });
    socket.once('unexpected-response', (_request, response) => {
      resolve({ status: response.statusCode ?? 0 });
      socket.terminate();
    });
    socket.once('open', () => reject(new Error('Browser Origin was accepted')));
    socket.once('error', () => undefined);
  });
  assert.equal(result.status, 403);
});

test('enforces per-device session isolation over real WebSockets', { skip }, async () => {
  const first = pairing.createCode();
  const second = pairing.createCode();
  const deviceA = pairing.pair(first.code, 'Device A');
  const deviceB = pairing.pair(second.code, 'Device B');
  assert.ok(deviceA && deviceB);

  const socketA = await connect();
  const authA = receive(socketA, 'auth.success');
  socketA.send(message('auth.authenticate', { token: deviceA.token }));
  await authA;

  const socketB = await connect();
  const authB = receive(socketB, 'auth.success');
  socketB.send(message('auth.authenticate', { token: deviceB.token }));
  await authB;

  const createdPromise = receive(socketA, 'session.created');
  socketA.send(message('session.create', { name: 'Owner A', shell: 'powershell' }));
  const created = await createdPromise;
  const session = (created.payload as Record<string, unknown>).session as { id: string };

  const deniedPromise = receive(socketB, 'terminal.error');
  socketB.send(message('session.attach', {}, session.id));
  const denied = await deniedPromise;
  assert.equal((denied.payload as Record<string, unknown>).code, 'SESSION_NOT_FOUND');

  await close(socketA);
  await close(socketB);
});

test('rejects WebSocket paths other than the configured endpoint', { skip }, async () => {
  const status = await new Promise<number>((resolve, reject) => {
    const socket = new WebSocket(`ws://127.0.0.1:${port}/other`);
    socket.once('unexpected-response', (_request, response) => {
      resolve(response.statusCode ?? 0);
      socket.terminate();
    });
    socket.once('open', () => reject(new Error('Unexpected path accepted')));
    socket.once('error', () => undefined);
  });
  assert.equal(status, 404);
});
