export type Role = 'owner' | 'member' | 'pending' | 'guest'
export interface Person { id: string; name: string; role: Role }
export interface Media {
  id: string
  date: string
  title: string
  author: string
  personal?: boolean
  video: boolean
  src: string
  thumb: string
  liked: boolean
}
export interface Milestone {
  id: string
  date: string
  text: string
  author: string
  mediaId: string
  removable?: boolean
}
export interface Journal {
  baby: string
  birthday: string
  me: Person
  people: Person[]
  photos: Media[]
  events: Milestone[]
  demo: boolean
}
export function blank(): Journal {
  return { baby: '布丁', birthday: '', me: { id: '', name: '', role: 'guest' },
    people: [], photos: [], events: [], demo: false }
}
export function canRead(j: Journal) {
  return j.me.role === 'member' || j.me.role === 'owner'
}
export function today(date = new Date()) {
  return [date.getFullYear(), date.getMonth() + 1, date.getDate()]
    .map(n => n < 10 ? '0' + n : String(n)).join('-')
}
export function validDay(day: string) {
  if (!/^(19|20)\d\d-\d\d-\d\d$/.test(day)) return false
  const date = new Date(day + 'T12:00:00Z')
  return !isNaN(date.getTime()) && date.toISOString().slice(0, 10) === day
}
export function ageLabel(birthday: string, end: string) {
  if (!validDay(birthday) || birthday > end) return ''
  const [y, m, d] = birthday.split('-').map(Number)
  const [ey, em, ed] = end.split('-').map(Number)
  const months = (ey - y) * 12 + em - m - (ed < d ? 1 : 0)
  if (months < 1) return '第 ' + (1 + (Date.parse(end) - Date.parse(birthday)) / 86400000) + ' 天'
  return (months >= 12 ? Math.floor(months / 12) + ' 岁 ' : '') +
    (months % 12 ? months % 12 + ' 个月' : '')
}
export function byDate(a: {date: string}, b: {date: string}) {
  return b.date.localeCompare(a.date)
}
export function groups(items: Media[]) {
  const map = new Map<string, Media[]>()
  for (const item of items) {
    const key = item.date ? item.date.slice(0, 4) + ' 年 ' + Number(item.date.slice(5, 7)) + ' 月' : '日期未知'
    if (!map.has(key)) map.set(key, [])
    map.get(key)!.push(item)
  }
  return Array.from(map, ([label, items]) => ({ label, items }))
}
export function sample(): Journal {
  const me: Person = { id: 'local', name: '我', role: 'owner' }
  const photos = [
    ['5','公园散步','2026-10-04'], ['0','生日快乐','2026-10-02'],
    ['1','第一次看海','2025-08-19'], ['2','周末在家','2025-06-13'],
    ['4','春天的笑脸','2025-03-08'], ['3','满月啦','2023-11-02']
  ].map(([id, title, date]) => {
    const src = '/assets/sample' + id + '.jpg'
    return { id, title, date, src, thumb: src, video: false, author: '示例', liked: false }
  })
  const notes: [number, string][] = [
    [1, '三岁啦！第一次自己吹灭蜡烛。'], [2, '第一次踩在软软的沙滩上。'], [5, '布丁满月啦。']
  ]
  const events = notes.map(([i, text]) => ({
    id: String(i), date: photos[i].date, text, author: '示例', mediaId: photos[i].id
  }))
  return { ...blank(), me, people: [me], photos, events, birthday: '2023-10-02', demo: true }
}
