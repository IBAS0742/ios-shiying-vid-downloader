#!/bin/bash
# 拾影 一站式重签（WSL 内）：xtool dev run --usb 编译+签名+安装 -> 校验 -> 启动截图。
# 用法（WSL 内）：bash Scripts/resign-go.sh
# Windows 侧入口：Scripts\ResignShiying.cmd（或 ressign-plain.ps1）
#
# 为什么走 dev-drive.py 而不是 `xtool dev build --sign` + `pmd3 apps install`：
# xtool.yml 里的 bundleID 已含 XTL-<TeamID>. 前缀，构建出的 ipa 再用 pmd3 安装会报
# "Failed to verify code signature ... No code signature found"，
# xtool 自己那条 dev run --usb 才是能装上的路径。

export HOME=/home/ubuntu
export PATH=/home/ubuntu/.local/share/swiftly/bin:/home/ubuntu/.locl/bin:$PATH
gw="$(ip route show default 2>/dev/null | awk '{print $3; exit}')"
export USBMUXD_SOCKET_ADDRESS="${gw}:27015"
export USBMUXD_SOCKET_ADDRESS_DEVICE="${gw}:27015"
# xtool 自己的 HTTP 客户端和 SwiftPM 都不走系统代理；这里保持不设，避免走死代理
# 代理由调用方（Scripts/resign.ps1）决定：它探测到可用代理就 export XTL_HTTP_PROXY，
# 探测不到就留空。这里不再无条件 unset，否则本机直连不通时会一直卡在设备注册那一步。
if [ -n "$XTL_HTTP_PROXY" ]; then
  export http_proxy="$XTL_HTTP_PROXY"
  export https_proxy="$XTL_HTTP_PROXY"
  echo "prosky=$XTL_HTTP_PROXY"
else
  unset XTL_HTTP_PROXY http_proxy https_proxy ALL_PROXY
  echo "prosky=(none, direct)"
fi

PROJ=/mnt/e/projects/xcodes/xcode-videos
SCR=$PROJ/Scripts

echo "===== RESIGN START $(date) gateway=$gw ====="
tic=$(date +%s)
cd "$SCR" || exit 1
python3 dev-drive.py
RC=$?
echo "===== RESIGN END rc=$RC elapsed=$(( $(date +%s) - tic ))s ====="

if [ $RC -ne 0 ]; then
  echo "签名或安装失败，见上方日志 /home/ubuntu/dev-run.log。手机上的旧版仍可用。"
  exit $RC
fi

bash "$SCR/chk-after-resign.sh"
echo "===== DONE ====="
