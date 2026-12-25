import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync, existsSync } from 'node:fs'
import { execFileSync } from 'node:child_process'
import { createContext, runInContext } from 'node:vm'
import { ageLabel, validDay, groups, sample } from '../miniprogram/lib/model.ts'
import { current, refresh, startLocal, editProfile, removeLocal } from '../miniprogram/lib/store.ts'

const root = 'miniprogram'
const routes = JSON.parse(readFileSync(root + '/app.json')).pages
const bin = process.env.WX_COMPILERS || '/Applications/wechatwebdevtools.app/Contents/Resources/app.asar.unpacked/node_modules/wcc-exec'
let context
if (existsSync(bin + '/wcc')) {
  context = createContext({window: {}, console})
  runInContext(execFileSync(bin + '/wcc', routes.map(r => './' + r + '.wxml'), {cwd: root}).toString(), context)
}

const pages = {}
let active, nextURL
const saved = new Map()
globalThis.Page = options => {
  active = {
    ...options, data: structuredClone(options.data),
    setData(changes, done) {
      for (const [key, value] of Object.entries(changes)) {
        const parts = key.replace(/\[(\d+)\]/g, '.$1').split('.')
        const last = parts.pop()
        const parent = parts.reduce((a, k) => a[k], this.data)
        parent[last] = value
      }
      done?.()
    }
  }
}
globalThis.wx = {
  getStorageSync: key => structuredClone(saved.get(key)), setStorageSync: (key, value) => saved.set(key, structuredClone(value)),
  stopPullDownRefresh() {}, hideShareMenu() {}, setNavigationBarTitle() {},
  navigateTo({url}) { nextURL = url }, navigateBack() {},
  getFileSystemManager: () => ({
    saveFile({success, tempFilePath}) { success({savedFilePath: 'wxfile://store/' + tempFilePath}) },
    unlink() {}
  }),
  chooseMedia: async () => ({tempFiles: [{tempFilePath: 'local.jpg', fileType: 'image', size: 42}]}),
  disableAlertBeforeUnload() {}, enableAlertBeforeUnload() {}, showToast() {}
}
for (const route of routes) {
  await import('../miniprogram/' + route + '.ts')
  pages[route.split('/')[1]] = active
}
function render(name) {
  const page = pages[name]
  if (!context) return
  const tree = context.$gwx('./pages/' + name + '/index.wxml')(page.data)
  function visit(node) {
    if (!node || typeof node !== 'object') return
    for (const [key, value] of Object.entries(node.attr || {})) {
      if (/^(bind|catch)/.test(key)) assert.equal(typeof page[value], 'function', name + '.' + value)
      if (key === 'src' && value.startsWith('/assets/')) assert.ok(existsSync(root + value), value)
    }
    node.children?.forEach(visit)
  }
  assert.ok(tree.children.length > 0)
  visit(tree)
  return tree
}
const tick = () => new Promise(resolve => setImmediate(resolve))
test('dates, month grouping, birthday boundaries', () => {
  assert.ok(validDay('2024-02-29'))
  assert.equal(validDay('2025-02-29'), false)
  assert.equal(ageLabel('2023-10-02', '2023-10-02'), '第 1 天')
  assert.equal(ageLabel('2023-10-02', '2024-10-01'), '11 个月')
  assert.equal(groups(sample().photos)[0].items.length, 2)
})
test('page lifecycles, covers, native template bindings, filtered favorites, isolated local journal', async () => {
  const {home, album, growth, family, viewer, compose} = pages
  for (const page of [home, album, growth, family]) page.onShow()
  await tick()
  assert.equal(home.data.total, 6)
  for (const name of ['home', 'album', 'growth', 'family']) render(name)
  const tap = dataset => ({currentTarget:{dataset}})
  home.open(tap({id: '0'}))
  assert.match(nextURL, /viewer\/index\?id=0/)
  viewer.onLoad({id: '0'})
  render('viewer')
  assert.equal(viewer.data.photos.length, 3)
  assert.equal(viewer.data.total, 6)
  for (let i = 0; i < 6; i++) viewer.show((viewer.data.index + 1) % 3)
  assert.equal(viewer.data.position, 1)
  assert.equal(viewer.data.photos[viewer.data.index].id, '0')
  await viewer.like()
  album.choose(tap({index: 3}))
  assert.equal(album.data.count, 1)
  startLocal()
  assert.equal(current().photos.length, 0)
  assert.equal(current().events.length, 0)
  await editProfile('布丁', '2024-10-01', '妈妈')
  const initial = structuredClone(compose.data)
  compose.onLoad({kind: 'media'})
  await compose.choose()
  render('compose')
  await compose.submit()
  const image = current().photos[0]
  assert.equal(image.author, '妈妈')
  assert.equal(image.src, 'wxfile://store/local.jpg')
  compose.data = initial
  compose.onLoad({kind: 'event'})
  compose.select({detail: {value: 1}})
  compose.input({detail: {value: '第一次叫妈妈'}})
  render('compose')
  await compose.submit()
  assert.equal(current().events[0].mediaId, image.id)
  growth.onShow()
  family.onShow()
  await tick()
  render('growth')
  render('family')
  removeLocal(image)
  assert.equal((await refresh()).events[0].mediaId, '')
  assert.equal(saved.get('buding.local.v1').photos.length, 0)
  assert.equal(saved.get('buding.local.v1').demo, false)
})
test('scan flow, encrypted grant, direct media preview and disconnect', async () => {
  const {home, family, viewer, album} = pages
  const token = 'test-only.fake-credential'
  await family.reload()
  const before = structuredClone(current())
  let grant, scans=0
  Object.assign(wx, {
    canIUse: () => true,
    setStorage: async options => {assert.equal(options.encrypt,true);grant=options.data},
    removeStorageSync: () => {grant=undefined},
    showModal: async () => ({confirm:true}),
    showLoading() {}, hideLoading() {},
    scanCode: async options => {
      scans++
      assert.equal(options.onlyFromCamera,true)
      return {result:JSON.stringify({type:'buding-drive-v1',access_token:token,expires_at:Date.now()+900000})}
    },
    request(options) {
      const url = new URL(options.url)
      assert.equal(url.origin,'https://pan.baidu.com')
      const file = {fs_id:42,server_filename:'photo.jpg',path:'/我的资源/宝宝照片/photo.jpg',
        thumbs:{url3:'https://thumbnail0.baidupcs.com/test?size=c850_u580&sign=test'},dlink:'https://d.pcs.baidu.com/test'}
      const shared={...file,fs_id:43,path:'/apps/无敌布丁/布丁家庭相册/photo.jpg'}
      const list=url.searchParams.get('dir')==='/apps/无敌布丁/布丁家庭相册'?[shared]:[file]
      options.success({statusCode:200,data:JSON.stringify({uk:1234,list})})
    },
    downloadFile(options) {
      assert.equal(new URL(options.url).searchParams.get('access_token'),token)
      options.success({statusCode:200,tempFilePath:'wxfile://tmp/original.jpg'})
    }
  })
  await family.scan()
  assert.equal(family.data.online,true)
  await family.refreshAlbums()
  assert.equal(scans,1)
  assert.equal(family.data.familyRoot,'/apps/无敌布丁/布丁家庭相册')
  assert.equal(family.data.personalRoot,'/我的资源/宝宝照片')
  assert.equal(family.data.familyCount,1)
  assert.equal(family.data.personalCount,1)
  assert.equal(grant.grant.token,token)
  home.onShow()
  album.onShow()
  await tick()
  assert.equal(home.data.total,2)
  assert.equal(album.data.count,2)
  assert.equal(album.data.filter,0)
  home.open({currentTarget:{dataset:{id:'42'}}})
  viewer.onLoad({id:'42'})
  const download=wx.downloadFile
  const messages=[]
  wx.showToast=({title})=>messages.push(title)
  wx.downloadFile=o=>o.fail({errMsg:'downloadFile:fail url not in domain list '+o.url})
  await viewer.prepare()
  assert.equal(viewer.data.failed,false)
  assert.equal(viewer.data.retryOriginal,true)
  assert.equal(viewer.data.previewSrc,'https://thumbnail0.baidupcs.com/test?size=c1600_u1600&sign=test')
  assert.deepEqual(messages,[])
  render('viewer')
  let preview
  wx.previewImage=({current})=>{preview=current}
  viewer.preview()
  assert.equal(preview,viewer.data.previewSrc)
  await viewer.retry()
  assert.match(messages[0],/域名/)
  assert.ok(!messages[0].includes(token))
  const errorEvent={currentTarget:{dataset:{id:'42',source:preview}}}
  viewer.imageError(errorEvent)
  assert.match(viewer.data.previewSrc,/size=c850_u580/)
  let resolveImage, shareMenus=0
  wx.getImageInfo=()=>new Promise(resolve=>{resolveImage=resolve})
  wx.showShareImageMenu=()=>{shareMenus++}
  const pendingPhoto=viewer.sharePhoto()
  viewer.toggle()
  assert.equal(viewer.data.playing,true)
  viewer.next()
  resolveImage({path:'wxfile://tmp/previous.jpg'})
  await pendingPhoto
  assert.equal(shareMenus,0)
  delete wx.getImageInfo
  delete wx.showShareImageMenu
  await tick()
  viewer.imageError(errorEvent)
  assert.match(viewer.data.previewSrc,/size=c1600_u1600/)
  assert.equal(viewer.data.playing,true)
  assert.equal(viewer.data.photos[viewer.data.index].id,'43')
  viewer.next()
  viewer.stop()
  wx.downloadFile=download
  await viewer.retry()
  assert.equal(viewer.data.photos[viewer.data.index].src,'wxfile://tmp/original.jpg')
  for(const name of ['family','viewer','home','album']) {
    assert.ok(!JSON.stringify(pages[name].data).includes(token))
    render(name)
  }
  viewer.onUnload()
  await family.leave()
  assert.equal(grant,undefined)
  assert.equal(family.data.online,false)
  assert.deepEqual(current(),before)
})

