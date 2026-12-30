import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { AgentDatabase } from '../src/storage/database';
import { hashSecret } from '../src/security/crypto';

test('SQLite stores token hashes, isolates session ownership and marks interrupted sessions lost', () => {
  const directory = mkdtempSync(join(tmpdir(), 'pocketpilot-storage-'));
  const path = join(directory, 'test.sqlite');
  try {
    const database = new AgentDatabase(path);
    const token = 'integration-token-with-enough-randomness';
    const device = database.addDevice('device-a', 'Phone A', hashSecret(token));
    database.addDevice('device-b', 'Phone B', hashSecret('second-integration-token-with-entropy'));
    const now = Date.now();
    database.createSession({
      id: 'session-a', ownerDeviceId: device.id, name: 'Shell', shell: 'powershell',
      cwd: '.', pid: 1234, state: 'running', createdAt: now, updatedAt: now, exitCode: null
    });
    assert.ok(database.getSession('session-a', 'device-a'));
    assert.equal(database.getSession('session-a', 'device-b'), null);
    assert.equal(database.listSessions('device-b').length, 0);
    assert.equal(database.authenticateDevice(hashSecret(token))?.id, 'device-a');
    database.close();

    const restarted = new AgentDatabase(path);
    try {
      assert.equal(restarted.getSession('session-a','device-a')?.state,'running');
      restarted.markInterrupted();
      const recovered = restarted.getSession('session-a', 'device-a');
      assert.ok(recovered);
      assert.equal(recovered.state, 'lost');
      assert.equal(recovered.pid, null);
      assert.equal(restarted.revokeDevice('device-a'), true);
      assert.equal(restarted.authenticateDevice(hashSecret(token)), null);
    } finally {
      restarted.close();
    }
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});
