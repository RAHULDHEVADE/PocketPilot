import { strict as assert } from 'node:assert';
import { test } from 'node:test';
import { compactReplay } from '../src/terminal/compact-replay';

test('4096 replay fragments preserve ANSI, Unicode, ordering and resume boundaries', () => {
  const input = Array.from({length:4096}, (_, i) => ({
    data: '\x1b[32mLine ' + (i + 500) + ' ✓\x1b[0m\r\n', seq: i + 500
  }));
  const result = [...compactReplay(input)];
  assert.ok(result.length > 1 && result.length < 10);
  assert.equal(result.at(-1)?.seq, 4595);
  assert.ok(result.every(r => Buffer.byteLength(r.data) <= 16384));
  const text = input.map(chunk => chunk.data).join('');
  assert.equal(result.map(chunk => chunk.data).join(''), text);
  const resume = [...compactReplay(input.filter(e => e.seq > result[0].seq))];
  assert.deepEqual(resume, result.slice(1));
  assert.deepEqual([...compactReplay([])], []);
  assert.deepEqual([...compactReplay([input[0], input[3]])], [input[0], input[3]]);
});
