import { mkdirSync } from 'node:fs';
import { join } from 'node:path';
import { DatabaseSync } from 'node:sqlite';

export interface DeviceRecord {
  id: string;
  name: string;
  createdAt: number;
  lastSeenAt: number;
  revokedAt: number | null;
}

export interface SessionRecord {
  id: string;
  ownerDeviceId: string;
  name: string;
  shell: 'powershell' | 'cmd';
  cwd: string;
  pid: number | null;
  state: 'running' | 'exited' | 'lost';
  createdAt: number;
  updatedAt: number;
  exitCode: number | null;
  cols?: number;
  rows?: number;
}

export interface AuditRecord {
  event: string;
  deviceId?: string;
  sessionId?: string;
  metadata?: Record<string, string | number | boolean | null>;
}

export class AgentDatabase {
  readonly database: DatabaseSync;

  constructor(databasePath?: string) {
    const root = join(process.env.LOCALAPPDATA || join(process.env.USERPROFILE || '.', 'AppData', 'Local'), 'PocketPilot');
    if (!databasePath) mkdirSync(root, { recursive: true });
    this.database = new DatabaseSync(databasePath ?? join(root, 'agent.sqlite'));
    this.database.exec('PRAGMA journal_mode = WAL; PRAGMA foreign_keys = ON; PRAGMA busy_timeout = 5000;');
    this.database.exec(`
      CREATE TABLE IF NOT EXISTS devices (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        token_hash TEXT NOT NULL UNIQUE,
        created_at INTEGER NOT NULL,
        last_seen_at INTEGER NOT NULL,
        revoked_at INTEGER
      );
      CREATE TABLE IF NOT EXISTS pairing_codes (
        code_hash TEXT PRIMARY KEY,
        expires_at INTEGER NOT NULL,
        created_at INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS sessions (
        id TEXT PRIMARY KEY,
        owner_device_id TEXT NOT NULL REFERENCES devices(id),
        name TEXT NOT NULL,
        shell TEXT NOT NULL CHECK(shell IN ('powershell', 'cmd')),
        cwd TEXT NOT NULL,
        pid INTEGER,
        state TEXT NOT NULL CHECK(state IN ('running', 'exited', 'lost')),
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        exit_code INTEGER
      );
      CREATE INDEX IF NOT EXISTS sessions_owner_idx ON sessions(owner_device_id);
      CREATE TABLE IF NOT EXISTS audit_events (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        event TEXT NOT NULL,
        device_id TEXT,
        session_id TEXT,
        metadata_json TEXT NOT NULL,
        created_at INTEGER NOT NULL
      );
    `);
    const columns = this.database.prepare('PRAGMA table_info(sessions)').all().map(row=>row.name);
    if (!columns.includes('cols')) this.database.exec('ALTER TABLE sessions ADD COLUMN cols INTEGER NOT NULL DEFAULT 120');
    if (!columns.includes('rows')) this.database.exec('ALTER TABLE sessions ADD COLUMN rows INTEGER NOT NULL DEFAULT 35');
    this.database.prepare('DELETE FROM pairing_codes WHERE expires_at <= ?').run(Date.now());
  }

  // Only the process that acquired the loopback listener may recover state.
  markInterrupted(): void {
    this.database.prepare("UPDATE sessions SET state = 'lost', pid = NULL, updated_at = ? WHERE state = 'running'").run(Date.now());
  }

  createPairingCode(codeHash: string, expiresAt: number): void {
    this.database.prepare('DELETE FROM pairing_codes WHERE expires_at <= ?').run(Date.now());
    this.database.prepare('INSERT INTO pairing_codes (code_hash, expires_at, created_at) VALUES (?, ?, ?)').run(codeHash, expiresAt, Date.now());
  }

  consumePairingCode(codeHash: string, now = Date.now()): boolean {
    const result = this.database.prepare('DELETE FROM pairing_codes WHERE code_hash = ? AND expires_at > ?').run(codeHash, now);
    return Number(result.changes) === 1;
  }

  addDevice(id: string, name: string, tokenHash: string): DeviceRecord {
    const now = Date.now();
    this.database.prepare('INSERT INTO devices (id, name, token_hash, created_at, last_seen_at) VALUES (?, ?, ?, ?, ?)').run(id, name, tokenHash, now, now);
    return { id, name, createdAt: now, lastSeenAt: now, revokedAt: null };
  }

