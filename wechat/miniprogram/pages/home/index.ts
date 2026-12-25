import { journalShare, showJournalMenu } from '../../lib/share'
import { ageLabel, canRead, today, type Media } from '../../lib/model'
import { album, compose, family, growth, load, view, type Tap, type ViewPosition } from '../../lib/ui'
import { current, isDirect } from '../../lib/store'

let returning: ViewPosition | undefined

Page({
  ...journalShare,
  onLoad() { showJournalMenu() },
  data: {
    baby: '', age: '', covers: [] as Media[], strip: [] as Media[],
    index: 0, total: 0, demo: false, online: false, allowed: false, ready: false, memory: false
  },
  onShow() { this.reload() },
  onUnload() { returning = undefined },
  onPullDownRefresh() { this.reload(true) },
  reload(force = false) {
    const last = returning?.id || this.data.covers[this.data.index]?.id
    returning = undefined
    return load(j => {
      const day = today()
      const memory = j.photos.filter(p => p.date && p.date < day && p.date.slice(5) === day.slice(5))
      const available = j.photos.filter(p => p.thumb)
      const selected = Math.max(0, available.findIndex(p => p.id === last))
      const start = Math.floor(selected / 8) * 8
      const covers = available.slice(start, start + 8)
      this.setData({
        baby: j.baby, age: ageLabel(j.birthday, day), total: j.photos.length,
        demo: j.demo, online: isDirect(), allowed: canRead(j), ready: true, covers, memory: memory.length > 0,
        index: selected - start,
        strip: (memory.length ? memory : j.photos).slice(0, 4)
      })
    }, force)
  },
  fallback(e: WechatMiniprogram.ImageError) {
    const n = Number(e.currentTarget.dataset.index)
    const item = this.data.covers[n]
    if (item && item.thumb !== '/assets/pudding.png') {
      this.setData({['covers[' + n + '].thumb']: '/assets/pudding.png'})
    }
  },
  slide(e: WechatMiniprogram.SwiperChange) { this.setData({index: e.detail.current}) },
  open(e: Tap) { returning = view(current().photos, e.currentTarget.dataset.id) },
  play() {
    const photos = current().photos
    if (photos.length) returning = view(photos, this.data.covers[this.data.index]?.id || photos[0].id, true)
  },
  add() { compose('media') },
  album, family, growth
})
