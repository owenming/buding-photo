import {scanner, authorized} from './scan.mjs';
import http from 'node:http';
import {randomBytes} from 'node:crypto';
import {mkdir, readFile, writeFile, rename, rm} from 'node:fs/promises';
import {existsSync} from 'node:fs';
import path from 'node:path';

const port = Number(process.env.PORT || 8787);
const maxDepth = Number(process.env.MAX_SCAN_DEPTH || 6);
const maxPhotos = Number(process.env.MAX_PHOTOS || 500);

const config = {
  port,
  appKey: process.env.BAIDU_APP_KEY,
  secretKey: process.env.BAIDU_SECRET_KEY,
  redirectUri:
    process.env.BAIDU_REDIRECT_URI ||
    `http://127.0.0.1:${port}/auth/callback`,
};

if (!config.appKey || !config.secretKey) {
  throw new Error('请先设置 BAIDU_APP_KEY 和 BAIDU_SECRET_KEY');
}

if (!process.env.DRIVE_KEY || process.env.DRIVE_KEY.length < 32) throw new Error('请先配置 DRIVE_KEY');
const dataDir = path.join(process.cwd(), '.data');
// The legacy token may have been committed. Never import it into V4.
const tokenFile = path.join(dataDir, 'v4-baidu-token.json');

const renderScan = await scanner(dataDir, port);
const states = new Map();
let renewing;
async function mobileAccess() {
  if (!renewing) renewing = getValidToken().finally(() => {renewing = null;});
  return renewing;
}

function json(res, status, payload) {
  res.writeHead(status, {
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store',
    'Access-Control-Allow-Methods': 'GET,POST,OPTIONS',
    'Access-Control-Allow-Headers': 'Content-Type',
  });
  res.end(JSON.stringify(payload));
}

function html(res, status, body) {
  res.writeHead(status, {'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store', 'Referrer-Policy': 'no-referrer'});
  res.end(body);
}


function authUrl() {
  const pendingState = randomBytes(32).toString('hex');
  for(const [key,until] of states) if(until<Date.now()) states.delete(key);
  states.set(pendingState,Date.now()+600000);
  const url = new URL('https://openapi.baidu.com/oauth/2.0/authorize');
  url.searchParams.set('response_type', 'code');
  url.searchParams.set('client_id', config.appKey);
  url.searchParams.set('redirect_uri', config.redirectUri);
  url.searchParams.set('state', pendingState);
  url.searchParams.set('scope', 'basic,netdisk');
  url.searchParams.set('display', 'mobile');
  return url.toString();
}

async function readToken() {
  if (!existsSync(tokenFile)) return null;
  return JSON.parse(await readFile(tokenFile, 'utf8'));
}

async function saveToken(token) {
  if (!token.access_token || !(Number(token.expires_in) > 0)) throw new Error('Missing authorization');
  await mkdir(dataDir, {recursive: true, mode: 0o700});
  const temp = tokenFile + '.' + randomBytes(12).toString('hex') + '.tmp';
  try {
    await writeFile(temp, JSON.stringify(token), {flag: 'wx', mode: 0o600});
    await rename(temp, tokenFile);
  } finally {
    await rm(temp, {force: true});
  }
}

async function exchangeCode(code) {
  const url = new URL('https://openapi.baidu.com/oauth/2.0/token');
  url.searchParams.set('grant_type', 'authorization_code');
  url.searchParams.set('code', code);
  url.searchParams.set('client_id', config.appKey);
  url.searchParams.set('client_secret', config.secretKey);
  url.searchParams.set('redirect_uri', config.redirectUri);

  const response = await fetch(url,{signal:AbortSignal.timeout(18000)});
  const payload = await response.json();
  if (!response.ok || payload.error) throw new Error(JSON.stringify(payload));

  const token = {...payload, saved_at: Date.now()};
  await saveToken(token);
  return token;
}

function tokenExpiresSoon(token) {
  if (!token?.expires_in || !token?.saved_at) return false;
  const expiresAt = token.saved_at + Number(token.expires_in) * 1000;
  return Date.now() + 5 * 60 * 1000 >= expiresAt;
}

async function refreshToken(token) {
  if (!token?.refresh_token) {
    const error = new Error('NOT_AUTHORIZED');
    error.code = 'NOT_AUTHORIZED';
    throw error;
  }

  const url = new URL('https://openapi.baidu.com/oauth/2.0/token');
  url.searchParams.set('grant_type', 'refresh_token');
  url.searchParams.set('refresh_token', token.refresh_token);
  url.searchParams.set('client_id', config.appKey);
  url.searchParams.set('client_secret', config.secretKey);

  const response = await fetch(url,{signal:AbortSignal.timeout(18000)});
  const payload = await response.json();
  if (!response.ok || payload.error) throw new Error(JSON.stringify(payload));

  const nextToken = {
    ...token,
    ...payload,
    refresh_token: payload.refresh_token || token.refresh_token,
    saved_at: Date.now(),
  };
  await saveToken(nextToken);
  return nextToken;
}

async function getValidToken() {
  let token = await readToken();
  if (!token?.access_token) {
    const error = new Error('NOT_AUTHORIZED');
    error.code = 'NOT_AUTHORIZED';
    throw error;
  }
  if (tokenExpiresSoon(token)) token = await refreshToken(token);
  return token;
}

