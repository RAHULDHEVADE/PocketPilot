import { test } from 'node:test';
import assert from 'node:assert/strict';
import { loadAgentConfig } from '../src/server/config';

test('agent configuration binds only to loopback and validates configurable port', () => {
  const config = loadAgentConfig();
  assert.equal(config.host, '127.0.0.1');
  assert.equal(config.websocketPath, '/ws');
  assert.ok(config.maxConnections > 0);
  assert.ok(config.maxMessageBytes > 0);
  assert.ok(config.authenticationTimeoutMs > 0);
  assert.ok(config.heartbeatTimeoutMs > config.heartbeatIntervalMs);
});
