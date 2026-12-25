import { canRead, today } from '../../lib/model'
import { addEvent, current, importFile, isDirect, type Selection } from '../../lib/store'
import { message, report } from '../../lib/ui'

Page({
  data: { event: false, date: today(), end: today(), text: '', busy: false, online: false,
    files: [] as Selection[], choices: ['不关联照片'], selected: 0, progress: '' },
  onLoad(options) {
    wx.hideShareMenu()
    const j = current()
    if (!canRead(j) || j.demo) { wx.navigateBack(); return }
    const event = options.kind === 'event'
    wx.setNavigationBarTitle({title: event ? '写下大事件' : '添加照片和视频'})
    this.setData({ event, online: isDirect(), choices: ['不关联照片', ...j.photos.map((p, i) => (i + 1) + ' · ' + (p.date || '日期未知') + ' · ' + p.title)] })
  },
  date(e: WechatMiniprogram.PickerChange) { this.setData({date: String(e.detail.value)}) },
  select(e: WechatMiniprogram.PickerChange) {
    const selected = Number(e.detail.value)
    this.setData({ selected, date: current().photos[selected - 1]?.date || this.data.date })
  },
  input(e: WechatMiniprogram.Input) { this.setData({text: e.detail.value}) },
  async choose() {
    try {
      const res = await wx.chooseMedia({count: 9, mediaType: ['image', 'video'], sourceType: ['album'], sizeType: ['original']})
      if (res.tempFiles.some(f => f.size > 50 * 1024 * 1024)) return message('单个文件不能超过 50 MB')
      this.setData({files: res.tempFiles.map(f => ({path: f.tempFilePath, video: f.fileType === 'video',
        thumb: f.fileType === 'video' ? f.thumbTempFilePath || '' : f.tempFilePath}))})
    } catch (error) {
      if (!String((error as {errMsg?: string}).errMsg).includes('cancel')) message('无法打开相册，请检查微信相册权限')
    }
  },
  async submit() {
    const { event, date, selected, files, busy } = this.data
    const text = this.data.text.trim()
    if (busy) return
    if (event ? !text : !files.length) return message(event ? '写点内容再保存吧' : '请先选择照片或视频')
    this.setData({ busy: true })
    try {
      wx.enableAlertBeforeUnload({message: '保存还没完成，确定离开吗？'})
      if (event) await addEvent(date, text, current().photos[selected - 1]?.id || '')
      else {
        for (let i = 0; i < files.length; i++) {
          this.setData({progress: (i + 1) + ' / ' + files.length})
          await importFile(files[i], date)
          this.setData({files: files.slice(i + 1)})
        }
      }
      wx.disableAlertBeforeUnload()
      wx.navigateBack({success: () => message('已保存')})
    } catch (e) {
      wx.disableAlertBeforeUnload()
      this.setData({busy: false, progress: ''})
      report(e)
    }
  }
})
