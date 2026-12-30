export interface AgentConfig {
  host: '127.0.0.1';
  port: number;
  websocketPath: '/ws';
  maxConnections: number;
  maxMessageBytes: number;
  authenticationTimeoutMs: number;
  heartbeatIntervalMs: number;
  heartbeatTimeoutMs: number;
  maxRequestsPerMinute: number;
  maxAuthAttemptsPerMinute: number;
  version: string;
}

export function loadAgentConfig(): AgentConfig {
  const port = Number(process.env.POCKETPILOT_PORT ?? 7722);
  if (!Number.isInteger(port) || port < 1024 || port > 65535) {
    throw new Error('INVALID_AGENT_PORT');
  }

  return {
    host: '127.0.0.1',
    port,
    websocketPath: '/ws',
    maxConnections: 5,
    maxMessageBytes: 32768,
    authenticationTimeoutMs: 10000,
    heartbeatIntervalMs: 15000,
    heartbeatTimeoutMs: 30000,
    maxRequestsPerMinute: 1800,
    maxAuthAttemptsPerMinute: 20,
    version: '1.0.0'
  };
}
