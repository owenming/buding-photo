// Short-lived viewer for this Mac only. No authorization data in the chat link.
import http from 'node:http';
import {randomBytes} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {spawn} from 'node:child_process';

const host='127.0.0.1:8788';
const base='http://'+host;
const local=new URL('.data/网盘扫码.html',import.meta.url);
const ticket=readFileSync(local,'utf8').match(/name="ticket" type="hidden" value="([a-f0-9]{64})"/)?.[1];
if (!ticket) throw Error('请重启网盘助手。');
const reply=await fetch('http://127.0.0.1:'+Number(process.env.PORT||8787)+'/local/scan',{
  method:'POST',headers:{Origin:'null'},body:new URLSearchParams({ticket}),redirect:'error',signal:AbortSignal.timeout(30000)
});
const svg=(await reply.text()).match(/<svg [^>]+>.*?<\/svg>/s)?.[0];
if (!reply.ok || !svg) throw Error('暂时无法生成二维码。');
const id=()=>randomBytes(32).toString('hex');
const start='/open/'+id(), cookie='budingScan='+id();
const end=Date.now()+15*60000;
let used=false;
const template=(body)=>`<!doctype html><html lang="zh-CN"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>无敌布丁 · 手机扫码</title>
<style>body{margin:0;display:grid;place-items:center;background:#fffaf2;color:#203e1c;min-height:100svh;font:18px/1.6 system-ui;text-align:center}main{padding:12px}h1{font-size:26px;margin:0 0 8px}p{margin:6px auto 12px}svg{display:block;width:min(90vw,62vh,480px);height:auto;aspect-ratio:1;margin:auto;border-radius:14px}small{font-size:14px;color:#586453}button{border:0;border-radius:30px;background:#315a2b;color:white;padding:13px 24px;font:inherit;cursor:pointer}</style><main><h1>打开手机上的「无敌布丁」</h1>${body}</main></html>`;
let lastLaunch=0;
const server=http.createServer((req,res)=>{
  res.setHeader('Cache-Control','no-store, private');
  res.setHeader('Content-Type','text/html; charset=utf-8');
  res.setHeader('Content-Security-Policy',"default-src 'none'; style-src 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'; form-action 'self'");
  res.setHeader('Referrer-Policy','no-referrer');
  res.setHeader('X-Content-Type-Options','nosniff');
  res.setHeader('Cross-Origin-Resource-Policy','same-origin');
  if(req.headers.host!==host || req.headers.forwarded || req.headers['x-forwarded-for'] || Date.now()>=end) {
    res.writeHead(403);return res.end();
  }
  if(req.method==='GET' && !used && req.url===start){
    used=true;
    res.writeHead(303,{Location:'/scan','Set-Cookie':cookie+'; Max-Age=900; Path=/scan; HttpOnly; SameSite=Strict'});
    return res.end();
  }
  if(req.method==='POST'&&req.url==='/panel'&&req.headers.origin===base){
    if(Date.now()-lastLaunch>10000){
      lastLaunch=Date.now();
      const child=spawn(process.execPath,['show-scan.mjs'],{cwd:new URL('.',import.meta.url),stdio:'ignore'});
      child.on('error',()=>{});
    }
    return res.end(template('<p>请看 Mac 屏幕上的二维码窗口。</p><p>手机点右上角设置 → 百度网盘 → 扫码连接百度网盘</p>'));
  }
  if(req.method!=='GET'||req.url!=='/scan'){res.writeHead(404);return res.end()}
  if(!req.headers.cookie?.split(/;\s*/).includes(cookie)){
    return res.end(template('<form action="/panel" method="post"><button>在这台 Mac 上显示二维码</button></form>'));
  }
  res.setHeader('Refresh',Math.max(1,Math.floor((end-Date.now())/1000))+'; url=about:blank');
  console.log('Browser requested authenticated QR view');
  res.end(template('<p>点右上角 ⚙ 设置 → 百度网盘 → 扫码连接百度网盘</p>'+svg+'<p>首页已有扫码按钮？直接点它就可以。</p><small>仅供本人使用，扫码后请关闭网页。请勿截图或转发。</small>'));
});
server.listen(8788,'127.0.0.1',()=>{
  const browser=spawn('/usr/bin/open',[base+start],{stdio:'ignore'});
  browser.on('exit',code=>console.log('Opened default browser:',code===0));
  setTimeout(()=>server.close(),15*60000);
});
