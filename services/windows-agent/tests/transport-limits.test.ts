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
const root = mkdtempSync(join(tmpdir(), 'pocketpilot-transport-'));
let database: AgentDatabase;
let server: AgentServer;
let port = 0;

const config: AgentConfig = {
  host: '127.0.0.1', port: 0, websocketPath: '/ws', maxConnections: 2,
  maxMessageBytes: 1024, authenticationTimeoutMs: 1200,
  heartbeatIntervalMs: 15000, heartbeatTimeoutMs: 30000,
  maxRequestsPerMinute: 240, maxAuthAttemptsPerMinute: 8, version: 'test'
};

function connect(): Promise<WebSocket> {
  return new Promise((resolve, reject) => {
    const socket = new WebSocket(`ws://127.0.0.1:${port}/ws`);
    socket.once('open', () => resolve(socket));
    socket.once('error', reject);
  });
}

function closed(socket: WebSocket, timeoutMs = 5000): Promise<number> {
  return new Promise((resolve, reject) => {
    const timeout = setTimeout(() => reject(new Error('Expected WebSocket closure')), timeoutMs);
    socket.once('close', code => {
      clearTimeout(timeout);
      resolve(code);
    });
  });
}

before(async () => {
  if (skip) return;
  database = new AgentDatabase(join(root, 'transport.sqlite'));
  const pairing = new PairingService(database);
  const pty = new PtyManager({ pathPolicy: new PathPolicy(root), maxSessions: 2 });
  const sessions = new SessionManager(database, pty);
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
  rmSync(root, { recursive: true, force: true });
});

test('unauthenticated connection is closed after the authentication deadline', { skip }, async () => {
  const socket = await connect();
  const result = closed(socket, 4000);
  const code = await result;
  assert.equal(code, 1008);
});

test('binary WebSocket frames are rejected', { skip }, async () => {
  const socket = await connect();
  const result = closed(socket);
  socket.send(Buffer.from([0x00, 0x01, 0x02]));
  assert.equal(await result, 1003);
});

test('oversized WebSocket messages are rejected', { skip }, async () => {
  const socket = await connect();
  const result = closed(socket);
  socket.send('x'.repeat(4096));
  assert.equal(await result, 1009);
});

test('connection cap rejects a third simultaneous WebSocket connection', { skip }, async () => {
  const first = await connect();
  const second = await connect();
  const third = await new Promise<WebSocket>((resolve, reject) => {
    const socket = new WebSocket(`ws://127.0.0.1:${port}/ws`);
    socket.once('open', () => resolve(socket));
    socket.once('unexpected-response', (_request, response) => {
      assert.equal(response.statusCode, 503);
      response.resume();
      socket.once('close', () => resolve(socket));
      socket.terminate();
    });
    socket.once('error', error => { if (socket.readyState === WebSocket.OPEN) reject(error); });
  });
  assert.equal(third.readyState, WebSocket.CLOSED);
  await Promise.all([first, second].map(socket => new Promise<void>(resolve => {
    socket.once('close', () => resolve());
    socket.close();
  })));
});
