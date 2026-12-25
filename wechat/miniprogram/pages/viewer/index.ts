import { photoPreview } from '../../lib/drive'
import { journalShare, shareImage } from '../../lib/share'
import type { Media } from '../../lib/model'
import { current, favorite, isDirect, original, removeLocal } from '../../lib/store'
import { confirm, message, playlist, report, viewed } from '../../lib/ui'

let timer = 0
let requestId = 0
let shareId = 0
let items: Media[] = []

// Keep only the current item and its two neighbors in the WeChat rendering layer.
function windowOf(position: number, index: number) {
  if (items.length <= 3) return items.slice()
  const slides: Media[] = []
  for (const offset of [-1, 0, 1]) {
    slides[(index + offset + 3) % 3] = items[(position + offset + items.length) % items.length]
  }
  return slides
}

function previewFor(item: Media) {
  return item.video || item.src ? '' : photoPreview(item.thumb)
}

Page({
  onShareAppMessage: journalShare.onShareAppMessage,
  data: {
    photos: [] as Media[], total: 0, position: 0, index: 0, playing: false,
    removable: false, saving: false, sharing: false, failed: false, previewSrc: '', retryOriginal: false
  },
  onLoad(options) {
    items = playlist().map(p => ({...p}))
    if (!items.length) { wx.switchTab({url: '/pages/album/index'}); return }
    const position = Math.max(0, items.findIndex(p => p.id === decodeURIComponent(options.id || '')))
    const index = position % 3
    this.setData({photos: windowOf(position, index), previewSrc: previewFor(items[position]), failed: false, retryOriginal: false, total: items.length, position, index,
      playing: options.play === '1', removable: !isDirect() && !current().demo})
  },
  onShow() { this.prepare() },
  async prepare() {
    clearTimeout(timer)
    const item = this.data.photos[this.data.index]
    if (!item) return
    if (item.src || (this.data.playing && this.data.previewSrc)) {
      this.schedule()
      return
    }
    await this.fetchOriginal(false)
  },
  retry() { return this.fetchOriginal(true) },
  async fetchOriginal(manual: boolean) {
    const id = ++requestId
    const {index, photos} = this.data
    const item = photos[index]
    this.setData({failed: false, retryOriginal: false})
    try {
      const path = await original(item)
      if (requestId !== id) return
      this.setData({['photos[' + index + '].src']: path}, () => this.schedule())
    } catch (error) {
      if (requestId !== id) return
      if (this.data.previewSrc) {
        this.setData({retryOriginal: true})
        if (manual) report(error)
      } else {
        this.failed()
        report(error)
      }
    }
  },
  imageError(e: WechatMiniprogram.ImageError) {
    const {index, photos, previewSrc, retryOriginal} = this.data
    const item = photos[index]
    const {id, source} = e.currentTarget.dataset
    if (!item || item.id !== id || source !== (item.src || previewSrc)) return
    if (item.src) {
      if (!previewSrc) return this.failed()
      this.setData({['photos[' + index + '].src']: '', retryOriginal: true})
    } else if (previewSrc !== item.thumb && item.thumb) {
      this.setData({previewSrc: item.thumb})
    } else {
      this.setData({previewSrc: ''})
      if (retryOriginal) this.failed()
      else if (this.data.playing) { clearTimeout(timer); this.fetchOriginal(false) }
    }
  },
  onHide() { shareId++; this.setData({sharing: false}); this.stop() },
  onUnload() { shareId++; requestId++; clearTimeout(timer); items = [] },
  stop() {
    clearTimeout(timer)
    if (this.data.photos[this.data.index]?.video) wx.createVideoContext('movie').pause()
    this.setData({ playing: false })
  },
  toggle() {
    if (this.data.playing) return this.stop()
    this.setData({ playing: true })
    this.schedule()
  },
  schedule() {
    clearTimeout(timer)
    const item = this.data.photos[this.data.index]
    if (!this.data.playing || !item || !(item.src || this.data.previewSrc)) return
    if (this.data.photos[this.data.index].video) {
      wx.nextTick(() => { if (this.data.playing) wx.createVideoContext('movie').play() })
    } else timer = setTimeout(() => this.next(), 5000)
  },
  next() {
    if (!this.data.playing) return
    if (this.data.total <= 1) return this.stop()
    this.show((this.data.index + 1) % this.data.photos.length)
  },
  show(index: number) {
    const old = this.data.index
    if (index === old) return
    clearTimeout(timer)
    requestId++
    shareId++
    const step = (old + 1) % 3 === index ? 1 : -1
    const position = items.length <= 3 ? index : (this.data.position + step + items.length) % items.length
    viewed(items[position].id, position)
    this.setData({index, position, photos: windowOf(position, index), previewSrc: previewFor(items[position]), sharing: false, retryOriginal: false, failed: false}, () => this.prepare())
  },
  slide(e: WechatMiniprogram.SwiperChange) { this.show(e.detail.current) },
  failed() { this.stop(); this.setData({failed: true}) },
  preview() {
    this.stop()
    const photo = this.data.photos[this.data.index]
    const src = photo.src || this.data.previewSrc
    if (!src) return
    wx.previewImage({ urls: [src], current: src, fail: () => message('图片打开失败') })
  },
  async sharePhoto() {
    const {photos, index, previewSrc, sharing, failed} = this.data
    const photo = photos[index]
    if (sharing || failed || !photo || photo.video || !(photo.src || previewSrc)) return
    this.stop()
    const id = ++shareId
    this.setData({sharing: true})
    try {
      await shareImage(photo.src || previewSrc, () => id === shareId)
    } catch {
      if (id === shareId) message('暂时无法分享这张照片')
    } finally {
      if (id === shareId) this.setData({sharing: false})
    }
  },
  async like() {
    const {position, saving} = this.data
    if (saving) return
    const photo = items[position]
    const liked = !photo.liked
    this.setData({saving: true})
    try {
      await favorite(photo.id, liked)
      photo.liked = liked
      const slot = this.data.photos.findIndex(p => p.id === photo.id)
      if (slot >= 0) this.setData({ ['photos[' + slot + '].liked']: liked })
    } catch (error) { report(error) }
    finally { this.setData({saving: false}) }
  },
  async remove() {
    this.stop()
    if (!await confirm('从本机手账移除？', '系统相册里的原件不受影响。', '移除')) return
    try { removeLocal(this.data.photos[this.data.index]); wx.navigateBack() }
    catch (e) { report(e) }
  }
})
