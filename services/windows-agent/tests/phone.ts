import { execFileSync, spawn } from 'node:child_process';
import { mkdtempSync, writeFileSync } from 'node:fs';
import { rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { AgentDatabase } from '../src/storage/database';
import { PairingService } from '../src/security/pairing';
import { PathPolicy } from '../src/security/path-policy';
import { PtyManager } from '../src/terminal/pty-manager';
import { SessionManager } from '../src/sessions/session-manager';
import { AgentServer } from '../src/server/agent-server';
import { loadAgentConfig } from '../src/server/config';

async function main() {
  const ts = join(process.env.ProgramFiles!, 'Tailscale','tailscale.exe');
  const query = (...args:string[])=>JSON.parse(execFileSync(ts, [...args,'--json'],{encoding:'utf8'}));
  const state = query('status');
  const dns = state.Self.DNSName.replace(/\.$/,'');
  const serve = query('serve','status');
  if(state.BackendState!=='Running'|| !serve.TCP?.[443]?.HTTPS || Object.values(serve.AllowFunnel??{}).some(Boolean) ||
    serve.Web?.[dns+':443']?.Handlers?.['/']?.Proxy!=='http://127.0.0.1:7722') throw new Error('Expected private Serve on 443 forwarding to 7722');
  const sdk=process.env.ANDROID_HOME??join(process.env.LOCALAPPDATA!,'Android','sdk');
  const adb=join(sdk,'platform-tools','adb.exe');
  const device=execFileSync(adb,['-d','get-serialno'],{encoding:'utf8'}).trim();
  if(!/^[A-Za-z0-9_-]+$/.test(device))throw new Error('Expected one physical Android device');
  const root=mkdtempSync(join(tmpdir(),'pilot-phone-'));
  const database=new AgentDatabase(join(root,'phone.sqlite'));
  const pairing=new PairingService(database,15*60*1000);
  const sessions=new SessionManager(database,new PtyManager({pathPolicy:new PathPolicy(root)}));
  const server=new AgentServer({config:{...loadAgentConfig(),port:7722},database,pairing,sessions});
  try{
    await server.start();
    const file=join(root,'fixture.json');
    writeFileSync(file,JSON.stringify({PILOT_ENDPOINT:'https://'+dns,PILOT_CODE:pairing.createCode().code}));
    console.log('Isolated PocketPilot server ready. Phone transport: Tailscale Serve HTTPS.');
    const child=spawn('flutter.bat',['test','integration_test/live_test.dart','--no-pub','--reporter=expanded','-d',device,'--dart-define-from-file="'+file+'"'],{
      cwd:resolve(__dirname,'../../../../apps/mobile'),shell:true,stdio:'inherit'
    });
    const timer=setInterval(()=>console.log('Phone test: %d authenticated, %d running',server.status().connectedDevices,server.status().activeSessions),30000);
    try{
      await new Promise<void>((ok,fail)=>{
        child.once('error',fail);
        child.once('exit',code=>code===0?ok():fail(new Error('Phone test exited '+code)));
      });
      if(!database.listDevices().length || !database.listSessions(database.listDevices()[0].id).some(s=>s.state==='exited')) throw new Error('Missing agent-side lifecycle evidence');
      console.log('Agent independently confirmed pairing and session termination.');
    } finally {clearInterval(timer);}
  } finally{
    await server.stop();
    database.close();
    await rm(root,{recursive:true,force:true,maxRetries:12,retryDelay:125});
  }
}
main().catch(e=>{ console.error(e.message); process.exitCode=1; });
