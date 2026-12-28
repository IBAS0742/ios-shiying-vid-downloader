#!/bin/bash
# 拾影 重签入口（WSL 内）。整条流程都在 ressign-go.sh 里：
#   xtool dev run --usb（编译+签名+安装） -> chk-after-resign.sh（校验+启动+截图）
# 这里只做转发并展示日志尾巴，留给 Windows 侧 ressign-plain.ps1 调。
# 用法：bash Scripts/ressign.sh
SCR=$(dirname "$0")
[ "$SCR" = "." ] && SCR=/mnt/e/projects/xcodes/xcode-videos/Scripts

bash "$SCR/resign-go.sh"
RC=$?
echo "RESIGN_GO_EXIT=$RC"

if [ -f /home/ubuntu/dev-run.log ]; then
  echo "-- dev-run.log tail --"
  tr -s '\r' '\n' < /home/ubuntu/dev-run.log 2>/dev/null | grep -a -v '^$' | tail -22
fi
exit $RC
