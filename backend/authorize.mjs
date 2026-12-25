import {loadEnvFile} from 'node:process';
import {mkdir, writeFile, rename} from 'node:fs/promises';
import {randomBytes} from 'node:crypto';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {existsSync} from 'node:fs';

const root = fileURLToPath(new URL('.', import.meta.url));
if (existsSync(join(root,'.env'))) loadEnvFile(join(root,'.env'));
const {DRIVE_KEY, BAIDU_APP_KEY, BAIDU_REDIRECT_URI, PORT='8787'}=process.env;
if (!DRIVE_KEY || !BAIDU_APP_KEY || !/^\d+$/.test(PORT)) throw Error('请检查本机 .env 配置');
const base='http://127.0.0.1:'+PORT;
const callback=base+'/auth/callback';
if (BAIDU_REDIRECT_URI && BAIDU_REDIRECT_URI!==callback) throw Error('请核对本机回调地址和端口。');
const res=await fetch(base+'/v4/login',{
  method:'POST',redirect:'error',headers:{Authorization:'Bearer '+DRIVE_KEY},
  signal:AbortSignal.timeout(5000)
});
if (!res.ok) throw Error('请先启动或重启网盘助手并检查授权配置。');
const url=new URL((await res.json()).url);
if (url.origin!=='https://openapi.baidu.com'||url.pathname!=='/oauth/2.0/authorize'||
    url.searchParams.get('client_id')!==BAIDU_APP_KEY||url.searchParams.get('redirect_uri')!==callback||
    !url.searchParams.has('state')||url.searchParams.get('scope')!=='basic,netdisk'||
    [...url.searchParams.keys()].some(key=>!['client_id','response_type','redirect_uri','state','scope','display'].includes(key))) {
  throw Error('授权链接与本机配置不符');
}
const dir=join(root,'.data');
await mkdir(dir,{recursive:true,mode:0o700});
const tmp=join(dir,randomBytes(12).toString('hex')+'.tmp');
const name=join(dir,'百度网盘授权.html');
const end=new Date(Date.now()+590000).toLocaleString('zh-CN',{hour12:false});
await writeFile(tmp,`<!doctype html>
<html lang="zh-CN"><meta charset="utf-8"><meta name="referrer" content="no-referrer">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none';style-src 'unsafe-inline';base-uri 'none'">
<title>布丁手账 · 连接百度网盘</title>
<style>body{background:#fffbf2;color:#254121;font:17px/1.7 system-ui;max-width:32em;margin:12vh auto;padding:1.5em}main{padding:1.6em;background:white;box-shadow:0 4px 22px #59351112;border-radius:16px}h1{font-size:1.45em}a{display:block;text-align:center;background:#426e32;color:white;text-decoration:none;border-radius:30px;padding:.65em;margin:1.4em 0}small{color:#655c4d}</style>
<main><h1>布丁手账 · 连接百度网盘</h1>
<p>请在运行网盘助手的 Mac 上操作。登录后请核对应用名称和账号，并阅读百度列出的权限。确认后，服务会在本机保存令牌，用于自动续期。</p>
<p>授权范围包含基本信息和网盘访问。持有授权码或本机助手密钥的人可使用该授权，手账中的照片目录只控制扫描范围。</p>
<a href="${url.href.replaceAll('&','&amp;').replaceAll('"','&quot;')}">前往百度确认授权</a>
<small>请在 ${end} 前完成。此入口仅限本机使用一次，服务重启后需重新生成。请勿分享本文件或浏览器地址。</small></main></html>`,{flag:'wx',mode:0o600});
await rename(tmp,name);
console.log('已生成私有授权页面，建议在 '+end+' 前完成。');
