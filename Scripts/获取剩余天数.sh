#!/bin/bash
# 查看手机上「拾影」的免费签名还剩多少天（在 WSL 内运行）。
# 用法：bash Scripts/获取剩余天数.sh
#       Windows 侧可直接双击 Scripts\获取剩余天数.cmd，或运行 .\Scripts\sign-ttl.sh
# 依据：设备里的本地描述文件（LocalProvision）的 ExpirationDate（UTC，带 Z）。
export HOME=/home/ubuntu
export PATH="$HOME/.locl/bin:$PATH"
GW=$(ip route show default 2>/dev/null | awk '{print $3; exit}')
export USBMUXD_SOCKET_ADDRESS="$GW:27015"
export USBMUXD_SOCKET_ADDRESS_DEVICE="$GW:27015"
P="$HOME/.venvs/pmd3/bin/pymobiledevice3"

if [ ! -x "$P" ]; then
  echo "找不到 pymobiledevice3：$P"
  echo "装法（WSL 内）：python3 -m venv ~/.venvs/pmd3 && ~/.venvs/pmd3/bin/pip install -U pymobiledevice3"
  exit 2
fi

"$P" provision list 2>/dev/null > /tmp/prov.json
if [ ! -s /tmp/prov.json ]; then
  echo "读不到描述文件列表：pymobiledevice3 provision list 没输出。"
  echo "先确认设备在线：$P usbmux list"
  exit 2
fi

python3 - <<'PY' > /tmp/prov.txt
import json
d = json.load(open('/tmp/prov.json'))
if isinstance(d, dict):
    for key in ("provisions", "devices", "items", "data"):
        if isinstance(d.get(key), list):
            d = d[key]
            break
for p in d:
    if not isinstance(p, dict):
        continue
    app = p.get("AppIDName") or ""
    if 'hiying' not in app.lower():
        continue
    print("%s\t%s\t%s\t%s\t%s" % (p.get("ExpirationDate"), p.get("CreationDate"),
                                  p.get("TimeToLive"), p.get("ProvisionedDevices"),
                                  app))
PY

if [ ! -s /tmp/prov.txt ]; then
  echo "设备上没有拾影的描述文件（没装，或 bundle ID 不是 hiying 系列）。"
  exit 2
fi

NOW=$(date -u +%s)
date '+=== 现在: %Y-%m-%d %H:%M:%S %Z (%z) ==='
echo "     （UTC $(date -u '+%Y-%m-%dT%H:%M:%S')）"
echo ""
while IFS="	" read -r e c ttl dev app; do
  [ -z "$e" ] && continue
  EP=$(date -u -d "$e" +%s 2>/dev/null)
  [ -z "$EP" ] && { echo "$app 到期时间=$e（解析失败）"; continue; }
  LEFT=$(( EP - NOW ))
  if [ "$LEFT" -le 0 ]; then
    OVER=$(( -LEFT ))
    echo "已过期：$app"
    echo "   到期 $(printf '%s' "$e")Z（已过期 $(( OVER / 86400 )) 天 $(( (OVER % 86400) / 3600 )) 小时 $(( (OVER % 3600) / 60 )) 分）"
  else
    DAYS=$(( LEFT / 86400 ))
    HOURS=$(( (LEFT % 86400) / 3600 ))
    MINS=$(( (LEFT % 3600) / 60 ))
    echo "还剩 $DAYS 天 $HOURS 小时 $MINS 分：$app"
    echo "   到期 $(printf '%s' "$e")Z   TTL=$ttl d   设备=$dev"
  fi
done < /tmp/prov.txt
echo ""
echo "重签：双击 Scripts\自动重签.cmd（或运行 .\Scripts\自动重签.ps1）"
echo "注意 ExpirationDate 是 UTC（带 Z），本地时间要 +8 小时。"
