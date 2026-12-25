import { current, isDirect, refresh, startLocal } from './store'
import { canRead, type Journal, type Media } from './model'

export function message(title: string) {
  wx.showToast({ title, icon: 'none', duration: 2400 })
}
export function report(error: unknown) {
  message(error instanceof Error ? error.message : '操作未完成，请重试')
}
export async function confirm(title: string, content: string, confirmText = '确定') {
  const result = await wx.showModal({ title, content, confirmText, confirmColor: '#416b34' })
  return result.confirm
}
export async function load(render: (j: Journal) => void, force = false) {
  try { render(await refresh(force)) }
  catch (error) { render(current()); report(error) }
  finally { wx.stopPullDownRefresh() }
}
export function family() { wx.switchTab({url: '/pages/family/index'}) }
export function album() { wx.switchTab({url: '/pages/album/index'}) }
export function growth() { wx.switchTab({url: '/pages/growth/index'}) }
export async function writable() {
  if (!canRead(current())) { family(); return false }
  if (!isDirect() && current().demo) {
    if (!await confirm('开始自己的手账？', '示例照片和示例记录将隐藏。新内容仅保存在本机，请保留原件。', '开始记录')) return false
    startLocal()
  }
  return true
}
export async function compose(kind: 'media' | 'event') {
  try {
    if (await writable()) wx.navigateTo({url: '/pages/compose/index?kind=' + kind})
  } catch (e) { report(e) }
}
let selection: string[] = []
export interface ViewPosition { opened: string; id: string; index: number; scrollTop: number }
let position: ViewPosition | undefined
export function view(items: Media[], id: string, play = false, scrollTop = 0) {
  if (!items.length) return
  selection = items.map(p => p.id)
  position = {opened: id, id, index: selection.indexOf(id), scrollTop}
  wx.navigateTo({ url: '/pages/viewer/index?id=' + encodeURIComponent(id) + '&play=' + Number(play) })
  return position
}
// Update as slides change, before the previous page's onShow runs.
export function viewed(id: string, index: number) {
  if (position) { position.id = id; position.index = index }
}
export function restorePosition(point: ViewPosition, selector?: string) {
  const previous = () => wx.pageScrollTo({scrollTop: point.scrollTop, duration: 0})
  if (!selector) return previous()
  wx.pageScrollTo({selector, offsetTop: -Math.round(wx.getWindowInfo().windowHeight / 3),
    duration: 0, fail: previous})
}
export function playlist() {
  const map = new Map(current().photos.map(p => [p.id, p]))
  return selection.map(id => map.get(id)).filter((p): p is Media => !!p)
}
export type Tap = WechatMiniprogram.TouchEvent
