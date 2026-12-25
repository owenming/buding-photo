import { blank, sample, byDate, type Journal, type Media, type Milestone } from './model'
import { Drive, familyApp, personalRoot, parseCode, validName, type Grant } from './drive'

const localKey = 'buding.local.v1'
const grantKey = 'buding.baidu.grant.v1'
interface Connection {
  drive: Drive
  grant: Grant
  recordsKey: string
  uk: string
  remembered: boolean
}
let connection: Connection | undefined
let state: Journal | undefined
let restoring: Promise<void> | undefined
let pending: Promise<Journal> | undefined
let version = 0
let refreshed = 0
export function current() { return state || blank() }
export function isDirect() { return !!connection }
export function status() {
  const c = connection
  return {online: !!c, personalMissing: !!c?.drive.personalMissing, expires: c?.grant.expires || 0,
    remembered: !!c?.remembered}
}

function invalidate() {
  version++
  refreshed = 0
  pending = undefined
}
function encryptedStorage() {
  return wx.canIUse?.('setStorage.object.encrypt') && wx.canIUse?.('getStorage.object.encrypt')
}
async function restore() {
  if (!encryptedStorage()) return
  try {
    const {data} = await wx.getStorage({key: grantKey, encrypt: true})
    const {grant, uk} = data
    if (!/^\d+$/.test(uk)) return
    const validated = parseCode(JSON.stringify({type: 'buding-drive-v1', access_token: grant.token,
      expires_at: grant.expires}))
    connection = makeConnection(validated, uk, true)
  } catch {
    // Missing, invalid or expired authorizations must never be used for a network request.
    if (wx.getStorageInfoSync().keys.includes(grantKey)) {
      wx.removeStorageSync(grantKey)
      throw new Error('网盘授权不可用，已切回本机。请在「家人」重新扫码')
    }
  }
}
function makeConnection(grant: Grant, uk: string, remembered: boolean, drive = new Drive(grant)) {
  return {drive, grant, remembered, recordsKey: 'buding.drive.' + uk + '.combined.v2', uk}
}
// Older versions kept a separate journal per directory. Leave the original keys intact.
function legacyRecords(uk: string) {
  const prefix = 'buding.drive.' + uk + '.'
  const family = wx.getStorageSync(prefix + familyApp)
  const personal = wx.getStorageSync(prefix + personalRoot)
  if (!family || !personal) return family || personal
  const events = new Map<string, Milestone>()
  for (const e of [...(family.events || []), ...(personal.events || [])]) events.set(e.id, e)
  return {
    ...family, baby: family.baby && family.baby !== '布丁' ? family.baby : personal.baby,
    birthday: family.birthday || personal.birthday,
    likes: [...(family.likes || []), ...(personal.likes || [])], events: Array.from(events.values()).sort(byDate)
  }
}
function journalFor(c: Connection, photos: Media[]): Journal {
  const records = wx.getStorageSync(c.recordsKey) || legacyRecords(c.uk)
  const liked = new Set<string>(records?.likes || [])
  const me = {id: 'device', name: records?.name || '我', role: 'owner' as const}
  return {...blank(), baby: records?.baby || '布丁', birthday: records?.birthday || '', me, people: [me],
    events: records?.events || [], photos: photos.map(p => ({...p, liked: liked.has(p.id)}))}
}
export async function connect(raw: string, name: string) {
  if (!validName.test(name)) throw new Error('请填写 1 到 12 个汉字、字母、数字、短横线或下划线')
  const grant = parseCode(raw)
  const drive = new Drive(grant)
  const uk = await drive.account()
  const photos = await drive.list()
  const next = makeConnection(grant, uk, false, drive)
  const j = journalFor(next, photos)
  j.me.name = name
  // Do not switch away from the current journal until the new account and list are verified.
  saveRecords(next, j)
  wx.removeStorageSync(grantKey)
  if (encryptedStorage()) {
    try {
      await wx.setStorage({key: grantKey, data: {grant, uk}, encrypt: true})
      next.remembered = true
    } catch { /* When encryption is unavailable keep this session in memory only. */ }
  }
  invalidate()
  restoring = Promise.resolve()
  connection = next
  state = j
  refreshed = Date.now()
}
export function disconnect() {
  wx.removeStorageSync(grantKey)
  invalidate()
  connection = undefined
  state = undefined
}
export async function refresh(force = false): Promise<Journal> {
  if (!restoring) restoring = restore()
  await restoring.catch(error => {
    restoring = Promise.resolve()
    state = wx.getStorageSync(localKey) || sample()
    throw error
  })
  const c = connection
  if (!c) {
    if (!state) state = wx.getStorageSync(localKey) || sample()
    return current()
  }
  if (c.grant.expires <= Date.now()) {
    disconnect()
    state = wx.getStorageSync(localKey) || sample()
    throw new Error('网盘授权到期，已切回本机，请重新扫码')
  }
  if (!force && state && Date.now() - refreshed < 300000) return state
  if (!pending) {
    const before = version
    pending = c.drive.list().then(photos => {
      if (before === version) {
        state = journalFor(c, photos)
        refreshed = Date.now()
      }
      return current()
    }).finally(() => { if (before === version) pending = undefined })
  }
  return pending
}
export async function original(photo: Media) {
  if (photo.src) return photo.src
  const c = connection
  if (!c) throw new Error('请重新连接网盘')
  const file = await c.drive.original(photo.id)
  if (c !== connection) throw new Error('网盘账号已更换')
  return file
}

