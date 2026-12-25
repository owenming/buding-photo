import { md5, sha256, bytesToHex } from './hashes.js'
import { byDate, validDay, type Media } from './model'

const block = 4 * 1024 * 1024
const base = 'https://pan.baidu.com/rest/2.0/xpan/'
const parts = 'https://d.pcs.baidu.com/rest/2.0/pcs/superfile2'
const expired = '网盘授权已过期，请到「家人」重新扫码'
export const validName = /^[a-zA-Z0-9_\u3400-\u9fff-]{1,12}$/
export const familyApp = '无敌布丁'
export const familyRoot = '/apps/' + familyApp + '/布丁家庭相册'
export const personalRoot = '/我的资源/宝宝照片'
export interface Grant { token: string; expires: number }
interface Row {
  path: string; server_filename: string; isdir: number; fs_id: string; shoot_time?: number
  thumbs?: {url1?: string; url2?: string; url3?: string}; dlink?: string
}
interface Result {
  errno?: number; error_code?: number; uk?: string; list?: Row[]; return_type?: number
  uploadid?: string; block_list?: number[]; md5?: string; fs_id?: string; path?: string
}
type Fields = Record<string, string>

export function parseCode(raw: string): Grant {
  let code
  try { code = JSON.parse(raw) } catch {}
  if (code?.type !== 'buding-drive-v1' || typeof code.access_token !== 'string' ||
      !/^[A-Za-z0-9._~-]{10,2048}$/.test(code.access_token) || !Number.isSafeInteger(code.expires_at)) {
    throw new Error('请扫描 Mac 助手的百度网盘授权码')
  }
  if (code.expires_at <= Date.now() + 60000) throw new Error('授权码已过期，请重新生成')
  return {token: code.access_token, expires: code.expires_at}
}

function encode(fields: Fields) {
  return Object.keys(fields).map(k => k + '=' + encodeURIComponent(fields[k])).join('&')
}

// Preserve the original decimal representation before the JS JSON decoder rounds long IDs.
function decode(status: number, raw: string, accepted: number[]): Result {
  if (status === 401) throw new Error(expired)
  let data: Result
  try {
    data = JSON.parse(raw.replace(/("(?:fs_id|uk)"\s*:\s*)(\d+)(?=\s*[,}])/g, '$1"$2"'))
  } catch { throw new Error('网盘返回异常，请重试') }
  const code = Number(data?.errno ?? data?.error_code ?? 0)
  if ([110, 111, -6, 31045].includes(code)) throw new Error(expired)
  if (code === -10) throw new Error('网盘剩余空间不足')
  if (status !== 200 || !data || (code && !accepted.includes(code))) {
    throw new Error('网盘请求失败（' + code + '），请核对应用名称和授权')
  }
  return data
}

function request(url: string, body?: Fields, accepted: number[] = []): Promise<Result> {
  return new Promise((resolve, reject) => {
    wx.request<string>({
      url, method: body ? 'POST' : 'GET', data: body ? encode(body) : undefined,
      header: body ? {'content-type': 'application/x-www-form-urlencoded'} : {},
      dataType: 'text', responseType: 'text',
      success(res) {
        try { resolve(decode(res.statusCode, res.data, accepted)) } catch (e) { reject(e) }
      },
      fail: () => reject(new Error('无法连接百度网盘，请检查网络和 request 合法域名'))
    })
  })
}

