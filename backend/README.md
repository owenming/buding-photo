# 宝宝相册后端

启动：

```powershell
cd C:\Users\Administrator\work\kid_photo_player\backend
node server.mjs
```

第一次使用时，在电脑浏览器打开：

```text
http://127.0.0.1:8787/auth/start
```

百度开放平台应用里的“授权回调页”必须填写同一个地址：

```text
http://127.0.0.1:8787/auth/callback
```

如果你在百度后台配置了别的回调地址，可以启动时覆盖：

```powershell
$env:BAIDU_REDIRECT_URI="你在百度后台配置的完整回调地址"
node server.mjs
```

登录百度账号并授权成功后，后端会把 token 保存到：

```text
backend\.data\baidu-token.json
```

APP 读取照片接口：

```text
http://10.0.2.2:8787/photos?dir=/宝宝照片
```

Android 模拟器访问电脑本机用 `10.0.2.2`。真机需要把 APP 里的后端地址改成电脑局域网 IP，例如 `http://192.168.1.10:8787`。