  authenticateDevice(tokenHash: string): DeviceRecord | null {
    const row = this.database.prepare('SELECT id, name, created_at, last_seen_at, revoked_at FROM devices WHERE token_hash = ? AND revoked_at IS NULL').get(tokenHash) as Record<string, unknown> | undefined;
    if (!row) return null;
    const now = Date.now();
    this.database.prepare('UPDATE devices SET last_seen_at = ? WHERE id = ?').run(now, String(row.id));
    return {
      id: String(row.id), name: String(row.name), createdAt: Number(row.created_at),
      lastSeenAt: now, revokedAt: row.revoked_at === null ? null : Number(row.revoked_at)
    };
  }

  listDevices(): DeviceRecord[] {
    const rows = this.database.prepare('SELECT id, name, created_at, last_seen_at, revoked_at FROM devices ORDER BY created_at DESC').all() as Record<string, unknown>[];
    return rows.map(row => ({
      id: String(row.id), name: String(row.name), createdAt: Number(row.created_at),
      lastSeenAt: Number(row.last_seen_at), revokedAt: row.revoked_at === null ? null : Number(row.revoked_at)
    }));
  }

  revokeDevice(id: string): boolean {
    const result = this.database.prepare('UPDATE devices SET revoked_at = ? WHERE id = ? AND revoked_at IS NULL').run(Date.now(), id);
    return Number(result.changes) === 1;
  }

  createSession(session: SessionRecord): void {
    this.database.prepare(`INSERT INTO sessions
      (id, owner_device_id, name, shell, cwd, pid, state, created_at, updated_at, exit_code)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`).run(
      session.id, session.ownerDeviceId, session.name, session.shell, session.cwd,
      session.pid, session.state, session.createdAt, session.updatedAt, session.exitCode
    );
  }

  getSession(id: string, ownerDeviceId: string): SessionRecord | null {
    const row = this.database.prepare('SELECT * FROM sessions WHERE id = ? AND owner_device_id = ?').get(id, ownerDeviceId) as Record<string, unknown> | undefined;
    return row ? this.mapSession(row) : null;
  }

  listSessions(ownerDeviceId: string): SessionRecord[] {
    const rows = this.database.prepare("SELECT * FROM sessions WHERE owner_device_id = ? ORDER BY (state='running') DESC, created_at DESC LIMIT 100").all(ownerDeviceId) as Record<string, unknown>[];
    return rows.map(row => this.mapSession(row));
  }

  updateSession(id: string, ownerDeviceId: string, values: Partial<Pick<SessionRecord, 'name' | 'pid' | 'state' | 'updatedAt' | 'exitCode' | 'cols' | 'rows'>>): boolean {
    const columns: string[] = [];
    const parameters: (string | number | null)[] = [];
    for (const key of ['name', 'pid', 'state', 'updatedAt', 'exitCode', 'cols', 'rows'] as const) {
      const value = values[key];
      if (value === undefined) continue;
      columns.push(`${({ updatedAt: 'updated_at', exitCode: 'exit_code' } as Record<string, string>)[key] ?? key} = ?`);
      parameters.push(value);
    }
    if (columns.length === 0) return false;
    const result = this.database.prepare(`UPDATE sessions SET ${columns.join(', ')} WHERE id = ? AND owner_device_id = ?`).run(...parameters, id, ownerDeviceId);
    return Number(result.changes) === 1;
  }

  addAuditEvent(record: AuditRecord): void {
    this.database.prepare('INSERT INTO audit_events (event, device_id, session_id, metadata_json, created_at) VALUES (?, ?, ?, ?, ?)').run(
      record.event, record.deviceId ?? null, record.sessionId ?? null,
      JSON.stringify(record.metadata ?? {}), Date.now()
    );
  }

  close(): void {
    this.database.close();
  }

  private mapSession(row: Record<string, unknown>): SessionRecord {
    return {
      id: String(row.id), ownerDeviceId: String(row.owner_device_id), name: String(row.name),
      shell: row.shell as 'powershell' | 'cmd', cwd: String(row.cwd),
      cols: Number(row.cols), rows: Number(row.rows),
      pid: row.pid === null ? null : Number(row.pid),
      state: row.state as SessionRecord['state'], createdAt: Number(row.created_at),
      updatedAt: Number(row.updated_at), exitCode: row.exit_code === null ? null : Number(row.exit_code)
    };
  }
}
