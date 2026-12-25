import {test} from 'node:test'
import assert from 'node:assert/strict'
import {createHash} from 'node:crypto'
import {Drive, parseCode} from '../miniprogram/lib/drive.ts'
import * as store from '../miniprogram/lib/store.ts'

const token = 'test.temporary_token'
const code = JSON.stringify({type:'buding-drive-v1', access_token:token, expires_at:Date.now()+3600000})
const root = '/apps/无敌布丁/布丁家庭相册'
const grant = parseCode(code)
const id = '9876543210123456789'
const file = (dir, name, isdir=0) => ({path:dir+'/'+name,server_filename:name,isdir,fs_id:id})
const image = file(root, '2026.10.02_photo.jpg')
function mock(handler) {
  const local = new Map()
  const encrypted = new Map()
  globalThis.wx = {
    canIUse: () => true,
    getStorageSync: key => structuredClone(local.get(key)),
    setStorageSync: (key,value) => local.set(key,structuredClone(value)),
    removeStorageSync: key => {encrypted.delete(key);local.delete(key)},
    setStorage: async ({key,data,encrypt}) => {assert.ok(encrypt);encrypted.set(key,structuredClone(data))},
    getStorage: async ({key,encrypt}) => {assert.ok(encrypt);return {data:encrypted.get(key)}},
    getStorageInfoSync: () => ({keys:[...encrypted.keys()]}),
    request(o) {
      const url = new URL(o.url)
      assert.equal(url.origin,'https://pan.baidu.com')
      assert.equal(url.searchParams.get('access_token'),token)
      assert.equal(o.dataType, 'text')
      const params = Object.fromEntries(url.searchParams)
      const body = Object.fromEntries(new URLSearchParams(o.data))
      const result = handler(params, body)
      const data = JSON.stringify(result).replaceAll('"' + id + '"',id)
      o.success({statusCode:200,data})
    }
  }
  return {local, encrypted}
}

