// Create the paired device secrets locally. Never write their values to stdout.
import {randomBytes} from 'node:crypto';
import {mkdir, writeFile} from 'node:fs/promises';
import {fileURLToPath} from 'node:url';
import path from 'node:path';

const root = path.dirname(fileURLToPath(import.meta.url));
const key = () => randomBytes(32).toString('hex');
const config = [
  '# 请勿发送或提交本文件。仅限本人在本机使用。',
  'DRIVE_KEY=' + key(),
  '# 下面两项只在本机填写百度开放平台提供的新应用凭据。',
  'BAIDU_APP_KEY=',
  'BAIDU_SECRET_KEY=',
  '# 在百度网盘应用后台登记此 Mac 本机回调地址。',
  'BAIDU_REDIRECT_URI=http://127.0.0.1:8787/auth/callback',
  'PORT=8787',
  '',
].join('\n');

await mkdir(path.join(root, '.data'), {recursive: true, mode: 0o700});
try {
  await writeFile(path.join(root, '.env'), config, {flag: 'wx', mode: 0o600});
  console.log('已创建本机配置。已生成本机网盘助手密钥。');
} catch (error) {
  if (error.code !== 'EEXIST') throw error;
  console.log('已有本机配置，未修改密钥。');
}
