import sharp from 'sharp'
import { readFile, copyFile, writeFile, mkdtemp, rm } from 'node:fs/promises'
import { execFileSync } from 'node:child_process'
import { tmpdir } from 'node:os'
import { join } from 'node:path'

const dest = 'miniprogram/assets/'
const journal = name => sharp('../assets/journal/' + name + '.png')
for (let i = 0; i < 6; i++) {
  await journal('samples').extract({ left: i % 3 * 418 + 3, top: Math.floor(i / 3) * 627 + 3,
    width: 412, height: 621 }).jpeg({ quality: 87 }).toFile(dest + 'sample' + i + '.jpg')
}
for (const [name, width] of [['tape', 300], ['pudding', 220]]) {
  await journal(name).resize(width).png({ palette: true }).toFile(dest + name + '.png')
}
for (const [name, left, top, width, height] of [
  ['berry', 65, 65, 500, 500], ['marker', 640, 225, 588, 218], ['flower', 700, 695, 460, 465]
]) {
  await journal('stickers').extract({ left, top, width, height }).resize(240)
    .png({ palette: true }).toFile(dest + name + '.png')
}
await journal('paper').resize(512).jpeg({ quality: 84 }).toFile(dest + 'paper.jpg')
const icons = 'node_modules/lucide-static/'
for (const name of ['book-heart', 'images', 'sprout', 'users-round', 'heart', 'play', 'pause', 'image-plus', 'chevron-right', 'pencil']) {
  const svg = await readFile(icons + 'icons/' + name + '.svg', 'utf8')
  const tab = ['book-heart', 'images', 'sprout', 'users-round'].includes(name)
  for (const on of (tab || name === 'heart' ? [false, true] : [false])) {
    const color = name === 'heart' ? '#d84b40' : tab && !on ? '#868575' : '#416b34'
    const source = svg.replaceAll('currentColor', color).replace('fill="none"', 'fill="' +
      (on ? (tab ? '#f9d96e' : color) : ['play', 'pause'].includes(name) ? color : 'none') + '"')
    await sharp(Buffer.from(source), { density: 288 }).resize(76)
      .png().toFile(dest + name + (on ? '-on' : '') + '.png')
  }
}
await copyFile(icons + 'LICENSE', dest + 'lucide.txt')
await copyFile('../assets/fonts/OFL.txt', dest + 'OFL.txt')
const tmp = await mkdtemp(join(tmpdir(), 'buding-font-'))
try {
  const file = join(tmp, 'journal.woff')
  execFileSync('pyftsubset', ['../assets/fonts/Journal.ttf', '--flavor=woff', '--output-file=' + file,
    '--text=0123456789.·疯狂的布丁成长手账我的相册回忆播放暂停继续全部照片视频收藏家人上传记录新建日今天第年月周岁个一起走过了宝宝快乐那年足迹更多最近添加第一次生日里程碑成员管理邀请加入编辑保存时光点滴每天看小大事写下喜爱欢笑去海公园散步在妈妈爸爸奶爷本机示例'])
  await writeFile(dest + 'journal.wxss', "@font-face{font-family:Journal;src:url('data:font/woff;base64," +
    (await readFile(file)).toString('base64') + "') format('woff')}\n")
} finally {
  await rm(tmp, { recursive: true })
}