function isImage(item) {
  return /\.(jpe?g|png|webp|gif)$/i.test(item.server_filename || '');
}

function toPhoto(item) {
  return {
    title: item.server_filename || 'Photo',
    date: item.server_mtime
      ? new Date(item.server_mtime * 1000).toISOString().slice(0, 7).replace('-', '.')
      : 'Baidu Netdisk',
    url: item.thumbs?.url3 || item.thumbs?.url2 || item.thumbs?.url1 || item.dlink || '',
    note: item.path || '',
  };
}

async function listDirectory(token, directory, start = 0, limit = 100) {
  const url = new URL('https://pan.baidu.com/rest/2.0/xpan/file');
  url.searchParams.set('method', 'list');
  url.searchParams.set('access_token', token.access_token);
  url.searchParams.set('dir', directory || '/');
  url.searchParams.set('start', String(start));
  url.searchParams.set('limit', String(limit));
  url.searchParams.set('web', '1');

  const response = await fetch(url,{signal:AbortSignal.timeout(18000)});
  const payload = await response.json();
  if (!response.ok || (payload.errno && payload.errno !== 0)) {
    if (payload.errno === -9) {
      throw new Error(`Directory not found or not accessible: ${directory}`);
    }
    throw new Error(JSON.stringify(payload));
  }
  return Array.isArray(payload.list) ? payload.list : [];
}

async function scanPhotos(token, directory, depth, photos, visited) {
  if (depth > maxDepth || photos.length >= maxPhotos || visited.has(directory)) return;
  visited.add(directory);

  const items = await listDirectory(token, directory);
  const folders = [];

  for (const item of items) {
    if (item.isdir === 1) {
      if (item.path) folders.push(item.path);
      continue;
    }
    if (isImage(item)) {
      const photo = toPhoto(item);
      if (photo.url) photos.push(photo);
      if (photos.length >= maxPhotos) return;
    }
  }

  for (const folder of folders) {
    await scanPhotos(token, folder, depth + 1, photos, visited);
    if (photos.length >= maxPhotos) return;
  }
}

async function listPhotos(directory) {
  const token = await getValidToken();
  const photos = [];
  await scanPhotos(token, directory || '/', 0, photos, new Set());
  return photos;
}

const server = http.createServer(async (req, res) => {
  try {
    if (req.method === 'OPTIONS') return json(res, 204, {});

    const url = new URL(req.url, 'http://127.0.0.1');
    if(url.pathname==='/local/scan')return await renderScan(req,res,mobileAccess);
    const admin = authorized(req,process.env.DRIVE_KEY);
    if(url.pathname.startsWith('/v4/')) {
      if(!admin || req.method!=='POST') return json(res,401,{error:'DENIED'});
      if(!config.appKey || !config.secretKey) return json(res,503,{error:'NOT_CONFIGURED'});
      if(url.pathname==='/v4/login') return json(res,200,{url:authUrl()});
      if(url.pathname==='/v4/access'){
        const token=await mobileAccess();
        return json(res,200,{access_token:token.access_token,expires_at:token.saved_at+Number(token.expires_in)*1000});
      }
      return json(res,404,{error:'NOT_FOUND'});
    }
    // Reverse proxies should expose only /v4/ and the exact callback path.
    if (url.pathname !== '/auth/callback' && !admin) return json(res,401,{error:'DENIED'});

    if (url.pathname === '/health') {
      const token = await readToken();
      return json(res, 200, {
        ok: true,
        authorized: Boolean(token?.access_token),
        expiresSoon: tokenExpiresSoon(token),
        redirectUri: config.redirectUri,
        maxDepth,
        maxPhotos,
        authUrl: `http://127.0.0.1:${config.port}/auth/start`,
      });
    }

    if (url.pathname === '/auth/start') {
      if (!config.appKey || !config.secretKey) return json(res,503,{error:'NOT_CONFIGURED'});
      res.writeHead(302, {Location: authUrl()});
      return res.end();
    }

    if (url.pathname === '/auth/callback') {
      const code = url.searchParams.get('code');
      const state = url.searchParams.get('state');
      if (!state || !(states.get(state) > Date.now())) {
        return html(res, 400, '<h1>Authorization expired. Please start again.</h1>');
      }
      states.delete(state);
      if (!code) return html(res, 400, '<h1>Authorization failed</h1><p>No code received.</p>');
      await exchangeCode(code);
      return html(res, 200, '<h1>授权完成</h1><p>请打开本机的「网盘扫码.html」，用布丁手账扫描授权码。</p>');
    }

    if (url.pathname === '/photos') {
      const directory = url.searchParams.get('dir') || '/';
      const photos = await listPhotos(directory);
      return json(res, 200, {photos, count: photos.length});
    }

    return json(res, 404, {error: 'Not found'});
  } catch (error) {
    if (error.code === 'NOT_AUTHORIZED') {
      return json(res, 401, {
        error: 'NOT_AUTHORIZED',
        message: 'Backend is not authorized. Open /auth/start once.',
        authUrl: `http://127.0.0.1:${config.port}/auth/start`,
      });
    }
    return json(res, 500, {error: 'BAIDU_REQUEST_FAILED'});
  }
});

server.listen(config.port, '127.0.0.1', () => {
  console.log(`Kid photo backend: http://127.0.0.1:${config.port}`);

  console.log('Baidu login:', config.appKey && config.secretKey ? 'configured' : 'not configured');

});
