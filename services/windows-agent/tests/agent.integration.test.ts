import { rm } from 'node:fs/promises';
import { after, before, test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, rmSync, realpathSync, symlinkSync, mkdirSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { WebSocket } from 'ws';
import { randomUUID } from 'node:crypto';
import { AgentDatabase } from '../src/storage/database';
import { hashSecret } from '../src/security/crypto';
import { PairingService } from '../src/security/pairing';
import { PathPolicy } from '../src/security/path-policy';
import { PtyManager } from '../src/terminal/pty-manager';
import { SessionManager } from '../src/sessions/session-manager';
import { AgentServer } from '../src/server/agent-server';
import { AgentConfig } from '../src/server/config';

const windowsOnly = process.platform !== 'win32';
const root = mkdtempSync(join(tmpdir(), 'pocketpilot-agent-'));
const databasePath = join(root, 'agent-test.sqlite');
const workDirectory = join(root, 'work');
mkdirSync(workDirectory);

const config: AgentConfig = {
  host: '127.0.0.1',
  port: 0,
  websocketPath: '/ws',
  maxConnections: 5,
  maxMessageBytes: 32768,
  authenticationTimeoutMs: 3000,
  heartbeatIntervalMs: 15000,
  heartbeatTimeoutMs: 10000,
  maxRequestsPerMinute: 240,
  maxAuthAttemptsPerMinute: 8,
  version: '1.0.0-test'
};

let database: AgentDatabase;
let pairing: PairingService;
let ptyManager: PtyManager;
let sessions: SessionManager;
let server: AgentServer;
let port = 0;

interface Message {
  version: number;
  type: string;
  requestId: string;
  sessionId?: string;
  payload: Record<string, unknown>;
}

function envelope(type: string, payload: Record<string, unknown>, sessionId?: string): string {
  return JSON.stringify({ version: 1, type, requestId: randomUUID(), ...(sessionId ? { sessionId } : {}), payload });
}

function connect(): Promise<WebSocket> {
  return new Promise((resolve, reject) => {
    const socket = new WebSocket(`ws://127.0.0.1:${port}/ws`);
    socket.once('open', () => resolve(socket));
    socket.once('error', reject);
  });
}

function nextMessage(socket: WebSocket, predicate: (message: Message) => boolean, timeoutMs = 15000): Promise<Message> {
  const caller = new Error('No matching WebSocket response');
  return new Promise((resolve, reject) => {
    const timeout = setTimeout(() => {
      socket.off('message', onMessage);
      reject(caller);
    }, timeoutMs);
    const onMessage = (data: Buffer): void => {
      let message: Message;
      try {
        message = JSON.parse(data.toString()) as Message;
      } catch {
        return;
      }
      if (!predicate(message)) return;
      clearTimeout(timeout);
      socket.off('message', onMessage);
      resolve(message);
    };
    socket.on('message', onMessage);
  });
}

function closeSocket(socket: WebSocket): Promise<void> {
  return new Promise(resolve => {
    if (socket.readyState === WebSocket.CLOSED) return resolve();
    socket.once('close', () => resolve());
    socket.close();
  });
}

function send(socket: WebSocket, type: string, payload: Record<string, unknown>, sessionId?: string): void {
  socket.send(envelope(type, payload, sessionId));
}

async function authenticate(socket: WebSocket, token: string): Promise<Message> {
  const response = nextMessage(socket, message => message.type === 'auth.success' || message.type === 'auth.failure');
  send(socket, 'auth.authenticate', { token });
  const result = await response;
  assert.equal(result.type, 'auth.success', 'Device authentication must succeed');
  return result;
}

before(async () => {
  if (windowsOnly) return;
  database = new AgentDatabase(databasePath);
  pairing = new PairingService(database);
  ptyManager = new PtyManager({ pathPolicy: new PathPolicy(root), maxSessions: 4, maxReplayBytes: 262144 });
  sessions = new SessionManager(database, ptyManager);
  server = new AgentServer({ config, database, pairing, sessions });
  await server.start();
  const address = server['httpServer'].address();
  assert.ok(address && typeof address !== 'string');
  port = address.port;
});

after(async () => {
  if (!windowsOnly) {
    await server.stop();
    database.close();
  }
  await rm(root, { recursive: true, force: true, maxRetries: 12, retryDelay: 100 });
});

test('real ConPTY and WebSocket lifecycle: pair, create, interact, reconnect, replay and revoke', { skip: windowsOnly }, async () => {
  const code = pairing.createCode();
  const paired = pairing.pair(code.code, 'Integration phone');
  assert.ok(paired);
  assert.ok(paired.token.length >= 40);

  const socket = await connect();
  await authenticate(socket, paired.token);

  const createdPromise = nextMessage(socket, message => message.type === 'session.created');
  send(socket, 'session.create', { name: 'Integration shell', shell: 'powershell', cwd: 'work' });
  const created = await createdPromise;
  const session = created.payload.session as { id: string; pid: number; state: string };
  assert.ok(session.id);
  assert.ok(session.pid > 0);
  assert.equal(session.state, 'running');

  const attachedPromise = nextMessage(socket, message => message.type === 'session.attached');
  send(socket, 'session.attach', {}, session.id);
  await attachedPromise;

  const marker = `POCKETPILOT_${Date.now()}`;
  const outputPromise = nextMessage(socket, message => message.type === 'terminal.output' && String(message.payload.data).includes(marker));
  send(socket, 'terminal.input', { data: `Write-Output ('POCKET'+'${marker.slice(6)}')\r` }, session.id);
  const output = await outputPromise;
  assert.ok(Number(output.payload.seq) > 0);

  await closeSocket(socket);
  const reconnect = await connect();
  const auth = await authenticate(reconnect, paired.token);
  assert.equal(auth.payload.compactReplay, true);

  const attachAgain = nextMessage(reconnect, message => message.type === 'session.attached');
  const replayedOutput = nextMessage(reconnect, message => message.type === 'terminal.output' && String(message.payload.data).includes(marker));
  send(reconnect, 'session.attach', { afterSeq: 0, compactReplay: true }, session.id);
  const reattached = await attachAgain;
  const replay = await replayedOutput;
  assert.ok(Number(replay.payload.seq) > 0);
  assert.equal((reattached.payload.session as { pid: number }).pid, session.pid);
  const continued = nextMessage(reconnect, m => m.type === 'terminal.output' && String(m.payload.data).includes('REJOINED_' + session.pid));
  send(reconnect, 'terminal.resize', {cols: 90, rows: 27}, session.id);
  send(reconnect, 'terminal.input', { data: "Write-Output ('REJOINED_' + $PID)\r" }, session.id);
  await continued;

  const listedPromise = nextMessage(reconnect, message => message.type === 'session.list.result');
  send(reconnect, 'session.list', {});
  const listed = await listedPromise;
  const entries = listed.payload.sessions as Array<{ id: string }>;
  assert.ok(entries.some(item => item.id === session.id));

  assert.equal(pairing.revoke(paired.device.id), true);
  server.disconnectDevice(paired.device.id);
  await new Promise<void>(resolve => {
    if (reconnect.readyState === WebSocket.CLOSED) return resolve();
    reconnect.once('close', () => resolve());
  });
  assert.equal(pairing.authenticate(paired.token), null);
});

test('real ConPTY rejects working directories escaping through symlinks', { skip: windowsOnly }, () => {
  const outside = mkdtempSync(join(tmpdir(), 'pocketpilot-outside-'));
  const link = join(root, 'escape-link');
  try {
    symlinkSync(realpathSync(outside), link, 'junction');
    const policy = new PathPolicy(root);
    assert.throws(() => policy.resolveWorkingDirectory('escape-link'), /CWD_OUTSIDE_AGENT_ROOT/);
    assert.throws(() => policy.resolveWorkingDirectory('..'), /CWD_OUTSIDE_AGENT_ROOT/);
    assert.equal(policy.resolveWorkingDirectory('work'), realpathSync(workDirectory));
  } finally {
    rmSync(outside, { recursive: true, force: true });
  }
});

test('pairing codes are single-use and expire', { skip: windowsOnly }, () => {
  const freshDatabase = new AgentDatabase(join(root, 'pairing-test.sqlite'));
  try {
    const service = new PairingService(freshDatabase, 1000);
    const code = service.createCode();
    assert.ok(service.pair(code.code, 'Phone'));
    assert.equal(service.pair(code.code, 'Second phone'), null);
    const expired = service.createCode();
    freshDatabase.database.prepare('UPDATE pairing_codes SET expires_at = ? WHERE code_hash = ?').run(Date.now() - 1, hashSecret(expired.code));
    assert.equal(service.pair(expired.code, 'Late phone'), null);
  } finally {
    freshDatabase.close();
  }
});

test('authentication is mandatory and rejected credentials do not expose a shell', { skip: windowsOnly }, async () => {
  for (const [type,payload] of [
    ['auth.authenticate',{token:'x'.repeat(43)}],
    ['session.create',{shell:'powershell',name:'forbidden'}]
  ] as const) {
    const client = await connect();
    const failure=nextMessage(client, m=>m.type==='auth.failure');
    send(client,type,payload);
    assert.equal((await failure).payload.code,type==='session.create'?'AUTH_REQUIRED':'INVALID_CREDENTIALS');
    await closeSocket(client);
  }
});

test('two live terminals keep independent state, sizes and owners', {skip:windowsOnly}, async ()=>{
  const paired=pairing.pair(pairing.createCode().code,'Two shells')!;
  const ps=await sessions.create(paired.device.id,{name:'PS',shell:'powershell'});
  const cmd=await sessions.create(paired.device.id,{name:'CMD',shell:'cmd'});
  try {
    const client=await connect();
    await authenticate(client,paired.token);
    const run=async(id:string,command:string,expected:string)=>{
      const attached=nextMessage(client,m=>m.type==='session.attached'&&m.sessionId===id);
      send(client,'session.attach',{},id);
      await attached;
      const done=nextMessage(client,m=>m.type==='terminal.output' && m.sessionId===id && String(m.payload.data).includes(expected));
      send(client,'terminal.input',{data:command+'\r'},id);
      await done;
    };
    assert.notEqual(ps.pid,cmd.pid);
    await run(ps.id,"$x=328; Write-Output ('first_'+$x)",'first_328');
    await run(cmd.id,'set /a 7143*9','64287');
    await run(ps.id,"Write-Output ('still_'+$x)",'still_328');
    sessions.resize(paired.device.id,ps.id,81,25);
    assert.equal(sessions.list(paired.device.id).find(s=>s.id===ps.id)?.cols,81);
    assert.equal(sessions.list(paired.device.id).find(s=>s.id===cmd.id)?.cols,120);
    await closeSocket(client);
  } finally {
    sessions.close(paired.device.id,ps.id);
    sessions.close(paired.device.id,cmd.id);
  }
});