test('back from viewer keeps scroll and follows the last slide across album and timeline batches', async () => {
  const {album, growth, viewer, home} = pages
  const journal = current()
  const oldPhotos = journal.photos
  const oldEvents = journal.events
  const scrolls = []
  wx.getWindowInfo = () => ({windowHeight: 810})
  wx.pageScrollTo = opts => scrolls.push(opts)
  const tap = id => ({currentTarget: {dataset: {id}}})
  const open = (page, id) => {
    page.open(tap(id))
    viewer.onLoad({id})
  }
  const findNode = (node,id) => node?.attr?.id === id ? node :
    node?.children?.map(child => findNode(child,id)).find(Boolean)
  try {
    journal.events = [{id:'first', date:'2026-12-21', text:'回忆', author:'我', mediaId:''}]
    journal.photos = Array.from({length:705}, (_, i) => ({
      id:'photo-' + i + '.jpg', author:'我', title:'照片', date:i<100?'2026-12-20':'2026-11-11',
      src:'wxfile://tmp/' + i, thumb:'wxfile://tmp/' + i, liked:false, video:false
    }))
    await album.reload()
    album.choose({currentTarget:{dataset:{index:1}}})
    album.onReachBottom()
    assert.equal(album.data.limit,120)
    album.onPageScroll({scrollTop:3541})
    open(album,'photo-105.jpg')
    const originalGrid=album.data.months
    viewer.onUnload()
    await album.reload()
    assert.equal(album.data.months,originalGrid)
    assert.deepEqual(scrolls.pop(),{scrollTop:3541,duration:0})
    assert.equal(album.data.filter,1)

    open(album,'photo-119.jpg')
    viewer.show((viewer.data.index + 1) % 3)
    viewer.onUnload()
    await album.reload()
    const target=scrolls.pop()
    assert.equal(target.selector,'#tile-1-20')
    assert.equal(target.duration,0)
    assert.equal(album.data.limit,180)
    assert.equal(album.data.months[1].items[20].id,'photo-120.jpg')
    if(context) assert.equal(findNode(render('album'),target.selector.slice(1)).attr['data-id'],'photo-120.jpg')

    open(album,'photo-0.jpg')
    viewer.show(2)
    viewer.onUnload()
    await album.reload()
    assert.equal(album.data.count,705)
    assert.equal(scrolls.pop().selector,'#tile-1-604')
    assert.equal(album.data.months[1].items[604].id,'photo-704.jpg')

    await growth.reload()
    growth.onPageScroll({scrollTop:1840})
    open(growth,'photo-28.jpg')
    viewer.show((viewer.data.index + 1) % 3)
    viewer.onUnload()
    await growth.reload()
    assert.equal(growth.data.rows[30].mediaId,'photo-29.jpg')
    assert.equal(scrolls.pop().selector,'#row-30')
    await growth.reload()
    assert.equal(scrolls.length,0)
    await home.reload()
    open(home,'photo-7.jpg')
    viewer.show((viewer.data.index + 1) % 3)
    viewer.onUnload()
    await home.reload()
    assert.equal(home.data.covers[home.data.index].id,'photo-8.jpg')
    home.play()
    assert.match(nextURL,/id=photo-8\.jpg&play=1/)
    home.onUnload()
  } finally {
    journal.photos = oldPhotos
    journal.events = oldEvents
    album.onUnload()
    growth.onUnload()
  }
})

