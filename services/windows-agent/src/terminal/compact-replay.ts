import type { TerminalOutput } from './pty-manager';

// The client resumes at the last complete sequence in each WebSocket frame.
// Never split a PTY entry or merge live data with historical output.
export function* compactReplay(entries: readonly TerminalOutput[]): Generator<TerminalOutput> {
  let data = '';
  let seq = 0;
  let size = 0;
  for (const entry of entries) {
    const bytes = Buffer.byteLength(entry.data);
    if (size && (bytes + size > 16 * 1024 || entry.seq !== seq + 1)) {
      yield { data, seq };
      data = '';
      size = 0;
    }
    data += entry.data;
    seq = entry.seq;
    size += bytes;
  }
  if (size) yield { data, seq };
}
