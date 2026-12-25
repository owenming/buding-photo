# 无敌布丁 · 微信原生手账

使用 TypeScript、WXML、WXSS 和微信原生组件。小程序从手机直接访问百度网盘，无需部署家庭服务、数据库或微信云函数。Mac 助手只在首次授权和到期重新扫码时使用。

## 连接步骤

1. 用微信开发者工具导入 **wechat 目录**，确认导入页的 AppID 与小程序后台一致。项目已在 `project.config.json` 中配置 AppID。客户端代码和依赖已在 `miniprogram/` 下，不需要在微信开发者工具中构建 npm。未连接时可使用示例或本机手账。
2. 按下方表格在微信小程序后台配置网络域名。确认使用的百度开放平台应用有对应的网盘权限。
3. 已经给 Flutter 版完成百度授权的 Mac，双击 [打开网盘扫码.command](../backend/打开网盘扫码.command)。首次使用按 [网盘授权指南](../backend/README.md) 完成配置。这个工具临时在 Mac 本机显示二维码，手机不用访问电脑端口。
4. 首次使用时在小程序「家人」页点「扫码连接网盘」，扫描 Mac 显示的 **百度网盘授权码**。随后可以关闭助手和电脑。旧版设备已加密保存有效授权时，更新后直接加载两个目录，沿用原来的收藏和成长记录。
5. 打开小程序自动读取相册，可下拉更新。「家人 → 刷新相册」也可以立即更新。「断开网盘」会清除本设备的授权并返回本机手账。本机照片不会自动上传。

| 固定目录 | 浏览范围 | 上传 |
|---|---|---|
| 家庭相册 `/apps/无敌布丁/布丁家庭相册` | 根目录及直属的「称呼上传」目录 | 允许，首次上传会尝试创建目录 |
| 个人目录 `/我的资源/宝宝照片` | 本目录及所有子目录 | 只读 |

两处的照片和视频按日期合并，同一个网盘文件 ID 只显示一次，不会复制个人照片到家庭相册。「家人」页显示两个目录的数量。一个目录不存在时仍会显示另一个目录的内容。每台授权设备都能看到这两个目录，请仅在可信设备上授权。

## 网络与真机检查

| 微信网络配置 | 本项目使用的 HTTPS 域名 |
|---|---|
| request | `https://pan.baidu.com` |
| uploadFile | `https://d.pcs.baidu.com` |
| downloadFile 及媒体 | `https://d.pcs.baidu.com`，实测还出现过 `https://thumbnail0.baidupcs.com`、`https://appall01.baidupcs.com` |

以上是本次观察到的主机名。百度返回的缩略图和下载重定向地址可能随地区、账号及时间变化，无法保证固定域名列表覆盖所有文件。参见[腾讯云关于小程序下载域名的说明](https://docs.cloudbase.net/lowcode/practices/miniapp-guide/downloadfile-guide)。开发配置保持域名校验开启。若第三方域名无法登记或重定向被微信拦截，直连模式的对应功能可能不可用。

「回忆」页直接显示百度图片预览，优先尝试长边 1600 像素的版本，失败时回退到列表缩略图。手动浏览时会同时尝试下载原图，原图不可用时保留预览，点「重试原图」可重试。自动播放照片时优先使用预览，视频仍需原件。实测同一张原图曾分别跳转到 `https://bd-ct23.baidupcs.com` 和 `https://allall02.baidupcs.com`。

原件通过 filemetas 复核路径后由 wx.downloadFile 下载到临时文件，播放视频前需要下载。代码按[百度网盘 SDK 下载说明](https://pkg.go.dev/github.com/baidu-netdisk/baidu-drive-sdk-go/baidudriver/api)请求设置 User-Agent，实际请求头和跳转行为仍需微信真机验证。发布前请用自己的 AppID 在 iOS 和 Android 上分别检查扫码、重启、下拉更新、缩略图、原图、视频、上传、断开及隐私授权配置。

## 数据与授权边界

- **仅在可信设备上扫码，家庭共享优先使用专用网盘账号。** 授权码含百度访问令牌，其权限可能超过选中的目录。目录限制由客户端执行，不能将个人网盘授权码当作邀请链接发送给他人。不要转发、截图或记录请求完整网址。
- 小程序用 `wx.getStorage` 和 `wx.setStorage` 的 `encrypt: true` 保存授权。设备不支持或写入失败时仅在内存使用，退出小程序进程后需再次扫码。应用密钥和刷新令牌保留在 Mac，不随小程序分发。
- 直连版没有微信邀请审批、按成员撤销或后台自动续期。要使全部相关授权失效，请在百度账号中撤销应用授权。已经保存的副本不会被远程清除。
- 宝宝昵称、生日、称呼、收藏和大事件保存在本机，按百度账号隔离，不跨手机同步。断开后保留这些记录。清理微信小程序数据可能丢失本机资料，请保留原件。
- 家庭相册按每批选择的记录日期和内容摘要命名，使用 4 MiB 分片上传。每次最多 9 项，单项上限 50 MiB。支持 JPEG、PNG、WebP、GIF、MP4 和 MOV，实际播放取决于设备。暂不解析 HEIC、LIVP。文件可能带有拍摄位置，上传前请确认，上传期间保持页面打开。

## 开发与验证

在本目录使用 Node.js 22 或更新版本运行以下命令。

```sh
npm ci
npm test
npm run templates
```

`npm test` 运行 TypeScript 检查、模拟微信交互和网盘接口测试，不访问真实账号。检测到微信开发者工具编译器时，还会渲染 WXML 检查事件和资源绑定。`npm run templates` 通过 wcc 与 wcsc 编译全部模板、样式，默认使用 macOS 安装位置，可设置 `WX_COMPILERS` 指定可执行文件目录。

`npm run vendor` 重建上传协议所用的摘要库，见 [MIT 许可](miniprogram/assets/noble-license.txt)。`npm run assets` 重建样图、图标和字体，需要 Python fonttools 的 pyftsubset。素材许可见 [OFL](miniprogram/assets/OFL.txt) 和 [Lucide](miniprogram/assets/lucide.txt)。