test('accepts only the existing Mac QR format, valid dates and ignores directory overrides',()=>{
  assert.throws(()=>parseCode('https://example.net'),/授权码/)
  assert.throws(()=>parseCode(JSON.stringify({...JSON.parse(code),expires_at:1})),/过期/)
  assert.deepEqual(parseCode(JSON.stringify({...JSON.parse(code),app:'other',folder:'/other'})),grant)
  assert.equal(grant.token,token)
})
test('family folder scope, precision, download retry, and rejection of moved items', async ()=>{
  const dirs=[]
  let moved=false
  mock(p=>{
    if(p.method==='filemetas') {
      assert.equal(p.fsids,'['+id+']')
      return {list:[{...image,path:moved?'/private':image.path,dlink:'https://d.pcs.baidu.com/file'}]}
    }
    if(p.dir==='/我的资源/宝宝照片')return {errno:-9}
    dirs.push(p.dir)
    return {list:p.dir===root ? [image,file(root,'爸爸上传',1),file(root,'私密',1),file(root,'../other.jpg')] :
      [file(p.dir,'孙子上传',1)]}
  })
  let attempts=0
  wx.downloadFile=o=>{
    const url=new URL(o.url)
    assert.equal(url.searchParams.get('access_token'),token)
    if (++attempts===1) o.fail()
    else o.success({statusCode:200,tempFilePath:'wxfile://tmp/a.jpg'})
  }
  const drive=new Drive(grant)
  const photos=await drive.list()
  assert.deepEqual(dirs,[root,root+'/爸爸上传'])
  assert.equal(photos.length,1)
  assert.equal(photos[0].id,id)
  assert.equal(photos[0].date,'2026-10-02')
  assert.ok(!JSON.stringify(photos).includes(token))
  await assert.rejects(drive.original('111'),/刷新/)
  moved=true
  await assert.rejects(drive.original(id),/移出/)
  moved=false
  await assert.rejects(drive.original(id),/下载失败/)
  assert.equal(await drive.original(id),'wxfile://tmp/a.jpg')
  assert.equal(await drive.original(id),'wxfile://tmp/a.jpg')
  assert.equal(attempts,2)
})
test('missing family album does not block recursive paginated personal photos',async()=>{
  const folder='/我的资源/宝宝照片'
  const drive=new Drive(parseCode(code))
  mock(p=>{
    if(p.dir===root) return {errno:-9}
    if(p.dir===folder) return {list:[file(folder,'2026',1)]}
    assert.equal(p.dir,folder+'/2026')
    if(p.start==='0') return {list:Array.from({length:500},(_,i)=>({...file(p.dir,i+'.png'),fs_id:i+1}))}
    assert.equal(p.start,'500')
    return {list:[file(p.dir,'last.mp4')]}
  })
  assert.equal((await drive.list()).length,501)
  assert.equal(drive.personalMissing,false)
})
test('combined albums sort by date, keep family scope, deduplicate IDs and verify originals',async()=>{
  const folder='/我的资源/宝宝照片'
  const drive=new Drive(parseCode(code))
  const upload=root+'/爸爸上传'
  const family={...file(upload,'2026-02-01.jpg'),fs_id:23}
  const personal={...file(folder,'2026-09-01.mp4'),fs_id:24}
  const dirs=[]
  let missing=false
  mock(p=>{
    if(p.method==='filemetas') {
      const row=p.fsids==='[23]'?family:personal
      return {list:[{...row,dlink:'https://d.pcs.baidu.com/file'}]}
    }
    dirs.push(p.dir)
    if(p.dir===root) return {list:[image,file(root,'爸爸上传',1),file(root,'其他',1)]}
    if(p.dir===upload) return {list:[family,file(upload,'子目录',1)]}
    assert.equal(p.dir,folder)
    return missing?{errno:-9}:{list:[personal,file(folder,'duplicate.jpg')]}
  })
  wx.downloadFile=o=>o.success({statusCode:200,tempFilePath:'wxfile://tmp/original'})
  const photos=await drive.list()
  assert.deepEqual(photos.map(p=>[p.id,p.author,p.personal]),[[id,'家人',false],['24','个人网盘',true],['23','爸爸',false]])
  assert.deepEqual(dirs.sort(),[root,upload,folder].sort())
  for(const item of photos.slice(1)) assert.equal(await drive.original(item.id),'wxfile://tmp/original')
  missing=true
  assert.deepEqual((await drive.list()).map(p=>p.id),[id,'23'])
  assert.equal(drive.personalMissing,true)
  await assert.rejects(drive.original('24'),/刷新/)
})
test('old family-only grant immediately loads both roots without scanning and keeps journal records',async()=>{
  const requests=[]
  const folder='/我的资源/宝宝照片'
  const {local,encrypted}=mock(p=>{
    assert.equal(p.method,'list')
    requests.push(p.dir)
    if(p.dir===root) return {errno:-9}
    assert.equal(p.dir,folder)
    return {list:[file(folder,'a.jpg')]}
  })
  encrypted.set('buding.baidu.grant.v1',{grant:{...grant,app:'无敌布丁',folder:''},uk:'91'})
  local.set('buding.drive.91.无敌布丁',{name:'妈妈',baby:'小布丁',events:[{id:'1',date:'2026-01-01'}]})
  local.set('buding.drive.91.'+folder,{likes:[id],events:[{id:'2',date:'2026-10-01'}]})
  const journal=await store.refresh()
  assert.deepEqual(requests,[root,folder])
  assert.equal(store.status().remembered,true)
  assert.equal(journal.baby,'小布丁')
  assert.equal(journal.me.name,'妈妈')
  assert.deepEqual(journal.events.map(e=>e.id),['2','1'])
  assert.equal(journal.photos.length,1)
  assert.ok(journal.photos[0].liked)
  await store.favorite(id,false)
  assert.equal((await store.refresh(true)).photos[0].liked,false)
  store.disconnect()
})
test('isolates accounts, protects grants, preserves local data, handles failed reauthorization',async()=>{
  let account='1', error=false
  const {local,encrypted}=mock(p=>{
    if(error) return {errno:111}
    return p.method==='uinfo'?{uk:account}:{list:[image]}
  })
  await store.refresh()
  store.startLocal()
  await store.editProfile('本机','','妈妈')
  await store.connect(code,'妈妈')
  assert.equal(store.status().remembered,true)
  assert.equal(encrypted.size,1)
  await store.favorite(id,true)
  await store.addEvent('2026-10-02','生日',id)
  assert.ok(!JSON.stringify([...local]).includes(token))
  assert.ok(!JSON.stringify(store.status()).includes(token))
  error=true
  await assert.rejects(store.connect(code,'爸爸'),/过期/)
  assert.equal(store.current().me.name,'妈妈')
  error=false
  account='2'
  await store.connect(code,'爸爸')
  assert.equal(store.current().events.length,0)
  assert.equal(store.current().photos[0].liked,false)
  account='1'
  wx.canIUse=()=>false
  await store.connect(code,'妈妈')
  assert.equal(store.status().remembered,false)
  assert.equal(encrypted.size,0)
  assert.equal(store.current().events.length,1)
  assert.equal(store.current().photos[0].liked,true)
  store.disconnect()
  assert.equal((await store.refresh()).baby,'本机')
})
test('Baidu slice upload matches Flutter digest, order and always removes staging files',async()=>{
  const data=Buffer.alloc(4*1024*1024+9)
  data.set([255,216,255])
  const md5=part=>createHash('md5').update(part).digest('hex')
  const hashes=[md5(data.subarray(0,-9)),md5(data.subarray(-9))]
  const digest=createHash('sha256').update(hashes.join('')).digest('hex')
  const calls=[], files=new Map()
  mock((p,body)=>{
    if (body.isdir==='1') return {errno:-8}
    assert.equal(body.path,root+'/妈妈上传/2026.10.02_'+digest+'.jpg')
    assert.deepEqual(JSON.parse(body.block_list),hashes)
    if(p.method==='precreate')return {uploadid:'u',block_list:[1,0]}
    return {path:body.path,fs_id:id}
  })
  wx.env={USER_DATA_PATH:'wxfile://usr'}
  wx.getFileSystemManager=()=>({
    statSync:()=>({size:data.length}),
    readFileSync:(_,encoding,pos,len)=>data.buffer.slice(pos,pos+len),
    writeFileSync:(path,buf)=>files.set(path,buf),
    unlinkSync:path=>files.delete(path)
  })
  wx.uploadFile=o=>{
    const u=new URL(o.url)
    assert.equal(u.origin,'https://d.pcs.baidu.com')
    assert.equal(o.name,'file')
    calls.push(Number(u.searchParams.get('partseq')))
    o.success({statusCode:200,data:JSON.stringify({md5:md5(Buffer.from(files.get(o.filePath)))})})
  }
  const drive=new Drive(grant)
  await drive.upload('妈妈','2026-10-02','x')
  assert.deepEqual(calls,[1,0])
  assert.equal(files.size,0)
  wx.uploadFile=o=>o.fail()
  await assert.rejects(drive.upload('妈妈','2026-10-02','x'),/上传失败/)
  assert.equal(files.size,0)
})
