import { execFileSync } from 'node:child_process'
import { readdirSync } from 'node:fs'
const bin = process.env.WX_COMPILERS || '/Applications/wechatwebdevtools.app/Contents/Resources/app.asar.unpacked/node_modules/wcc-exec'
process.chdir('miniprogram')
const roots = readdirSync('pages').map(name => './pages/' + name + '/index')
const options = { stdio: ['ignore', 'ignore', 'inherit'] }
execFileSync(bin + '/wcc', roots.map(root => root + '.wxml'), options)
execFileSync(bin + '/wcsc', ['-pc', String(roots.length + 1), './app.wxss', ...roots.map(root => root + '.wxss'), './assets/journal.wxss'], options)
console.log(roots.length + ' pages compiled')
