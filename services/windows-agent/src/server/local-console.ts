import * as readline from 'node:readline';
import { stdin, stdout } from 'node:process';
import { PairingService } from '../security/pairing';
import { AgentDatabase } from '../storage/database';
import { SessionManager } from '../sessions/session-manager';
import { AgentServer } from './agent-server';
import { ShellKind, TerminalProcess } from '../terminal/pty-manager';

export interface LocalConsoleDependencies {
  database: AgentDatabase;
  pairing: PairingService;
  sessions: SessionManager;
  server: AgentServer;
}

export class LocalConsole {
  private terminal!: readline.Interface;
  private detachExit: (()=>void) | null = null;
  private selectedDeviceId: string | null = null;
  private attachedTerminal: TerminalProcess | null = null;
  private detachOutput: (() => void) | null = null;
  private detaching = false;
  private stopped = false;

  constructor(private readonly dependencies: LocalConsoleDependencies) {}

  start(): void {
    stdout.write('\nPocketPilot local console. Type help for commands.\n');
    this.prompt();
  }

  private prompt(): void {
    this.terminal = readline.createInterface({ input: stdin, output: stdout, prompt: 'PocketPilot> ' });
    this.terminal.on('line', line => {
      void this.execute(line.trim()).catch(error => {
        const message = error instanceof Error ? error.message : 'COMMAND_FAILED';
        stdout.write(`Error: ${message}\n`);
      }).finally(() => {
        if (!this.stopped && !this.attachedTerminal) this.terminal.prompt();
      });
    });
    this.terminal.on('close', () => {
      if (!this.stopped && !this.attachedTerminal) void this.stop();
    });
    this.terminal.prompt();
  }

  async stop(): Promise<void> {
    if (this.stopped) return;
    this.stopped = true;
    this.detachLocal();
    this.terminal.close();
    await this.dependencies.server.stop();
    this.dependencies.database.close();
  }

  private async execute(line: string): Promise<void> {
    if (!line) return;
    const [command, ...args] = line.split(/\s+/);
    switch (command.toLowerCase()) {
      case 'help':
        stdout.write('Commands: pair, devices, use <device-id>, revoke <device-id>, status, open <powershell|cmd> [name] [cwd], sessions, attach <session-id>, close <session-id>, stop, help\n');
        return;
      case 'pair': {
        const result = this.dependencies.pairing.createCode();
        stdout.write(`Pairing code (single use, expires ${new Date(result.expiresAt).toLocaleTimeString()}):\n${result.code}\n`);
        return;
      }
      case 'devices': {
        const devices = this.dependencies.pairing.listDevices();
        if (!devices.length) stdout.write('No paired devices.\n');
        for (const device of devices) {
          stdout.write(`${device.id} | ${device.name} | ${device.revokedAt ? 'REVOKED' : 'active'} | last seen ${new Date(device.lastSeenAt).toLocaleString()}\n`);
        }
        return;
      }
      case 'use': {
        const id = args[0];
        if (!id) throw new Error('DEVICE_ID_REQUIRED');
        const device = this.dependencies.pairing.listDevices().find(item => item.id === id && !item.revokedAt);
        if (!device) throw new Error('ACTIVE_DEVICE_NOT_FOUND');
        this.selectedDeviceId = id;
        stdout.write(`Local sessions will be owned by ${device.name} (${id}).\n`);
        return;
      }
      case 'revoke': {
        const id = args[0];
        if (!id) throw new Error('DEVICE_ID_REQUIRED');
        if (!this.dependencies.pairing.revoke(id)) throw new Error('DEVICE_NOT_FOUND_OR_ALREADY_REVOKED');
        this.dependencies.server.disconnectDevice(id);
        if (this.selectedDeviceId === id) this.selectedDeviceId = null;
        stdout.write('Device revoked and active connections disconnected.\n');
        return;
      }
      case 'status':
        stdout.write(`${JSON.stringify(this.dependencies.server.status(), null, 2)}\n`);
        stdout.write(`Selected local session owner: ${this.selectedDeviceId ?? 'none'}\n`);
        return;
      case 'sessions': {
        for (const s of this.dependencies.sessions.list(this.requireOwner())) {
          stdout.write(s.id+' | '+s.state+' | '+s.shell+' | '+s.name+'\n');
        }
        return;
      }
      case 'close': {
        if(!args[0]) throw new Error('SESSION_ID_REQUIRED');
        this.dependencies.sessions.close(this.requireOwner(),args[0]);
        return;
      }
      case 'open': {
        const shell = args[0] as ShellKind | undefined;
        if (shell !== 'powershell' && shell !== 'cmd') throw new Error('USAGE: open <powershell|cmd> [name] [cwd]');
        const owner = this.requireOwner();
        const name = args[1] ?? `${shell} local`;
        const cwd = args.slice(2).join(' ') || undefined;
        const session = await this.dependencies.sessions.createLocal(owner, { name, shell, cwd });
        stdout.write(`Created ${session.shell} session ${session.id}, PID ${session.pid}, owner ${owner}.\n`);
        return;
      }
      case 'attach': {
        const id = args[0];
        if (!id) throw new Error('SESSION_ID_REQUIRED');
        const owner = this.requireOwner();
        const result = this.dependencies.sessions.attach(owner, id);
        if (result.terminal.exited) throw new Error('TERMINAL_EXITED');
        if (result.replay.truncated) stdout.write('Earlier output truncated.\n');
        this.attachLocal(result.terminal, result.replay.entries);
        return;
      }
      case 'detach':
        if (!this.attachedTerminal) throw new Error('NOT_ATTACHED');
        this.detachLocal();
        return;
      case 'stop':
        await this.stop();
        return;
      default:
        stdout.write('Unknown command. Type help.\n');
    }
  }

