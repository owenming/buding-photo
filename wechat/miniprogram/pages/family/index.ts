import { familyRoot, personalRoot } from '../../lib/drive'
import { today, canRead } from '../../lib/model'
import { connect, disconnect, editProfile, status } from '../../lib/store'
import { load, message, confirm, report, writable } from '../../lib/ui'

Page({
  data: {
    online: false, allowed: false, ready: false, demo: false, remembered: false,
    familyCount: 0, personalCount: 0, personalMissing: false,
    familyRoot, personalRoot, expires: '', baby: '', name: '', birthday: '', end: today(), busy: false
  },
  onShow() {
    wx.hideShareMenu()
    if (!this.data.busy) this.reload()
  },
  onPullDownRefresh() { this.reload(true) },
  reload(force = false) {
    return load(j => {
      const c = status()
      const personalCount = j.photos.filter(photo => photo.personal).length
      this.setData({
        familyCount: j.photos.length - personalCount, personalCount, personalMissing: c.personalMissing,
        online: c.online, remembered: c.remembered,
        expires: c.expires ? today(new Date(c.expires)) : '',
        allowed: canRead(j), ready: true, demo: j.demo,
        name: j.me.name || '我', baby: j.baby, birthday: j.birthday
      })
    }, force)
  },
  async refreshAlbums() {
    if (this.data.busy) return
    this.setData({busy: true})
    try { await this.reload(true) } finally { this.setData({busy: false}) }
  },
  name(e: WechatMiniprogram.Input) { this.setData({name: e.detail.value}) },
  baby(e: WechatMiniprogram.Input) { this.setData({baby: e.detail.value}) },
  birthday(e: WechatMiniprogram.PickerChange) { this.setData({birthday: String(e.detail.value)}) },
  async begin() {
    try { if (await writable()) this.reload() } catch (e) { report(e) }
  },
  async save() {
    const baby = this.data.baby.trim(), name = this.data.name.trim()
    if (!baby || !name) return message('请填写昵称和称呼')
    try {
      await editProfile(baby, this.data.birthday, name)
      message('已保存到本机')
    } catch (error) { report(error) }
  },
  async scan() {
    if (this.data.busy) return
    const name = this.data.name.trim() || '我'
    this.setData({busy: true})
    try {
      const {result} = await wx.scanCode({onlyFromCamera: true, scanType: ['qrCode']})
      wx.showLoading({title: '读取网盘相册', mask: true})
      await connect(result, name)
      await this.reload()
      wx.hideLoading()
      message(this.data.personalMissing ? '未找到宝宝照片目录' : '已连接，共 ' + (this.data.familyCount + this.data.personalCount) + ' 项')
    } catch (e) {
      wx.hideLoading()
      if (!String((e as {errMsg?: string}).errMsg).includes('cancel')) report(e)
    } finally { this.setData({busy: false}) }
  },
  async leave() {
    if (!await confirm('断开网盘？', '移除这台设备保存的授权并返回本机手账。网盘原件、本机记录和其他设备不受影响。', '断开')) return
    try { disconnect(); await this.reload() } catch (e) { report(e) }
  }
})
