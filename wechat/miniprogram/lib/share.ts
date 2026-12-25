import { message } from './ui'

const home = '/pages/home/index'
const title = '疯狂的布丁 · 一起收藏长大的每一天'
const imageUrl = '/assets/pudding.png'

// Keep the card independent of page state. WeChat otherwise uses a screenshot
// for chat and can inherit the current query string for Moments.
export const journalShare = {
  onShareAppMessage() { return {title, imageUrl, path: home} },
  onShareTimeline() { return {title, imageUrl, query: 'from=timeline'} }
}

export function showJournalMenu() {
  wx.showShareMenu({menus: ['shareAppMessage', 'shareTimeline'], fail() {
    wx.showShareMenu({menus: ['shareAppMessage'], fail() {}})
  }})
}

function localImage(path: string) {
  return /^(?:wxfile:\/\/|https?:\/\/(?:tmp|usr|store)\/|\/(?!\/))/.test(path)
}

function longPress(src: string) {
  wx.previewImage({
    urls: [src], current: src, showmenu: true,
    success: () => message('长按照片可分享'),
    fail: () => message('暂时无法分享这张照片')
  })
}

// Only a user-selected local image enters the native share menu. Never forward
// a remote thumbnail URL, the viewer route or any of the drive credentials.
export async function shareImage(src: string, stillCurrent: () => boolean) {
  if (!src || !stillCurrent()) return
  if (typeof wx.showShareImageMenu !== 'function') return longPress(src)
  let path = src
  if (!localImage(path)) {
    try {
      path = (await wx.getImageInfo({src})).path
    } catch {
      if (stillCurrent()) longPress(src)
      return
    }
  }
  if (!stillCurrent()) return
  if (!localImage(path)) return longPress(src)
  wx.showShareImageMenu({
    path, needShowEntrance: false, entrancePath: home,
    fail(err) {
      if (stillCurrent() && !/cancel|取消/i.test(err.errMsg)) longPress(path)
    }
  })
}
