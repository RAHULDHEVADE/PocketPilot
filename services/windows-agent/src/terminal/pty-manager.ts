import * as pty from 'node-pty';
import { randomUUID } from 'node:crypto';
import { PathPolicy } from '../security/path-policy';

export type ShellKind = 'powershell' | 'cmd';
export type TerminalSignal = 'SIGINT' | 'SIGTERM' | 'SIGBREAK';

export interface TerminalOutput {
  seq: number;
  data: string;
}

export interface ReplayResult {
  entries: TerminalOutput[];
  oldestSeq: number;
  latestSeq: number;
  truncated: boolean;
}

export interface TerminalProcess {
  readonly id: string;
  readonly pid: number;
  readonly process: pty.IPty;
  readonly cwd: string;
  readonly createdAt: number;
  readonly output: TerminalOutput[];
  readonly outputBytes: number;
  readonly latestSeq: number;
  readonly exited: boolean;
  onOutput(listener: (entry: TerminalOutput) => void): () => void;
  onExit(listener: (event: { exitCode: number; signal?: number }) => void): () => void;
  write(data: string): void;
  resize(cols: number, rows: number): void;
  signal(signal: TerminalSignal): void;
  replay(afterSeq?: number): ReplayResult;
  dispose(): void;
}

export interface PtyManagerOptions {
  pathPolicy: PathPolicy;
  maxSessions?: number;
  maxReplayBytes?: number;
}

class ManagedTerminal implements TerminalProcess {
  readonly id = randomUUID();
  get pid(): number { return this.process.pid; }
  readonly cwd: string;
  readonly createdAt = Date.now();
  readonly output: TerminalOutput[] = [];
  private bytes = 0;
  private sequence = 0;
  private hasExited = false;
  private readonly outputListeners = new Set<(entry: TerminalOutput) => void>();
  private readonly exitListeners = new Set<(event: { exitCode: number; signal?: number }) => void>();
  private readonly disposables: Array<{ dispose(): void }> = [];

  constructor(
    readonly process: pty.IPty,
    cwd: string,
    private readonly maxReplayBytes: number
  ) {
    this.cwd = cwd;
    this.disposables.push(process.onData(data => this.handleOutput(data)));
    this.disposables.push(process.onExit(event => {
      this.hasExited = true;
      for (const listener of this.exitListeners) listener(event);
    }));
  }

  get outputBytes(): number { return this.bytes; }
  get latestSeq(): number { return this.sequence; }
  get exited(): boolean { return this.hasExited; }

  onOutput(listener: (entry: TerminalOutput) => void): () => void {
    this.outputListeners.add(listener);
    return () => this.outputListeners.delete(listener);
  }

  onExit(listener: (event: { exitCode: number; signal?: number }) => void): () => void {
    this.exitListeners.add(listener);
    return () => this.exitListeners.delete(listener);
  }

  write(data: string): void {
    if (this.hasExited) throw new Error('TERMINAL_EXITED');
    if (typeof data !== 'string' || Buffer.byteLength(data,'utf8') > 16384 || data.includes('\0')) {
      throw new Error('INVALID_TERMINAL_INPUT');
    }
    this.process.write(data);
  }

  resize(cols: number, rows: number): void {
    if (this.hasExited) throw new Error('TERMINAL_EXITED');
    if (!Number.isInteger(cols) || cols < 20 || cols > 300 || !Number.isInteger(rows) || rows < 5 || rows > 120) {
      throw new Error('INVALID_TERMINAL_SIZE');
    }
    this.process.resize(cols, rows);
  }

  signal(signal: TerminalSignal): void {
    if (this.hasExited) throw new Error('TERMINAL_EXITED');
    if (signal === 'SIGINT') {
      this.process.write('\u0003');
      return;
    }
    if (signal === 'SIGBREAK') throw new Error('UNSUPPORTED_SIGNAL');
    this.process.kill();
  }

  replay(afterSeq = 0): ReplayResult {
    const oldestSeq = this.output[0]?.seq ?? this.sequence + 1;
    return {
      entries: this.output.filter(entry => entry.seq > afterSeq),
      oldestSeq,
      latestSeq: this.sequence,
      truncated: afterSeq < oldestSeq - 1
    };
  }

  dispose(): void {
    for (const disposable of this.disposables) disposable.dispose();
    this.outputListeners.clear();
    this.exitListeners.clear();
  }

  private handleOutput(data: string): void {
    const entry: TerminalOutput = { seq: ++this.sequence, data };
    this.output.push(entry);
    this.bytes += Buffer.byteLength(data, 'utf8');
    while (this.bytes > this.maxReplayBytes || this.output.length > 4096) {
      const removed = this.output.shift();
      if (removed) this.bytes -= Buffer.byteLength(removed.data, 'utf8');
    }
    for (const listener of this.outputListeners) listener(entry);
  }
}

export class PtyManager {
  private readonly terminals = new Map<string, ManagedTerminal>();
  private readonly maxSessions: number;
  private readonly maxReplayBytes: number;

  constructor(private readonly options: PtyManagerOptions) {
    this.maxSessions = options.maxSessions ?? 8;
    this.maxReplayBytes = options.maxReplayBytes ?? 1024 * 1024;
    if (this.maxSessions < 1 || this.maxSessions > 32) throw new Error('INVALID_SESSION_LIMIT');
    if (this.maxReplayBytes < 65536 || this.maxReplayBytes > 16 * 1024 * 1024) throw new Error('INVALID_REPLAY_LIMIT');
  }

  create(shell: ShellKind, cwd?: string): TerminalProcess {
    if (this.terminals.size >= this.maxSessions) {
      const expired = this.list().find(t => t.exited);
      if (expired) this.close(expired.id);
    }
    if (this.terminals.size >= this.maxSessions) throw new Error('SESSION_LIMIT_REACHED');
    const workingDirectory = this.options.pathPolicy.resolveWorkingDirectory(cwd);
    const environment = this.options.pathPolicy.buildEnvironment();
    const systemRoot = environment.SYSTEMROOT ?? 'C:\\Windows';
    const executable = shell === 'powershell'
      ? `${systemRoot}\\System32\\WindowsPowerShell\\v1.0\\powershell.exe`
      : `${systemRoot}\\System32\\cmd.exe`;
    const args = shell === 'powershell' ? ['-NoLogo', '-NoProfile'] : ['/D'];
    const process = pty.spawn(executable, args, {
      name: 'xterm-256color',
      cols: 120,
      rows: 35,
      cwd: workingDirectory,
      env: environment,
      useConpty: true,
      useConptyDll: false,
      conptyInheritCursor: false
    });
    const terminal = new ManagedTerminal(process, workingDirectory, this.maxReplayBytes);
    this.terminals.set(terminal.id, terminal);
    return terminal;
  }

  get(id: string): TerminalProcess | null {
    return this.terminals.get(id) ?? null;
  }

  close(id: string, force = false): boolean {
    const terminal = this.terminals.get(id);
    if (!terminal) return false;
    if (!terminal.exited) {
      if (!force) terminal.signal('SIGTERM');
      else terminal.process.kill();
    }
    terminal.dispose();
    this.terminals.delete(id);
    return true;
  }

  closeAll(): void {
    for (const id of this.terminals.keys()) this.close(id, true);
  }

  list(): TerminalProcess[] {
    return [...this.terminals.values()];
  }
}
