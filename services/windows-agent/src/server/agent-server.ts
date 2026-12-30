import { createServer, IncomingMessage, Server as HttpServer } from 'node:http';
import { hostname } from 'node:os';
import { WebSocket, WebSocketServer, RawData } from 'ws';
import { randomUUID } from 'node:crypto';
import { AgentConfig } from './config';
import { PairingService } from '../security/pairing';
import { RateLimiter } from '../security/rate-limiter';
import { AgentDatabase } from '../storage/database';
import { SessionManager } from '../sessions/session-manager';
import { compactReplay } from '../terminal/compact-replay';
import { ClientMessage, createServerMessage, parseClientMessage } from '../protocol/messages';

interface ClientConnection {
  socket: WebSocket;
  remoteAddress: string;
  id: string;
  deviceId: string | null;
  authenticated: boolean;
  alive: boolean;
  lastPongAt: number;
  attachedSessionId: string | null;
  detachOutput: (() => void) | null;
  detachExit: (() => void) | null;
  authTimer: NodeJS.Timeout;
  rateLimiter: RateLimiter;
}

export interface AgentServerDependencies {
  config: AgentConfig;
  database: AgentDatabase;
  pairing: PairingService;
  sessions: SessionManager;
}

export class AgentServer {
  private readonly httpServer: HttpServer;
  private readonly websocketServer: WebSocketServer;
  private readonly connections = new Map<string, ClientConnection>();
  private readonly connectionLimiter = new RateLimiter({limit:60,windowMs:60000});
  private readonly authLimiter: RateLimiter;
  private heartbeatTimer: NodeJS.Timeout | null = null;
  private started = false;

  constructor(private readonly dependencies: AgentServerDependencies) {
    const { config } = dependencies;
    this.authLimiter = new RateLimiter({
      limit: config.maxAuthAttemptsPerMinute,
      windowMs: 60000,
      maxEntries: 10000
    });
    this.httpServer = createServer((request, response) => {
      if (request.url === '/health' && request.method === 'GET') {
        response.writeHead(200, { 'content-type': 'application/json', 'cache-control': 'no-store' });
        response.end(JSON.stringify({ status: 'ok', service: 'PocketPilot' }));
        return;
      }
      response.writeHead(404, { 'content-type': 'application/json' });
      response.end('{"error":"NOT_FOUND"}');
    });
    this.websocketServer = new WebSocketServer({
      noServer: true,
      maxPayload: config.maxMessageBytes,
      perMessageDeflate: false,
      clientTracking: false
    });
    this.httpServer.on('upgrade', (request, socket, head) => {
      this.handleUpgrade(request, socket, head);
    });
  }

  async start(): Promise<void> {
    if (this.started) throw new Error('AGENT_ALREADY_STARTED');
    await new Promise<void>((resolve, reject) => {
      const onError = (error: Error): void => reject(error);
      this.httpServer.once('error', onError);
      this.httpServer.listen(this.dependencies.config.port, this.dependencies.config.host, () => {
        this.httpServer.off('error', onError);
        resolve();
      });
    });
    this.dependencies.database.markInterrupted();
    this.started = true;
    this.heartbeatTimer = setInterval(() => this.checkHeartbeats(), this.dependencies.config.heartbeatIntervalMs);
    this.heartbeatTimer.unref();
    this.dependencies.database.addAuditEvent({ event: 'agent.started' });
  }

  async stop(): Promise<void> {
    if (!this.started) return;
    this.started = false;
    if (this.heartbeatTimer) clearInterval(this.heartbeatTimer);
    this.heartbeatTimer = null;
    for (const connection of this.connections.values()) {
      this.cleanupConnection(connection);
      connection.socket.terminate();
    }
    this.connections.clear();
    this.dependencies.sessions.closeAll();
    await new Promise<void>(resolve => this.httpServer.close(() => resolve()));
    this.dependencies.database.addAuditEvent({ event: 'agent.stopped' });
  }

