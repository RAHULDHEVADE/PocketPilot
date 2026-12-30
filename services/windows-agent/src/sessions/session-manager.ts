import { setTimeout as sleep } from 'node:timers/promises';
import { AgentDatabase, SessionRecord } from '../storage/database';
import { PtyManager, ShellKind, TerminalProcess, TerminalSignal } from '../terminal/pty-manager';

export interface SessionView {
  id: string;
  name: string;
  shell: ShellKind;
  cwd: string;
  pid: number | null;
  state: SessionRecord['state'];
  createdAt: number;
  updatedAt: number;
  exitCode: number | null;
  cols: number;
  rows: number;
}

export interface SessionCreateOptions {
  name: string;
  shell: ShellKind;
  cwd?: string;
}

export interface AttachResult {
  session: SessionView;
  terminal: TerminalProcess;
  replay: ReturnType<TerminalProcess['replay']>;
}

export class SessionManager {
  constructor(
    private readonly database: AgentDatabase,
    private readonly ptyManager: PtyManager
  ) {}

  async create(ownerDeviceId: string, options: SessionCreateOptions): Promise<SessionView> {
    this.validateName(options.name);
    if (options.shell !== 'powershell' && options.shell !== 'cmd') throw new Error('INVALID_SHELL');
    const terminal = this.ptyManager.create(options.shell, options.cwd);
    // Windows assigns a PID only after the ConPTY data pipe connects.
    const deadline = Date.now() + 10000;
    while (!terminal.pid && !terminal.exited && this.ptyManager.get(terminal.id) && Date.now() < deadline) {
      await sleep(20);
    }
    if (!terminal.pid || terminal.exited || !this.ptyManager.get(terminal.id)) {
      this.ptyManager.close(terminal.id, true);
      throw new Error('TERMINAL_START_FAILED');
    }
    const now = Date.now();
    const session: SessionRecord = {
      id: terminal.id,
      ownerDeviceId,
      name: options.name.trim(),
      shell: options.shell,
      cwd: terminal.cwd,
      pid: terminal.pid,
      state: 'running',
      createdAt: now,
      updatedAt: now,
      exitCode: null
    };
    try {
      this.database.createSession(session);
      let lastActivity = 0;
      terminal.onOutput(() => {
        const updatedAt = Date.now();
        if (updatedAt - lastActivity >= 2000) {
          lastActivity = updatedAt;
          this.database.updateSession(session.id, ownerDeviceId, {updatedAt});
        }
      });
      terminal.onExit(event => {
        this.database.updateSession(session.id, ownerDeviceId, {
          state: 'exited',
          pid: null,
          exitCode: event.exitCode,
          updatedAt: Date.now()
        });
      });
    } catch (error) {
      this.ptyManager.close(terminal.id, true);
      throw error;
    }
    this.database.addAuditEvent({ event: 'session.created', deviceId: ownerDeviceId, sessionId: session.id, metadata: { shell: options.shell } });
    return this.view(session);
  }

  createLocal(ownerDeviceId: string, options: SessionCreateOptions): Promise<SessionView> {
    return this.create(ownerDeviceId, options);
  }

  list(ownerDeviceId: string): SessionView[] {
    return this.database.listSessions(ownerDeviceId).map(session => this.view(session));
  }

  rename(ownerDeviceId: string, sessionId: string, name: string): SessionView {
    this.validateName(name);
    const session = this.requireOwned(ownerDeviceId, sessionId);
    if (session.state === 'lost') throw new Error('SESSION_LOST');
    const normalizedName = name.trim();
    this.database.updateSession(sessionId, ownerDeviceId, { name: normalizedName, updatedAt: Date.now() });
    this.database.addAuditEvent({ event: 'session.renamed', deviceId: ownerDeviceId, sessionId });
    return { ...this.view(session), name: normalizedName, updatedAt: Date.now() };
  }

  attach(ownerDeviceId: string, sessionId: string, afterSeq = 0): AttachResult {
    const session = this.requireOwned(ownerDeviceId, sessionId);
    if (session.state === 'lost') throw new Error('SESSION_LOST');
    const terminal = this.ptyManager.get(sessionId);
    if (!terminal) throw new Error('TERMINAL_UNAVAILABLE');
    return { session: this.view(session), terminal, replay: terminal.replay(afterSeq) };
  }

  detach(ownerDeviceId: string, sessionId: string): SessionView {
    return this.requireOwnedView(ownerDeviceId, sessionId);
  }

  input(ownerDeviceId: string, sessionId: string, data: string): void {
    this.requireOwned(ownerDeviceId, sessionId);
    this.requireTerminal(sessionId).write(data);
  }

  resize(ownerDeviceId: string, sessionId: string, cols: number, rows: number): void {
    this.requireOwned(ownerDeviceId, sessionId);
    this.requireTerminal(sessionId).resize(cols, rows);
    this.database.updateSession(sessionId, ownerDeviceId, {cols, rows});
  }

  signal(ownerDeviceId: string, sessionId: string, signal: TerminalSignal): void {
    this.requireOwned(ownerDeviceId, sessionId);
    this.requireTerminal(sessionId).signal(signal);
  }

  close(ownerDeviceId: string, sessionId: string): boolean {
    this.requireOwned(ownerDeviceId, sessionId);
    const closed = this.ptyManager.close(sessionId);
    if (closed) {
      this.database.updateSession(sessionId, ownerDeviceId, { state: 'exited', pid: null, updatedAt: Date.now() });
      this.database.addAuditEvent({ event: 'session.closed', deviceId: ownerDeviceId, sessionId });
    }
    return closed;
  }

  getTerminal(ownerDeviceId: string, sessionId: string): TerminalProcess {
    this.requireOwned(ownerDeviceId, sessionId);
    return this.requireTerminal(sessionId);
  }

  closeAll(): void {
    for (const device of this.database.listDevices()) {
      for (const session of this.database.listSessions(device.id)) {
        if (session.state==='running' && this.ptyManager.get(session.id)) this.close(device.id,session.id);
      }
    }
    this.ptyManager.closeAll();
  }

  private requireOwned(ownerDeviceId: string, sessionId: string): SessionRecord {
    const session = this.database.getSession(sessionId, ownerDeviceId);
    if (!session) throw new Error('SESSION_NOT_FOUND');
    return session;
  }

  private requireOwnedView(ownerDeviceId: string, sessionId: string): SessionView {
    return this.view(this.requireOwned(ownerDeviceId, sessionId));
  }

  private requireTerminal(sessionId: string): TerminalProcess {
    const terminal = this.ptyManager.get(sessionId);
    if (!terminal) throw new Error('TERMINAL_UNAVAILABLE');
    return terminal;
  }

  private validateName(name: string): void {
    if (typeof name !== 'string' || !name.trim() || name.trim().length > 64 || /[\u0000-\u001f]/.test(name)) {
      throw new Error('INVALID_SESSION_NAME');
    }
  }

  private view(session: SessionRecord): SessionView {
    return {
      id: session.id,
      name: session.name,
      shell: session.shell,
      cwd: session.cwd,
      pid: session.pid,
      state: session.state,
      createdAt: session.createdAt,
      updatedAt: session.updatedAt,
      cols: session.cols ?? 120, rows: session.rows ?? 35,
      exitCode: session.exitCode
    };
  }
}
