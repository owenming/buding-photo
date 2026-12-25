import {randomBytes,timingSafeEqual} from 'node:crypto';
import {spawn} from 'node:child_process';
import {mkdir,writeFile,rename} from 'node:fs/promises';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';

const html=(body)=>`<!doctype html><html lang="zh-CN"><meta charset="utf-8">
<meta name="referrer" content="no-referrer"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>无敌布丁 · 网盘扫码</title>
<style>body{color:#203e1c;background:#fffaf2;font:17px/1.65 system-ui;max-width:32em;text-align:center;margin:5vh auto;padding:1em}button{background:#426e32;color:white;border:none;border-radius:40px;padding:14px 36px;font-size:18px;cursor:pointer}svg{max-width:100%;width:min(480px,60vh)}h1{font-size:26px}small{display:block;margin-top:1em}</style>
<h1>无敌布丁 · 百度网盘</h1>${body}</html>`;

export function authorized(req,key){
  if(!key||key.length<32)return false;
  const actual=Buffer.from(req.headers.authorization||'');
  const expected=Buffer.from('Bearer '+key);
  return actual.length===expected.length&&timingSafeEqual(actual,expected);
}

export async function scanner(dir,port){
  // Keep the local capability separate from DRIVE_KEY and rotate on every launch.
  const ticket=randomBytes(32).toString('hex');
  const host='127.0.0.1:'+port;
  const path=join(dir,'网盘扫码.html');
  const temp=path+'.'+randomBytes(8).toString('hex');
  await mkdir(dir,{recursive:true,mode:0o700});
  await writeFile(temp,html(`<p>在手机上打开「无敌布丁 → 右上角设置 → 百度网盘 → 扫码连接百度网盘」。</p>
    <p>二维码包含临时访问令牌，请勿截图、分享或投屏。<br>扫码后手机可在授权有效期内直接访问网盘。</p>
    <form method="post" action="http://${host}/local/scan"><input name="ticket" type="hidden" value="${ticket}"><button>显示网盘授权码</button></form>
    <small>只在本机操作，扫码后请关闭页面。</small>`),{mode:0o600,flag:'wx'});
  await rename(temp,path);
  return async function render(req,res,access){
    res.setHeader('Cache-Control','no-store');
    res.setHeader('Referrer-Policy','no-referrer');
    res.setHeader('Content-Security-Policy',"default-src 'none'; style-src 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'");
    if(req.headers.host!==host||req.method!=='POST'||req.headers['x-forwarded-for']||req.headers.forwarded||
      !['null',undefined].includes(req.headers.origin)||Number(req.headers['content-length'])!==71){
      res.writeHead(403);return res.end();
    }
    let input='';
    for await(const chunk of req)input+=chunk;
    if(input!=='ticket='+ticket){res.writeHead(403);return res.end();}
    try{
      const token=await access();
      const svg=await makeQR(JSON.stringify({type:'buding-drive-v1',access_token:token.access_token,expires_at:token.saved_at+Number(token.expires_in)*1000}));
      res.writeHead(200,{'Content-Type':'text/html; charset=utf-8'});
      res.end(html(`<p>请用无敌布丁扫码，扫码成功后关闭此页面。</p>${svg}<small>仅限本人使用，请勿分享二维码。</small>`));
    }catch{
      res.writeHead(503,{'Content-Type':'text/html; charset=utf-8'});
      res.end(html('<p>无法生成授权码，请检查本机百度授权和 Dart 环境。</p>'));
    }
  };
}

function makeQR(payload){
  return new Promise((resolve,reject)=>{
    const script=fileURLToPath(new URL('../tools/drive_qr.dart',import.meta.url));
    const child=spawn('dart',[script],{env:{PATH:process.env.PATH,HOME:process.env.HOME},timeout:15000,stdio:['pipe','pipe','ignore']});
    let output='';
    child.stdout.on('data',chunk=>{output+=chunk;});
    child.on('error',reject);
    child.stdin.on('error',reject);
    child.on('close',code=>{if(code===0&&output.startsWith('<svg'))resolve(output);else reject(new Error('QR unavailable'));});
    child.stdin.end(payload);
  });
}
