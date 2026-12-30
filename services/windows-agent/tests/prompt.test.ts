import {test} from 'node:test';
import assert from 'node:assert/strict';
import { PathPolicy } from '../src/security/path-policy';
import { PtyManager,TerminalProcess } from '../src/terminal/pty-manager';
import { tmpdir } from 'node:os';
import { setTimeout as sleep } from 'node:timers/promises';

function marker(terminal:TerminalProcess,text:string){
  return new Promise<void>((resolve,reject)=>{
    let transcript='';
    const timer=setTimeout(()=>{detach();reject(new Error('Prompt timeout'));},16000);
    const detach=terminal.onOutput(e=>{
      transcript=(transcript+e.data).slice(-8192);
      if(transcript.includes(text)){detach();clearTimeout(timer);resolve();}
    });
  });
}

test('interactive prompt survives listener changes, then ConPTY releases the actual OS process', {skip:process.platform!=='win32'},async()=>{
  const manager=new PtyManager({pathPolicy:new PathPolicy(tmpdir())});
  try{
    const terminal=manager.create('powershell');
    const ready=marker(terminal,'PS ');
    await ready;
    const pid=terminal.pid;
    assert.ok(pid>0);
    const asked=marker(terminal,'ReadyNow');
    terminal.write("$response=Read-Host ('Ready'+'Now'); Write-Output ('replied_'+$response+'_'+$PID)\r");
    await asked;
    const answered=marker(terminal,'replied_42_'+pid);
    terminal.write("42\r");
    await answered;
    assert.equal(manager.close(terminal.id),true);
    const live=()=>{try{process.kill(pid,0);return true;}catch{return false;}};
    for(let i=0;i<100 && live();i++) await sleep(50);
    assert.equal(live(),false,'Shell still exists after close');
  } finally { manager.closeAll(); }
});