  private requireOwner(): string {
    if (this.selectedDeviceId) {
      const device = this.dependencies.pairing.listDevices().find(item => item.id === this.selectedDeviceId && !item.revokedAt);
      if (device) return device.id;
      this.selectedDeviceId = null;
    }
    throw new Error('SELECT_DEVICE_FIRST: use <device-id>');
  }

  private attachLocal(terminal: TerminalProcess, replay: Array<{ seq: number; data: string }>): void {
    if (this.attachedTerminal) throw new Error('ALREADY_ATTACHED');
    this.attachedTerminal = terminal;
    this.detaching = false;
    this.terminal.close();
    this.detachExit = terminal.onExit(() => this.detachLocal());
    stdout.write(`\nAttached to ${terminal.id}. Ctrl+] detaches; Ctrl+C is sent to the shell.\n`);
    for (const entry of replay) stdout.write(entry.data);
    this.detachOutput = terminal.onOutput(entry => stdout.write(entry.data));

    if (stdin.isTTY && typeof stdin.setRawMode === 'function') stdin.setRawMode(true);
    stdin.resume();
    const onData = (chunk: Buffer): void => {
      if (this.detaching || !this.attachedTerminal) return;
      for (const byte of Buffer.from(chunk)) {
        if (byte === 0x1d) {
          this.detachLocal();
          return;
        }
      }
      try {
        this.attachedTerminal.write(chunk.toString('utf8'));
      } catch {
        this.detachLocal();
      }
    };
    stdin.on('data', onData);
    this.detachInput = () => stdin.off('data', onData);
    this.resizeHandler = () => {
      if (!this.attachedTerminal || !stdout.isTTY) return;
      const cols = Math.max(20, Math.min(300, stdout.columns || 120));
      const rows = Math.max(5, Math.min(120, stdout.rows || 35));
      try {
        this.attachedTerminal.resize(cols, rows);
      } catch {
        this.detachLocal();
      }
    };
    stdout.on('resize', this.resizeHandler);
    this.resizeHandler();
  }

  private detachInput: (() => void) | null = null;
  private resizeHandler: (() => void) | null = null;

  private detachLocal(): void {
    if (!this.attachedTerminal || this.detaching) return;
    this.detaching = true;
    this.detachExit?.();
    this.detachExit=null;
    this.detachOutput?.();
    this.detachInput?.();
    if (this.resizeHandler) stdout.off('resize', this.resizeHandler);
    this.detachOutput = null;
    this.detachInput = null;
    this.resizeHandler = null;
    this.attachedTerminal = null;
    if (stdin.isTTY && typeof stdin.setRawMode === 'function') stdin.setRawMode(false);
    stdout.write('\nBack at the PocketPilot console.\n');
    if (!this.stopped) this.prompt();
  }
}