  status(): Record<string, unknown> {
    return {
      hostname: hostname(),
      version: this.dependencies.config.version,
      connectedDevices: new Set(
        [...this.connections.values()].filter(c => c.authenticated).map(c => c.deviceId)
      ).size,
      activeSessions: this.dependencies.database.listDevices().reduce((total, device) => {
        return total + this.dependencies.sessions.list(device.id).filter(s => s.state === 'running').length;
      }, 0),
      listening: this.started,
      host: this.dependencies.config.host,
      port: this.dependencies.config.port
    };
  }

  disconnectDevice(deviceId: string): void {
    for (const connection of this.connections.values()) {
      if (connection.deviceId === deviceId) {
        this.cleanupConnection(connection);
        connection.socket.close(1008, 'Device revoked');
      }
    }
  }

  private handleUpgrade(request: IncomingMessage, socket: import('node:stream').Duplex, head: Buffer): void {
    const reject = (status: number, message: string): void => {
      if (!socket.destroyed) {
        socket.write(`HTTP/1.1 ${status} ${message}\r\nConnection: close\r\nContent-Length: 0\r\n\r\n`);
        socket.destroy();
      }
    };
    if (request.headers.origin !== undefined) {
      reject(403, 'Forbidden');
      return;
    }
    if (!this.connectionLimiter.consume('loopback')) {
      reject(429, 'Too Many Requests');
      return;
    }
    let pathname: string;
    try {
      pathname = new URL(request.url ?? '/', 'http://127.0.0.1').pathname;
    } catch {
      reject(400, 'Bad Request');
      return;
    }
    if (pathname !== this.dependencies.config.websocketPath || request.url !== pathname) {
      reject(404, 'Not Found');
      return;
    }
    if (this.connections.size >= this.dependencies.config.maxConnections) {
      reject(503, 'Service Unavailable');
      return;
    }
    this.websocketServer.handleUpgrade(request, socket, head, websocket => {
      this.websocketServer.emit('connection', websocket, request);
      this.registerConnection(websocket, request);
    });
  }

  private registerConnection(socket: WebSocket, request: IncomingMessage): void {
    const id = randomUUID();
    const connection: ClientConnection = {
      socket,
      remoteAddress: request.socket.remoteAddress ?? 'unknown',
      id,
      deviceId: null,
      authenticated: false,
      alive: true,
      lastPongAt: Date.now(),
      attachedSessionId: null,
      detachOutput: null,
      detachExit: null,
      authTimer: setTimeout(() => {
        this.send(connection, 'auth.failure', '', { code: 'AUTH_TIMEOUT', message: 'Authentication deadline exceeded' });
        socket.close(1008, 'Authentication timeout');
      }, this.dependencies.config.authenticationTimeoutMs),
      rateLimiter: new RateLimiter({ limit: this.dependencies.config.maxRequestsPerMinute, windowMs: 60000, maxEntries: 2 })
    };
    connection.authTimer.unref();
    this.connections.set(id, connection);
    socket.on('message', (data, isBinary) => {
      void this.handleMessage(connection, data, isBinary).catch(() => socket.close(1011, 'Internal error'));
    });
    socket.on('pong', () => {
      connection.alive = true;
      connection.lastPongAt = Date.now();
    });
    socket.on('close', () => this.removeConnection(connection));
    socket.on('error', () => this.removeConnection(connection));
  }

  private async handleMessage(
    connection: ClientConnection,
    data: RawData,
    isBinary: boolean
  ): Promise<void> {
    if (connection.socket.readyState !== WebSocket.OPEN) return;
    if (isBinary) {
      connection.socket.close(1003, 'Text messages only');
      return;
    }
    const raw = data.toString();
    if (Buffer.byteLength(raw, 'utf8') > this.dependencies.config.maxMessageBytes) {
      connection.socket.close(1009, 'Message too large');
      return;
    }
    if (!connection.rateLimiter.consume('requests')) {
      connection.socket.close(1008, 'Rate limit exceeded');
      return;
    }

    let message: ClientMessage;
    try {
      message = parseClientMessage(raw);
    } catch {
      this.send(connection, 'terminal.error', '', { code: 'INVALID_MESSAGE', message: 'Invalid protocol message' });
      return;
    }

    if (!connection.authenticated) {
      if (message.type !== 'auth.authenticate') {
        this.send(connection, 'auth.failure', message.requestId, { code: 'AUTH_REQUIRED', message: 'Authenticate first' });
        connection.socket.close(1008, 'Authentication required');
        return;
      }
      await this.authenticate(connection, message);
      return;
    }

    if (message.type === 'auth.authenticate') {
      this.send(connection, 'auth.failure', message.requestId, { code: 'ALREADY_AUTHENTICATED', message: 'Connection already authenticated' });
      return;
    }

    if (!connection.deviceId) return;
    try {
      await this.dispatch(connection, message);
    } catch (error) {
      const code = error instanceof Error && /^[A-Z][A-Z_]{2,60}$/.test(error.message) ? error.message : 'REQUEST_FAILED';
      this.send(connection, 'terminal.error', message.requestId, { code, message: 'Request could not be completed' }, 'sessionId' in message ? message.sessionId : undefined);
    }
  }