function saveRecords(c: Connection, j: Journal) {
  wx.setStorageSync(c.recordsKey, {baby: j.baby, birthday: j.birthday, name: j.me.name,
    likes: j.photos.filter(p => p.liked).map(p => p.id), events: j.events})
}
function local(j: Journal) {
  try {
    if (connection) saveRecords(connection, j)
    else wx.setStorageSync(localKey, j)
  } catch { throw new Error('本机空间不足，未能保存') }
  state = j
}
export function startLocal() {
  const j = current()
  if (connection || !j.demo) return
  local({ ...blank(), me: j.me, people: j.people })
}
export async function editProfile(baby: string, birthday: string, name: string) {
  if (connection && !validName.test(name)) throw new Error('请核对称呼，不能包含空格和特殊符号')
  const me = { ...current().me, name }
  local({ ...current(), me, people: [me], baby, birthday })
}
export async function favorite(id: string, liked: boolean) {
  const j = current()
  local({ ...j, photos: j.photos.map(p => p.id === id ? {...p, liked} : p) })
}
export async function addEvent(date: string, text: string, mediaId: string) {
  const j = current()
  const event: Milestone = { id: String(Date.now()), date, text, mediaId, author: j.me.name, removable: true }
  local({ ...j, events: [event, ...j.events].sort(byDate) })
}
export async function removeEvent(id: string) {
  const j = current()
  local({ ...j, events: j.events.filter(e => e.id !== id) })
}
export interface Selection { path: string; video: boolean; thumb: string }
function save(path: string) {
  return new Promise<string>((resolve, reject) => {
    wx.getFileSystemManager().saveFile({tempFilePath: path,
      success: res => resolve(res.savedFilePath),
      fail: () => reject(new Error('本机保存失败，请检查可用空间'))})
  })
}
function discard(path: string) {
  if (path && !path.startsWith('/assets/')) wx.getFileSystemManager().unlink({filePath: path})
}
export async function importFile(file: Selection, date: string) {
  if (connection) {
    await connection.drive.upload(current().me.name, date, file.path)
    invalidate()
    return
  }
  const j = current()
  const src = await save(file.path)
  let thumb = file.video ? '' : src
  if (file.video && file.thumb) thumb = await save(file.thumb).catch(() => '')
  const photo: Media = { src, thumb, date, id: src.split('/').pop()!, author: j.me.name,
    title: file.video ? '家庭视频' : '家庭照片', video: file.video, liked: false }
  try { local({ ...j, photos: [photo, ...j.photos].sort(byDate) }) }
  catch (error) {
    discard(src)
    if (file.video) discard(thumb)
    throw error
  }
}
export function removeLocal(photo: Media) {
  const j = current()
  if (connection || j.demo) return
  local({ ...j, photos: j.photos.filter(p => p.id !== photo.id),
    events: j.events.map(e => e.mediaId === photo.id ? {...e, mediaId: ''} : e) })
  discard(photo.src)
  if (photo.video) discard(photo.thumb)
}
