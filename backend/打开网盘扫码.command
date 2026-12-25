#!/bin/zsh
# Open the authorization page on this Mac. Never put a token in the URL.
set -eu
umask 077
cd "${0:A:h}"
export PATH="/opt/homebrew/bin:/usr/local/bin:$HOME/development/flutter/bin:$HOME/flutter/bin:$PATH"
if ! command -v node >/dev/null || ! command -v dart >/dev/null || [[ ! -f .env ]]; then
  echo '请先按 backend/README.md 配置 Node、Dart 和百度网盘。'
  exit 1
fi
port=$(node --env-file=.env -e 'console.log(Number(process.env.PORT || 8787))')
page="$PWD/.data/网盘扫码.html"
is_ready(){
  [[ -f "$page" ]] && /usr/bin/curl --max-time 2 -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:$port/local/scan" | grep -qx '403'
}
show_drive_code(){
  if [[ ! -x .data/DriveScan || DriveScan.swift -nt .data/DriveScan ]]; then
    xcrun swiftc -enable-bare-slash-regex -target "$(uname -m)-apple-macos13.0" DriveScan.swift -o .data/DriveScan || true
  fi
  if [[ -x .data/DriveScan ]] && node --env-file=.env show-scan.mjs; then
    return 0
  fi
  open "$page"
  echo '请在浏览器点击「显示网盘授权码」。扫码成功后可关闭此窗口。'
  if [[ -n "${worker:-}" ]]; then wait "$worker"; fi
}
if is_ready; then
  show_drive_code
  exit 0
fi
if /usr/bin/nc -z 127.0.0.1 "$port"; then
  echo '网盘助手端口已被占用，请检查本机服务。'
  exit 1
fi
node --env-file=.env server.mjs &
worker=$!
trap 'kill "$worker" 2>/dev/null || true' EXIT
for i in {1..50}; do
  if is_ready && kill -0 "$worker" 2>/dev/null; then
    show_drive_code
    exit 0
  fi
  sleep 0.2
done
echo '网盘助手启动失败，请检查本机配置。'
exit 1
