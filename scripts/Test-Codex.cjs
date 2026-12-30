const path=require('node:path');
const fs=require('node:fs');
const {setTimeout:sleep}=require('node:timers/promises');
const root=path.resolve(__dirname,'../services/windows-agent');
const mod=f=>require(path.join(root,'dist/src',f));
const {WebSocket}=require(path.join(root,'node_modules/ws'));
const {randomUUID}=require('node:crypto');
const {AgentDatabase}=mod('storage/database');
const {PairingService}=mod('security/pairing');
const {PtyManager}=mod('terminal/pty-manager');
const {SessionManager}=mod('sessions/session-manager');
const {AgentServer}=mod('server/agent-server');
const {loadAgentConfig}=mod('server/config');
const {PathPolicy}=mod('security/path-policy');
const dir=fs.mkdtempSync(path.join(require('node:os').tmpdir(),'pilot-cli-'));
const database=new AgentDatabase(':memory:');
const pairing=new PairingService(database);
const sessions=new SessionManager(database,new PtyManager({pathPolicy:new PathPolicy(dir)}));
const server=new AgentServer({config:{...loadAgentConfig(),port:0},database,pairing,sessions});
async function run(){
  await server.start();
  const device=pairing.pair(pairing.createCode().code,'Loopback test');
  const session=await sessions.createLocal(device.device.id,{name:'CLI',shell:'cmd'});
  let output='', socket, authenticated=false, attached=false;
  async function until(check,desc,delay=12000){
    for(let n=0;n<delay/50;n++){if(check())return;await sleep(50);}
    throw new Error('Timeout: '+desc);
  }
  function send(type,payload){
    socket.send(JSON.stringify({version:1,type,requestId:randomUUID(),...(type!=='auth.authenticate'?{sessionId:session.id}:{}),payload}));
  }
  async function attach(){
    authenticated=false; attached=false; output='';
    socket=new WebSocket('ws://127.0.0.1:'+server.httpServer.address().port+'/ws');
    let replay=0;
    socket.on('message',data=>{
      const m=JSON.parse(data.toString());
      if(m.type==='terminal.output'){
        const chunk=m.payload.data;
        output+=chunk;
        if(m.payload.seq>replay && chunk.includes('\x1b[6n')) send('terminal.input',{data:'\x1b[2;1R'});
      }
      if(m.type==='auth.success')authenticated=true;
      if(m.type==='session.attached')replay=m.payload.latestSeq;
      if(m.type==='session.attached')attached=m.payload.session.pid===session.pid;
    });
    await new Promise((ok,fail)=>{socket.once('open',ok);socket.once('error',fail);});
    send('auth.authenticate',{token:device.token});
    await until(()=>authenticated,'authentication');
    send('session.attach',{afterSeq:0});
    await until(()=>attached,'same PTY process');
  }
  const plain=()=>output.replace(/\x1b\[[0-9;?]*[a-zA-Z]/g,'').replace(/\s+/g,' ');
  const question=()=>/trust (the|this|files|contents)|do you trust|yes, continue|do you want to continue|sign in with chatgpt|for shortcuts|to do anything/i.test(plain());
  await attach();
  await until(()=>plain().includes('>'),'CMD startup');
  send('terminal.input',{data:'codex.exe --no-alt-screen & set /a 12347*5\r'});
  try {
    await until(question,'interactive Codex prompt',15000);
  }catch(e){
    console.log('Codex startup timed out before recognizing a prompt');
    send('terminal.input',{data:'\x03'});
    await sleep(1700);
    throw e;
  }
  const ready=/for shortcuts|to do anything/i.test(plain());
  console.log('Codex displayed',ready?'interactive composer':'onboarding');
  socket.close();
  await sleep(700);
  await attach();
  await until(question,'prompt replay');
  console.log('Reattached with original shell PID and replayed the prompt');
  if(ready){
    output='';
    send('terminal.input',{data:'/'});
    await until(()=>/model|status|review|command|permissions/i.test(plain()),'Codex command menu',6000);
    console.log('Codex responded to / by displaying its menu');
    send('terminal.input',{data:'\x1b'});
    await sleep(350);
  }
  send('terminal.input',{data:'\x1b'});
  await sleep(300);
  send('terminal.input',{data:'\x15'});
  await sleep(150);
  send('terminal.input',{data:'\x04'});
  await sleep(250);
  send('terminal.input',{data:'\x04'});
  await until(()=>plain().includes('61735'),'clean return to shell after cancelling prompt');
  console.log('Codex closed locally, and the same CMD process calculated the result');
  await sleep(500);
  send('session.close',{});
  await until(()=>sessions.list(device.device.id)[0].state==='exited','CMD close');
  const alive=()=>{try{process.kill(session.pid,0);return true;}catch{return false;}};
  await until(()=>!alive(),'CMD process exit');
  console.log('session.close ended the test shell');
  socket.close();
}
run().catch(e=>{console.error(e.message);process.exitCode=1;}).finally(async()=>{
  await server.stop();database.close();
  await fs.promises.rmdir(dir).catch(err=>{ if (err.code!=='EBUSY') throw err; console.warn('Windows retained the empty test folder temporarily'); });
});
