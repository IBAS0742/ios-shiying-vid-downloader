#!./bin/bash
# 拾影 重签后校验（WSL 内）：安装记录 -> 元数据 -> 数据完整 -> 启动 -> 截图。
# 可以用在 ressign-go.sh 之后，也可以单独跑：bash Scripts/chk-after-resign.sh
export HOME=/home/ubuntu
export PATH=$HOME/.locl/bin:$PATH
gw="$(ip route show default 2>/dev/null | awk '{print $3; exit}')"
export USBMUXD_SOCKET_ADDRESS="${gw}:27015"
P=$HOME/.venvs/pmd3/bin/pymobiledevice3
PROJ=/mnt/e/projects/xcodes/xcode-videos

# 不硬编码 bundle ID：从设备上找真正的「拾影」
$P apps list 2>/dev/null > /tmp/apps-after.json
BID=$(python3 - <<'PY'
import json
d = json.load(open('/tmp/apps-after.json'))
for k in d:
    low = k.lower()
    if 'hiying' in low and not low.endswith('.share'):
        print(k)
        break
PY
)
if [ -z "$BID" ]; then
  echo "设备上找不到已安装的拾影，停止校验。"
  exit 2
fi
echo "bundle=$BID"

echo "== 1. install record =="
$P apps install-record "$BID" 2>&1 | tr -d '\r' | grep -E 'db_sequence|install_path' | head -4

echo "== 2. installed metadata =="
python3 - <<'PY'
import json
d = json.load(open('/tmp/apps-after.json'))
for k, v in d.items():
    if 'hiying' in k.lower():
        v = v or {}
        for f in ('CFBundleIdentifier', 'CFBundleShortVersionString', 'Container',
                  'SignerIdentity', 'ProfileValidated'):
            if v.get(f) is not None:
                print('  %-28s %s' % (f, v.get(f)))
PY

echo "== 3. data intact =="
printf 'ls -la "Library/Application Support/Shiying"\nexit\n' | $P apps afc "$BID" 2>&1 \
  | tr -d '\r' | grep -E 'library.json|Videos|Telegram|total' | head -6

echo "== 4. launch =="
$P developer dvt launch "$BID" --userspace --kill-existing 2>&1 | tr -d '\r' | tail -3
sleep 10

echo "== 5. screenshot =="
mkdir -p "$PROJ/Shiying/testdata" 2>/dev/null || true
OUT="$PROJ/Shiying/testdata/resign-after.png"
$P developer dvt screenshot "$OUT" --userspace 2>/dev/null
ls -la "$OUT" 2>/dev/null

echo "== 6. app log =="
printf 'ls -la Documents/ShiyingLogs\nexit\n' | $P apps afc "$BID" 2>&1 \
  | tr -d '\r' | grep -E 'shiying.log' | tail -2
echo "== DONE =="