test('native app cards and Moments use only the packaged mascot and public route', () => {
  const calls=[]
  wx.showShareMenu=opts=>calls.push(opts.menus)
  for (const page of [pages.home,pages.album,pages.growth]) {
    page.onLoad()
    assert.deepEqual(calls.pop(),['shareAppMessage','shareTimeline'])
    assert.deepEqual(page.onShareTimeline(), {
      title:'疯狂的布丁 · 一起收藏长大的每一天', imageUrl:'/assets/pudding.png', query:'from=timeline'
    })
  }
  for (const page of [pages.home,pages.album,pages.growth,pages.viewer]) {
    const card=page.onShareAppMessage({from:'menu',target:{dataset:{id:'private'}}})
    assert.deepEqual(card,{title:'疯狂的布丁 · 一起收藏长大的每一天',imageUrl:'/assets/pudding.png',path:'/pages/home/index'})
    assert.ok(existsSync(root+card.imageUrl))
  }
  for (const page of [pages.family,pages.compose]) {
    assert.equal(page.onShareAppMessage,undefined)
    assert.equal(page.onShareTimeline,undefined)
  }
  assert.equal(pages.viewer.onShareTimeline,undefined)
})

test('share only the selected image, cancel stale previews and handle native menu cancellation', async () => {
  const viewer=pages.viewer
  const savedData=viewer.data
  const savedApis={previewImage:wx.previewImage,showShareImageMenu:wx.showShareImageMenu,getImageInfo:wx.getImageInfo}
  const menus=[], previews=[]
  const url='https://thumbnail0.baidupcs.com/thumb?sign=private'
  try {
    viewer.data={...savedData,photos:[{id:'id-1',src:'wxfile://tmp/original.jpg',video:false}],
      position:0,index:0,failed:false,playing:true,previewSrc:url}
    wx.showShareImageMenu=opts=>menus.push(opts)
    wx.previewImage=opts=>previews.push(opts)
    await viewer.sharePhoto()
    assert.equal(viewer.data.playing,false)
    const original=menus.pop()
    assert.equal(original.path,'wxfile://tmp/original.jpg')
    assert.equal(original.needShowEntrance,false)
    assert.equal(original.entrancePath,'/pages/home/index')
    original.fail({errMsg:'showShareImageMenu:fail cancel'})
    assert.equal(previews.length,0)

    viewer.data.photos[0].src=''
    wx.getImageInfo=async ({src})=>({path:src===url?'wxfile://tmp/preview.jpg':''})
    await viewer.sharePhoto()
    const preview=menus.pop()
    assert.equal(preview.path,'wxfile://tmp/preview.jpg')
    assert.ok(!JSON.stringify(preview).includes('private'))
    let finish
    wx.getImageInfo=()=>new Promise(resolve=>{finish=resolve})
    const pending=viewer.sharePhoto()
    assert.equal(viewer.data.sharing,true)
    await viewer.sharePhoto()
    viewer.onHide()
    finish({path:'wxfile://tmp/stale.jpg'})
    await pending
    assert.equal(menus.length,0)
    assert.equal(viewer.data.sharing,false)

    wx.getImageInfo=async ()=>({path:url})
    await viewer.sharePhoto()
    assert.equal(menus.length,0)
    assert.equal(previews.pop().showmenu,true)
    viewer.data.photos[0].video=true
    await viewer.sharePhoto()
    assert.equal(menus.length,0)
    assert.equal(previews.length,0)
    viewer.data.photos[0].video=false
    viewer.data.photos[0].src='wxfile://store/local.jpg'
    delete wx.showShareImageMenu
    await viewer.sharePhoto()
    assert.deepEqual(previews.pop().urls,['wxfile://store/local.jpg'])
  } finally {
    viewer.data=savedData
    Object.assign(wx,savedApis)
  }
})
