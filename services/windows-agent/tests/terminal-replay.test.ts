import { rm } from 'node:fs/promises';
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { PathPolicy } from '../src/security/path-policy';
import { PtyManager } from '../src/terminal/pty-manager';

const skip = process.platform !== 'win32';

test('real ConPTY retains bounded output and reports replay truncation', { skip }, async () => {
  const root = mkdtempSync(join(tmpdir(), 'pocketpilot-replay-'));
  const manager = new PtyManager({ pathPolicy: new PathPolicy(root), maxSessions: 1, maxReplayBytes: 65536 });
  try {
    const terminal = manager.create('powershell');
    const marker = 'POCKETPILOT_REPLAY_FINISHED';
    const completion = new Promise<void>((resolve, reject) => {
      const timeout = setTimeout(() => reject(new Error('PTY output timeout')), 20000);
      const detach = terminal.onOutput(entry => {
        if (entry.data.includes(marker)) {
          clearTimeout(timeout);
          detach();
          resolve();
        }
      });
    });
    terminal.write("1..3000 | ForEach-Object { Write-Output ('POCKETPILOT_REPLAY_LINE_' + $_ + '_XXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX') }; Write-Output ('POCKETPILOT_REPLAY_' + 'FINISHED')\r");
    await completion;
    const replay = terminal.replay(0);
    assert.ok(replay.latestSeq > 0);
    assert.ok(replay.entries.length > 0);
    assert.equal(replay.truncated, true);
    assert.ok(terminal.outputBytes <= 65536);
    assert.ok(replay.oldestSeq > 1);
  } finally {
    manager.closeAll();
  await rm(root, { recursive: true, force: true, maxRetries: 12, retryDelay: 100 });
  }
});