function thumbnail(file: Row, token: string) {
  const url = file.thumbs?.url3 || file.thumbs?.url2 || file.thumbs?.url1 || ''
  if (!/^https?:\/\/(?:[\w-]+\.)+(?:baidu|baidupcs|bdstatic)\.com\//i.test(url) ||
      url.includes(token) || /access_token=/i.test(url)) return ''
  return url.replace(/^http:/i, 'https:')
}
// Request a larger rendition only on Baidu's thumbnail host. Keep the signed URL out of logs.
export function photoPreview(thumb: string) {
  if (!/^https:\/\/thumbnail[0-9]*\.baidupcs\.com\//i.test(thumb)) return thumb
  return thumb.replace(/([?&]size=)c[0-9]+_u[0-9]+(?=&|$)/, '$1c1600_u1600')
}
function captureDate(row: Row) {
  const match = row.server_filename.match(/(?:^|\D)((?:19|20)\d\d)[._-]?(\d\d)[._-]?(\d\d)(?!\d)/)
  const date = match ? match.slice(1).join('-') : ''
  const shot = Number(row.shoot_time)
  return validDay(date) ? date : shot > 0 && shot < 4102444800 ?
    new Date((shot + 28800) * 1000).toISOString().slice(0, 10) : ''
}
function download(url: string): Promise<string> {
  return new Promise((resolve, reject) => {
    // Never surface a signed URL or credential in a toast.
    const fail = (err?: {errMsg?: string}) => {
      const msg = err?.errMsg || ''
      reject(new Error(/domain|域名/i.test(msg) ? '下载失败，微信未允许此下载域名'
        : /timeout|timed out/i.test(msg) ? '下载超时，请稍后重试' : '下载失败，请稍后重试'))
    }
    wx.downloadFile({
      url, header: {'User-Agent': 'pan.baidu.com'},
      success(res) {
        if (res.statusCode === 200 && res.tempFilePath) resolve(res.tempFilePath)
        else reject(new Error('下载失败（HTTP ' + res.statusCode + '）'))
      }, fail
    })
  })
}

export class Drive {
  personalMissing = false
  private listed = new Map<string, string>()
  private cache = new Map<string, Promise<string>>()
  constructor(private readonly grant: Grant) {}
  private query(method: string, args: Fields) {
    if (this.grant.expires <= Date.now()) throw new Error(expired)
    return '?' + encode({method, access_token: this.grant.token, ...args})
  }
  private api(method: string, args: Fields, body?: Fields, accepted: number[] = []) {
    const endpoint = method === 'uinfo' ? 'nas' : method === 'filemetas' ? 'multimedia' : 'file'
    return request(base + endpoint + this.query(method, args), body, accepted)
  }
  async account() {
    const {uk} = await this.api('uinfo', {})
    if (!uk || !/^[1-9]\d*$/.test(uk)) throw new Error('无法确认网盘账号，请检查授权')
    return uk
  }
  async list(): Promise<Media[]> {
    const photos: Media[] = []
    const paths = new Map<string, string>()
    const dirs = new Map([
      [familyRoot, {author: '家人', personal: false}],
      [personalRoot, {author: '个人网盘', personal: true}]
    ])
    let missing = false
    for (const [dir, {author, personal}] of dirs) {
      const seen = new Set<string>()
      for (let start = 0; ; start += 500) {
        const res = await this.api('list', {dir, web: '1', start: String(start), limit: '500'}, undefined, [-9])
        if (res.errno === -9) {
          if (dir === personalRoot) missing = true
          break // One missing directory must not hide the other album.
        }
        const rows = res.list
        if (!Array.isArray(rows) || (rows.length && seen.has(rows[0].path))) throw new Error('网盘列表不完整，请重新刷新')
        if (rows.length) seen.add(rows[0].path)
        for (const row of rows) {
          const name = row.server_filename
          if (!name || name === '.' || name === '..' || /[\\/]/.test(name) || row.path !== dir + '/' + name) continue
          if (row.isdir === 1) {
            const person = name.slice(0, -2)
            if (dirs.has(row.path)) continue
            if (personal) dirs.set(row.path, {author: name, personal: true})
            else if (dir === familyRoot && name.endsWith('上传') && validName.test(person)) {
              dirs.set(row.path, {author: person, personal: false})
            }
            continue
          }
          const id = String(row.fs_id)
          if (!/^[1-9]\d*$/.test(id) || paths.has(id) || !/\.(jpe?g|png|gif|webp|mp4|mov|m4v)$/i.test(name)) continue
          paths.set(id, row.path)
          const video = /\.(mp4|mov|m4v)$/i.test(name)
          photos.push({id, author, personal, video, date: captureDate(row), title: personal ? author : video ? '家庭视频' : '家庭照片',
            src: '', thumb: thumbnail(row, this.grant.token), liked: false})
        }
        if (rows.length < 500) break
      }
    }
    for (const id of this.cache.keys()) if (this.listed.get(id) !== paths.get(id)) this.cache.delete(id)
    this.personalMissing = missing
    this.listed = paths
    return photos.sort(byDate)
  }
  async original(id: string): Promise<string> {
    const path = this.listed.get(id)
    if (!path) throw new Error('请刷新家庭相册')
    if (this.grant.expires <= Date.now()) throw new Error(expired)
    const cached = this.cache.get(id)
    if (cached) return cached
    const task = this.fetchFile(id, path)
    this.cache.set(id, task)
    if (this.cache.size > 8) this.cache.delete(this.cache.keys().next().value!)
    try { return await task }
    catch (error) { this.cache.delete(id); throw error }
  }
  private async fetchFile(id: string, path: string) {
    const {list} = await this.api('filemetas', {fsids: '[' + id + ']', dlink: '1', thumb: '0'})
    const file = list?.[0]
    if (list?.length !== 1 || !file || file.path !== path || String(file.fs_id) !== id || this.listed.get(id) !== path) {
      throw new Error('照片已移出家庭相册，请刷新')
    }
    const url = file.dlink
    if (!url || !/^https:\/\/(?:[\w-]+\.)+baidu\.com\//i.test(url) || /[\s\\#]|[?&]access_token=/i.test(url)) {
      throw new Error('原件链接不可用')
    }
    return download(url + (url.includes('?') ? '&' : '?') + 'access_token=' + encodeURIComponent(this.grant.token))
  }

  private async mkdir(path: string) {
    const res = await this.api('create', {}, {path, isdir: '1', size: '0', rtype: '0', block_list: '[]'}, [-8])
    if (res.errno !== -8 && res.path !== path) throw new Error('无法创建家庭相册，请核对应用名称')
  }
  async upload(name: string, date: string, source: string) {
    if (typeof BigInt === 'undefined') throw new Error('当前微信环境不支持上传校验，请更新微信')
    if (!validName.test(name) || !validDay(date)) throw new Error('请核对称呼和日期')
    const fs = wx.getFileSystemManager()
    const size = (fs.statSync(source) as WechatMiniprogram.Stats).size
    if (!size || size > 50 * 1024 * 1024) throw new Error('文件为空或超过 50 MB')
    const read = (index: number) => {
      const offset = index * block, length = Math.min(block, size - offset)
      const data = fs.readFileSync(source, undefined, offset, length)
      if (typeof data === 'string' || data.byteLength !== length) throw new Error('读取文件失败')
      return new Uint8Array(data)
    }
    const hashes: string[] = []
    let ext = ''
    for (let i = 0; i * block < size; i++) {
      const data = read(i)
      if (!i) ext = extension(data)
      hashes.push(bytesToHex(md5(data)))
      await new Promise(resolve => setTimeout(resolve, 0))
    }
    const digest = bytesToHex(sha256(Uint8Array.from(hashes.join('').split('').map(c => c.charCodeAt(0)))))
    const folder = familyRoot + '/' + name + '上传'
    const path = folder + '/' + date.replace(/-/g, '.') + '_' + digest + '.' + ext
    await this.mkdir(familyRoot)
    await this.mkdir(folder)
    const fields = {path, size: String(size), isdir: '0', rtype: '0', block_list: JSON.stringify(hashes)}
    const pre = await this.api('precreate', {}, {...fields, autoinit: '1'}, [-8])
    if (pre.errno === -8 || pre.return_type === 2) return
    const uploadid = pre.uploadid
    if (!uploadid || !Array.isArray(pre.block_list)) throw new Error('无法准备上传，请检查网盘权限')
    for (const index of pre.block_list) {
      if (!Number.isInteger(index) || !hashes[index]) throw new Error('网盘分片序号错误')
      const data = read(index)
      if (bytesToHex(md5(data)) !== hashes[index]) throw new Error('文件已变化，请重新选择')
      const url = parts + this.query('upload', {type: 'tmpfile', path, uploadid, partseq: String(index)})
      const temp = wx.env.USER_DATA_PATH + '/buding-part-' + Date.now() + '-' + index
      try {
        fs.writeFileSync(temp, data.buffer as ArrayBuffer)
        const part = await sendFile(url, temp)
        if (part.md5 !== hashes[index]) throw new Error('上传校验失败，请重试')
      } finally {
        try { fs.unlinkSync(temp) } catch {}
      }
    }
    const result = await this.api('create', {}, {...fields, uploadid}, [-8])
    if (result.errno !== -8 && (!result.fs_id || result.path !== path)) throw new Error('上传未确认，请刷新相册')
  }
}

function sendFile(url: string, filePath: string): Promise<Result> {
  return new Promise((resolve, reject) => {
    wx.uploadFile({
      url, filePath, name: 'file',
      success(res) {
        try { resolve(decode(res.statusCode, res.data, [])) } catch (error) { reject(error) }
      },
      fail: () => reject(new Error('分片上传失败，请检查 uploadFile 合法域名'))
    })
  })
}
function extension(data: Uint8Array) {
  const hex = bytesToHex(data.subarray(0, 8))
  if (hex.startsWith('ffd8ff')) return 'jpg'
  if (hex === '89504e470d0a1a0a') return 'png'
  const header = String.fromCharCode(...data.subarray(0, 12))
  if (header.startsWith('RIFF') && header.slice(8) === 'WEBP') return 'webp'
  if (/^GIF8[79]a/.test(header)) return 'gif'
  if (header.slice(4, 8) === 'ftyp') {
    if (header.slice(8) === 'qt  ') return 'mov'
    if (/^(isom|iso[2-9]|mp4[12]|avc1|M4V )$/.test(header.slice(8))) return 'mp4'
  }
  throw new Error('请使用 JPG、PNG、GIF、WebP、MP4 或 MOV')
}
