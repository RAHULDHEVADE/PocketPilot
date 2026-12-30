/** Measure local keystroke echo through an isolated agent and real ConPTY. */
const path = require('node:path');
const { performance } = require('node:perf_hooks');
const { randomUUID } = require('node:crypto');
const { setTimeout: sleep } = require('node:timers/promises');
const root = path.resolve(__dirname, '../services/windows-agent');
const mod = f => require(path.join(root, 'dist/src', f));
const { WebSocket } = require(path.join(root, 'node_modules/ws'));
const { AgentDatabase } = mod('storage/database');
const { PairingService } = mod('security/pairing');
const { PtyManager } = mod('terminal/pty-manager');
const { SessionManager } = mod('sessions/session-manager');
const { AgentServer } = mod('server/agent-server');
const { loadAgentConfig } = mod('server/config');
const { PathPolicy } = mod('security/path-policy');

async function main() {
  const database = new AgentDatabase(':memory:');
  const pairing = new PairingService(database);
  const sessions = new SessionManager(database, new PtyManager({pathPolicy: new PathPolicy(root)}));
  const config = {...loadAgentConfig(), port: 0, host: '127.0.0.1'};
  const server = new AgentServer({config, database, pairing, sessions});
  let socket;
  try {
    await server.start();
    const device = pairing.pair(pairing.createCode().code, 'Local timing');
    const shell = await sessions.createLocal(device.device.id, {name: 'Latency', shell: 'powershell'});
    socket = new WebSocket('ws://127.0.0.1:' + server.httpServer.address().port + '/ws');
    await new Promise((resolve, reject) => {
      socket.once('open', resolve);
      socket.once('error', reject);
    });
    const expect = (type, payload, matches) => new Promise((resolve, reject) => {
      const start = performance.now();
      const timer = setTimeout(() => reject(Error('Timed out waiting for ' + type)), 10000);
      const onMessage = raw => {
        const m = JSON.parse(raw.toString());
        if (!matches(m)) return;
        clearTimeout(timer);
        socket.off('message', onMessage);
        resolve(Math.round((performance.now() - start) * 10) / 10);
      };
      socket.on('message', onMessage);
      socket.send(JSON.stringify({version: 1, type, requestId: randomUUID(),
        ...(type === 'auth.authenticate' ? {} : {sessionId: shell.id}), payload}));
    });
    const contains = s => m => m.type === 'terminal.output' &&
      m.payload.data.replace(/\x1b\[[0-?]*[ -/]*[@-~]/g, '').includes(s);
    await expect('auth.authenticate', {token: device.token}, m => m.type === 'auth.success');
    await expect('session.attach', {afterSeq: 0}, contains('>'));
    await sleep(500);
    for (const line of ['46+27', '52+31']) {
      const data = [];
      for (const key of line) {
        data.push(await expect('terminal.input', {data: key}, contains(key)));
        await sleep(200);
      }
      const result = await expect('terminal.input', {data:'\r'}, contains(line === '46+27' ? '73' : '83'));
      console.log(line, 'key echo (ms)', data, 'result (ms)', result);
      await sleep(450);
    }
  } finally {
    socket?.terminate();
    await server.stop();
    database.close();
  }
}
main().catch(error => { console.error(error.message); process.exitCode = 1; });
