import { rm } from 'node:fs/promises';
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, mkdirSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { AgentDatabase } from '../src/storage/database';
import { PathPolicy } from '../src/security/path-policy';
import { PtyManager } from '../src/terminal/pty-manager';
import { SessionManager } from '../src/sessions/session-manager';
import { hashSecret } from '../src/security/crypto';

const skip = process.platform !== 'win32';

test('session manager enforces ownership and preserves running PTYs after detach', { skip }, async () => {
  const root = mkdtempSync(join(tmpdir(), 'pocketpilot-session-'));
  const database = new AgentDatabase(join(root, 'sessions.sqlite'));
  try {
    mkdirSync(join(root, 'work'));
    database.addDevice('owner-a', 'Owner A', hashSecret('owner-a-token-with-sufficient-entropy'));
    database.addDevice('owner-b', 'Owner B', hashSecret('owner-b-token-with-sufficient-entropy'));
    const pty = new PtyManager({ pathPolicy: new PathPolicy(root), maxSessions: 2 });
    const manager = new SessionManager(database, pty);
    const session = await manager.create('owner-a', { name: 'Owned shell', shell: 'powershell', cwd: 'work' });
    assert.ok(session.pid && session.pid > 0);
    assert.throws(() => manager.attach('owner-b', session.id), /SESSION_NOT_FOUND/);
    assert.throws(() => manager.rename('owner-b', session.id, 'Stolen'), /SESSION_NOT_FOUND/);
    assert.throws(() => manager.input('owner-b', session.id, 'whoami\r'), /SESSION_NOT_FOUND/);
    assert.throws(() => manager.resize('owner-b', session.id, 100, 30), /SESSION_NOT_FOUND/);
    assert.throws(() => manager.signal('owner-b', session.id, 'SIGINT'), /SESSION_NOT_FOUND/);
    assert.throws(() => manager.close('owner-b', session.id), /SESSION_NOT_FOUND/);
    const attached = manager.attach('owner-a', session.id);
    const pid = attached.terminal.pid;
    manager.detach('owner-a', session.id);
    assert.equal(manager.getTerminal('owner-a', session.id).pid, pid);
    assert.equal(manager.list('owner-b').length, 0);
    assert.equal(manager.close('owner-a', session.id), true);
  } finally {
    database.close();
  await rm(root, { recursive: true, force: true, maxRetries: 12, retryDelay: 100 });
  }
});
