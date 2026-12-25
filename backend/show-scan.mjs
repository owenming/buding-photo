import {readFileSync} from 'node:fs';
import {spawn} from 'node:child_process';
import {fileURLToPath} from 'node:url';

const ticket=readFileSync(new URL('.data/网盘扫码.html',import.meta.url),'utf8')
    .match(/name="ticket" type="hidden" value="([a-f0-9]{64})"/)?.[1];
if (!ticket) throw Error('请重启本机网盘助手。');
const port = Number(process.env.PORT || 8787);
const res=await fetch('http://127.0.0.1:'+port+'/local/scan',{
  method:'POST',headers:{Origin:'null'},body:new URLSearchParams({ticket}),
  redirect:'error',signal:AbortSignal.timeout(30000)
});
if (!res.ok) throw Error('请检查本机授权或重新打开助手。');
const html=await res.text();
if (!html.includes('<svg')) throw Error('生成授权码失败。');
const panel=spawn(fileURLToPath(new URL('.data/DriveScan',import.meta.url)),[],{
  stdio:['pipe','inherit','inherit'],env:{HOME:process.env.HOME,PATH:process.env.PATH}
});
panel.stdin.on('error',()=>{process.exitCode=1;});
panel.on('close',code=>{if(code!==0)process.exitCode=1;});
panel.stdin.end(html);