  private async authenticate(connection: ClientConnection, message: Extract<ClientMessage, { type: 'auth.authenticate' }>): Promise<void> {
    if (!this.authLimiter.consume(connection.remoteAddress)) {
      this.send(connection, 'auth.failure', message.requestId, { code: 'RATE_LIMITED', message: 'Too many authentication attempts' });
      connection.socket.close(1008, 'Authentication rate limit');
      return;
    }
    const payload = message.payload;
    let deviceId: string;
    let token: string | undefined;

    if (payload.token) {
      const device = this.dependencies.pairing.authenticate(payload.token);
      if (!device) {
        this.dependencies.database.addAuditEvent({event:'auth.failed'});
        this.send(connection, 'auth.failure', message.requestId, { code: 'INVALID_CREDENTIALS', message: 'Authentication failed' });
        return;
      }
      deviceId = device.id;
    } else if (payload.pairingCode && payload.deviceName) {
      const result = this.dependencies.pairing.pair(payload.pairingCode, payload.deviceName);
      if (!result) {
        this.dependencies.database.addAuditEvent({event:'pairing.failed'});
        this.send(connection, 'auth.failure', message.requestId, { code: 'INVALID_PAIRING_CODE', message: 'Pairing failed or code expired' });
        return;
      }
      deviceId = result.device.id;
      token = result.token;
    } else {
      this.send(connection, 'auth.failure', message.requestId, { code: 'INVALID_CREDENTIALS', message: 'Authentication failed' });
      return;
    }

    this.authLimiter.reset(connection.remoteAddress);
    connection.authenticated = true;
    connection.deviceId = deviceId;
    clearTimeout(connection.authTimer);
    this.dependencies.database.addAuditEvent({ event: 'device.connected', deviceId });
    this.send(connection, 'auth.success', message.requestId, {
      deviceId,
      compactReplay: true,
      hostname: hostname(),
      ...(token ? { token } : {})
    });
    this.send(connection,'agent.status','',{ hostname:hostname(),version:this.dependencies.config.version });
  }

