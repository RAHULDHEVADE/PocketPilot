import { AgentDatabase } from './storage/database';
import { PairingService } from './security/pairing';
import { PathPolicy } from './security/path-policy';
import { PtyManager } from './terminal/pty-manager';
import { SessionManager } from './sessions/session-manager';
import { loadAgentConfig } from './server/config';
import { AgentServer } from './server/agent-server';
import { LocalConsole } from './server/local-console';

async function main(): Promise<void> {
  const config = loadAgentConfig();
  const root = process.env.POCKETPILOT_ROOT || process.cwd();
  const database = new AgentDatabase();
  const pairing = new PairingService(database);
  const pathPolicy = new PathPolicy(root);
  const ptyManager = new PtyManager({ pathPolicy, maxSessions: 8, maxReplayBytes: 1024 * 1024 });
  const sessions = new SessionManager(database, ptyManager);
  const server = new AgentServer({ config, database, pairing, sessions });
  const localConsole = new LocalConsole({ database, pairing, sessions, server });

  try {
    await server.start();
    process.stdout.write(`PocketPilot listening on ${config.host}:${config.port}${config.websocketPath}\n`);
    process.stdout.write(`Agent root: ${pathPolicy.root}\n`);
    localConsole.start();
    for (const signal of ['SIGINT','SIGTERM','SIGHUP'] as const) {
      process.once(signal, () => { void localConsole.stop(); });
    }
  } catch (error) {
    database.close();
    throw error;
  }
}

void main().catch(error => {
  const message = error instanceof Error ? error.message : 'STARTUP_FAILED';
  process.stderr.write(`PocketPilot startup failed: ${message}\n`);
  process.exitCode = 1;
});
