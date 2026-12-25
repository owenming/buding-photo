import { journalShare, showJournalMenu } from '../../lib/share'
import { ageLabel, canRead, byDate, type Journal } from '../../lib/model'
import { current, removeEvent } from '../../lib/store'
import { compose, confirm, family, load, report, restorePosition, view, type Tap, type ViewPosition } from '../../lib/ui'

let returning: ViewPosition | undefined
let scrollTop = 0

function timeline(j: Journal, eventsOnly: boolean) {
  const media = new Map(j.photos.map(p => [p.id, p]))
  const events = j.events.map(e => ({ ...e, key: 'event-' + e.id, event: true,
    mediaId: media.has(e.mediaId) ? e.mediaId : '', thumb: media.get(e.mediaId)?.thumb || '', age: ageLabel(j.birthday, e.date) }))
  if (eventsOnly) return events
  const photos = j.photos.map(p => ({id: p.id, key: 'media-' + p.id, event: false, date: p.date,
    age: ageLabel(j.birthday, p.date), text: p.title, mediaId: p.id, thumb: p.thumb, author: p.author}))
  return events.concat(photos).sort(byDate)
}

Page({
  ...journalShare,
  onLoad() { showJournalMenu() },
  data: { rows: [] as ReturnType<typeof timeline>, limit: 30, only: false, allowed: false, ready: false },
  onShow() { this.reload() },
  onPageScroll(e: {scrollTop: number}) { scrollTop = e.scrollTop },
  onUnload() { returning = undefined; scrollTop = 0 },
  onPullDownRefresh() { this.reload(true) },
  reload(force = false) {
    const point = returning
    returning = undefined
    return load(j => { this.setData({allowed: canRead(j), ready: true}); this.render(point) }, force)
  },
  render(point?: ViewPosition) {
    const all = timeline(current(), this.data.only)
    const target = point && point.opened !== point.id
      ? all.findIndex(row => row.mediaId === point.id && (this.data.only || !row.event)) : -1
    const limit = Math.max(this.data.limit, Math.ceil((target + 1) / 30) * 30)
    const rows = all.slice(0, limit)
    if (rows.length < this.data.rows.length) this.setData({rows: []})
    let patch: Record<string, typeof rows[number]> = {}
    let count = 0
    rows.forEach((row, i) => {
      if (JSON.stringify(this.data.rows[i]) === JSON.stringify(row)) return
      patch['rows[' + i + ']'] = row
      if (++count % 30 === 0) { this.setData(patch); patch = {} }
    })
    this.setData({...patch, limit}, () => {
      if (point && rows.length) restorePosition(point, target >= 0 ? '#row-' + target : undefined)
    })
  },
  onReachBottom() {
    if (this.data.rows.length === this.data.limit) {
      this.setData({limit: this.data.limit + 30})
      this.render()
    }
  },
  filter() { this.setData({only: !this.data.only, limit: 30}); this.render() },
  add() { compose('event') },
  open(e: Tap) { returning = view(current().photos, e.currentTarget.dataset.id, false, scrollTop) },
  async remove(e: Tap) {
    if (!await confirm('删除这条成长记录？', '关联的照片和视频会保留。', '删除')) return
    try { await removeEvent(e.currentTarget.dataset.id); this.reload() }
    catch (error) { report(error) }
  },
  family
})