  private async dispatch(connection: ClientConnection, message: Exclude<ClientMessage, { type: 'auth.authenticate' }>): Promise<void> {
    const deviceId = connection.deviceId;
    if (!deviceId) throw new Error('AUTH_REQUIRED');

    switch (message.type) {
      case 'agent.ping':
        this.send(connection, 'agent.pong', message.requestId, { timestamp: Date.now() });
        return;
      case 'session.create': {
        const session = await this.dependencies.sessions.create(deviceId, message.payload);
        this.send(connection, 'session.created', message.requestId, { session }, session.id);
        return;
      }
      case 'session.list':
        this.send(connection, 'session.list.result', message.requestId, { sessions: this.dependencies.sessions.list(deviceId) });
        return;
      case 'session.rename': {
        const id = this.requireSessionId(message);
        const session = this.dependencies.sessions.rename(deviceId, id, message.payload.name);
        this.send(connection, 'session.renamed', message.requestId, { sessionId: id, name: session.name }, id);
        return;
      }
      case 'session.attach': {
        const id = this.requireSessionId(message);
        this.detachFromSession(connection);
        const result = this.dependencies.sessions.attach(deviceId, id, message.payload.afterSeq);
        connection.attachedSessionId = id;
        connection.detachOutput = result.terminal.onOutput(entry => {
          this.send(connection, 'terminal.output', '', { data: entry.data, seq: entry.seq }, id);
        });
        connection.detachExit = result.terminal.onExit(event => {
          this.send(connection, 'terminal.exit', '', { exitCode: event.exitCode, ...(event.signal !== undefined ? { signal: event.signal } : {}) }, id);
        });
        this.send(connection, 'session.attached', message.requestId, {
          session: result.session,
          oldestSeq: result.replay.oldestSeq,
          latestSeq: result.replay.latestSeq,
          truncated: result.replay.truncated
        }, id);
        const entries = message.payload.compactReplay
          ? compactReplay(result.replay.entries) : result.replay.entries;
        for (const entry of entries) {
          this.send(connection, 'terminal.output', message.requestId, { data: entry.data, seq: entry.seq }, id);
        }
        return;
      }
      case 'session.detach': {
        const id = this.requireSessionId(message);
        this.dependencies.sessions.detach(deviceId, id);
        if (connection.attachedSessionId === id) this.detachFromSession(connection);
        this.send(connection, 'session.detached', message.requestId, { sessionId: id }, id);
        return;
      }
      case 'session.close': {
        const id = this.requireSessionId(message);
        if (connection.attachedSessionId === id) this.detachFromSession(connection);
        this.dependencies.sessions.close(deviceId, id);
        this.send(connection, 'session.closed', message.requestId, { sessionId: id }, id);
        return;
      }
      case 'terminal.input': {
        const id = this.requireSessionId(message);
        if (connection.attachedSessionId !== id) throw new Error('SESSION_NOT_ATTACHED');
        this.dependencies.sessions.input(deviceId, id, message.payload.data);
        return;
      }
      case 'terminal.resize': {
        const id = this.requireSessionId(message);
        if (connection.attachedSessionId !== id) throw new Error('SESSION_NOT_ATTACHED');
        this.dependencies.sessions.resize(deviceId, id, message.payload.cols, message.payload.rows);
        return;
      }
      case 'terminal.signal': {
        const id = this.requireSessionId(message);
        if (connection.attachedSessionId !== id) throw new Error('SESSION_NOT_ATTACHED');
        this.dependencies.sessions.signal(deviceId, id, message.payload.signal);
        return;
      }
    }
  }

  private requireSessionId(message: ClientMessage): string {
    if (!('sessionId' in message) || !message.sessionId) throw new Error('SESSION_ID_REQUIRED');
    return message.sessionId;
  }

  private send(connection: ClientConnection, type: string, requestId: string, payload: Record<string, unknown>, sessionId?: string): void {
    if (connection.socket.readyState !== WebSocket.OPEN) return;
    if (connection.socket.bufferedAmount > 4 * 1024 * 1024) {
      this.cleanupConnection(connection);
      connection.socket.terminate();
      this.removeConnection(connection);
      return;
    }
    try {
      connection.socket.send(JSON.stringify(createServerMessage(type, requestId, payload, sessionId)));
    } catch {
      connection.socket.terminate();
    }
  }

  private detachFromSession(connection: ClientConnection): void {
    connection.detachOutput?.();
    connection.detachExit?.();
    connection.detachOutput = null;
    connection.detachExit = null;
    connection.attachedSessionId = null;
  }

  private cleanupConnection(connection: ClientConnection): void {
    clearTimeout(connection.authTimer);
    this.detachFromSession(connection);
  }

  private removeConnection(connection: ClientConnection): void {
    this.cleanupConnection(connection);
    if (!this.connections.delete(connection.id)) return;
    if (connection.deviceId) {
      this.dependencies.database.addAuditEvent({ event: 'device.disconnected', deviceId: connection.deviceId });
    }
  }

  private checkHeartbeats(): void {
    const now = Date.now();
    for (const connection of this.connections.values()) {
      if (now - connection.lastPongAt > this.dependencies.config.heartbeatTimeoutMs) {
        connection.socket.terminate();
        this.removeConnection(connection);
        continue;
      }
      connection.alive = false;
      try {
        connection.socket.ping();
      } catch {
        connection.socket.terminate();
        this.removeConnection(connection);
      }
    }
  }
}
