import { test } from 'node:test';
import assert from 'node:assert/strict';
import { generateSecret, generateDeviceToken, generatePairingCode, hashSecret, verifySecret } from '../src/security/crypto';
import { RateLimiter } from '../src/security/rate-limiter';
import { parseClientMessage } from '../src/protocol/messages';

test('secret generation uses high-entropy URL-safe values and verifies hashes', () => {
  const token = generateDeviceToken();
  const code = generatePairingCode();
  assert.match(token, /^[A-Za-z0-9_-]+$/);
  assert.match(code, /^[A-Za-z0-9_-]+$/);
  assert.equal(token.length >= 40, true);
  assert.equal(verifySecret(token, hashSecret(token)), true);
  assert.equal(verifySecret('wrong', hashSecret(token)), false);
  assert.equal(verifySecret(token, 'invalid'), false);
  assert.throws(() => generateSecret(8));
});

test('rate limiter enforces limits and expires buckets', () => {
  const limiter = new RateLimiter({ limit: 2, windowMs: 1000 });
  assert.equal(limiter.consume('client', 1000), true);
  assert.equal(limiter.consume('client', 1001), true);
  assert.equal(limiter.consume('client', 1002), false);
  assert.equal(limiter.consume('client', 2000), true);
  limiter.reset('client');
  assert.equal(limiter.consume('client', 2001), true);
});

test('protocol rejects invalid versions, extra fields, malformed payloads and invalid auth combinations', () => {
  const valid = { version: 1, type: 'session.list', requestId: 'test-1', payload: {} };
  assert.equal(parseClientMessage(JSON.stringify(valid)).type, 'session.list');
  assert.throws(() => parseClientMessage(JSON.stringify({ ...valid, version: 2 })));
  assert.throws(() => parseClientMessage(JSON.stringify({ ...valid, unexpected: true })));
  assert.throws(() => parseClientMessage(JSON.stringify({ ...valid, payload: { unexpected: true } })));
  assert.throws(() => parseClientMessage(JSON.stringify({
    version: 1,
    type: 'auth.authenticate',
    requestId: 'test-2',
    payload: { token: 'token-value-that-is-long-enough-for-schema', pairingCode: 'another-code', deviceName: 'Phone' }
  })));
  assert.throws(() => parseClientMessage('{invalid json'));
});
