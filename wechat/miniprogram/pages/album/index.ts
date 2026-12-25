import { journalShare, showJournalMenu } from '../../lib/share'
import { groups, canRead, type Media } from '../../lib/model'
import { current, isDirect } from '../../lib/store'
import { compose, family, load, restorePosition, view, type Tap, type ViewPosition } from '../../lib/ui'

let returning: ViewPosition | undefined
let scrollTop = 0

Page({
  ...journalShare,
  onLoad() { showJournalMenu() },
  data: {
    online: false, allowed: false, ready: false, filters: ['全部', '照片', '视频', '收藏'],
    filter: 0, count: 0, limit: 60, months: [] as ReturnType<typeof groups>
  },
  onShow() { this.reload() },
  onPageScroll(e: {scrollTop: number}) { scrollTop = e.scrollTop },
  onUnload() { returning = undefined; scrollTop = 0 },
  onPullDownRefresh() { this.reload(true) },
  reload(force = false) {
    const point = returning
    returning = undefined
    return load(j => {
      const online = isDirect()
      const changed = online !== this.data.online
      this.setData({online, allowed: canRead(j), ready: true,
        ...(changed ? {filter: 0, limit: 60} : {})})
      this.render(changed ? undefined : point)
    }, force)
  },
  filtered(): Media[] {
    const f = this.data.filter
    return current().photos.filter(p => !f || (f === 1 ? !p.video : f === 2 ? p.video : p.liked))
  },
  render(point?: ViewPosition) {
    const photos = this.filtered()
    const found = point ? photos.findIndex(p => p.id === point.id) : -1
    // A favorite may have been removed in the viewer. Keep the nearest remaining tile.
    const target = found >= 0 ? found : Math.min(point?.index ?? -1, photos.length - 1)
    const limit = Math.max(this.data.limit, Math.ceil((target + 1) / 60) * 60)
    const months = groups(photos.slice(0, limit))
    const old = this.data.months
    const rebuild = old.length > months.length || old.some((m, i) =>
      m.label !== months[i].label || m.items.length > months[i].items.length)
    // Never collapse an already rendered grid when returning or appending another batch.
    if (rebuild) this.setData({months: months.map(m => ({label: m.label, items: []}))})
    else if (months.length > old.length) {
      const extra: Record<string, {label: string; items: Media[]}> = {}
      for (let i = old.length; i < months.length; i++) extra['months[' + i + ']'] = {label: months[i].label, items: []}
      this.setData(extra)
    }
    let selector: string | undefined
    let offset = 0
    let patch: Record<string, Media> = {}
    let count = 0
    months.forEach((month, i) => month.items.forEach((item, n) => {
      if (offset++ === target && point && (point.id !== point.opened || found !== point.index)) {
        selector = '#tile-' + i + '-' + n
      }
      const prev = !rebuild && old[i]?.items[n]
      if (prev && prev.id === item.id && prev.thumb === item.thumb &&
          prev.liked === item.liked && prev.video === item.video) return
      patch['months[' + i + '].items[' + n + ']'] = item
      if (++count % 60 === 0) { this.setData(patch); patch = {} }
    }))
    this.setData({...patch, count: photos.length, limit}, () => {
      if (point && photos.length) restorePosition(point, selector)
    })
  },
  choose(e: Tap) {
    this.setData({filter: Number(e.currentTarget.dataset.index), limit: 60})
    this.render()
  },
  onReachBottom() {
    if (this.data.limit < this.data.count) {
      this.setData({limit: this.data.limit + 60})
      this.render()
    }
  },
  open(e: Tap) { returning = view(this.filtered(), e.currentTarget.dataset.id, false, scrollTop) },
  add() { compose('media') },
  family
})
