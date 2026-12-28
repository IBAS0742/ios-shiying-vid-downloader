# 自动重签.ps1 -- 拾影 一键重签（Windows 侧入口）
#
#   .\自动重签.ps1                     体检 -> 找 WSL 分发 -> 编译+签名+安装 -> 校验+启动+截图
#   .\自动重签.ps1 -CheckOnly          只体检（wsl / 网关 / 设备 / xtool / pmd3 / 镜像 / Apple 通道），不动手机
#   .\自动重签.ps1 -Distro xxx         强制指定 WSL 分发名（默认自动挑装了 xtool 的那个）
#   .\自动重签.ps1 -Proxy 172.19.48.1:7890   指定出口（默认自动探测，见下面 PORTS）
#   .\自动重签.ps1 -NoProxy            不用出口，直连
#   .\自动重签.ps1 -Force              苹果通道体检不过也照跑（默认直接停，省得白等）
#
# 这个文件修掉的东西：
#   1) wsl.exe 的输出是 UTF-16（字符之间夹 NUL），以前直接做 -match，标记永远匹配不上，
#      所以无论怎样都误报「没找到装了 xtool 的分发」。现在所有 wsl 输出先 Get-Clean。
#   2) 以前调用的是过期的 Scripts/resign.sh（dev build --ipa + pmd3 install，会假成功）；
#      现在走 Scripts/ressign.sh -> ressign-go.sh（xtool dev run --usb）+ chk-after-resign.sh。
#   3) 以前给 bash 的脚本路径是 Windows 路径，反斜杠被 bash 吃掉，报 No such file or directory。
#      现在用 /mnt/e/... 的 WSL 路径。
#   4) 出口（代理）以前写死。现在：-Proxy 参数 > 环境变量 SHIYING_XTL_PROXY > 端口探测。
#      端口列表可用环境变量 SHIYING_PROXY_PORTS 覆盖（逗号分隔）。
#   5) 苹果开发者服务不可达时（重签必失败），体检阶段就停下并说明，不再白跑一遍安装。
#
# 注意：本文件必须存成 UTF-8 带 BOM（或 UTF-16），否则 PowerShell v1.0 按 ANSI 读，中文全乱码。
param([switch]$CheckOnly, [string]$Distro = "", [string]$Proxy = "", [switch]$NoProxy, [switch]$Force)

$ErrorActionPreference = "Continue"

$PROJ    = "E:\projects\xcodes\xcode-videos"
$REPO    = "/mnt/e/projects/xcodes/xcode-videos/Shiying"
$MIRROR  = "/home/ubuntu/shiying"
$INNER   = "/mnt/e/projects/xcodes/xcode-videos/Scripts/ressign.sh"
$PMD3    = "/home/ubuntu/.venvs/pmd3/bin/pymobiledevice3"
$XTL     = "/home/ubuntu/.locl/bin/xtool"

# 探测出口用的端口列表：先看环境变量，再看默认。改这里就等于改默认探测范围。
$PORTS = "7890,7897,10808,8080,1080,2080"
if ($env:SHIYING_PROXY_PORTS) { $PORTS = $env:SHIYING_PROXY_PORTS }
$PXYENV = $env:SHIYING_XTL_PROXY

$WSL = "C:\WINDOWS\system32\wsl.exe"
if (-not (Test-Path $WSL)) { $WSL = "wsl.exe" }

function Get-Clean([string]$t) {
  if ($null -eq $t) { return "" }
  $t = $t.Replace([string][char]0, "")
  return $t.Replace("`r", "")
}

function Invoke-Wsl([string]$d, [string]$c) {
  $o = & $WSL -d $d -- bash -lc $c 2>&1 | Out-String
  return (Get-Clean $o)
}

Write-Output "== 1. 读取 WSL 分发列表 =="
$lst = Get-Clean (& $WSL -l 2>&1 | Out-String)
if ($lst.Trim() -eq "") {
  Write-Output "wsl.exe -l 没有输出。WSL 未安装、当前会话没权限，或不在可用的桌面会话里。"
  Write-Output "请在普通 PowerShell 窗口里运行本脚本。"
  exit 3
}

# 只留像分发名的行；表头、说明、错误行一律丢掉
$names = @()
foreach ($l in ($lst -split "`n")) {
  $n = $l.Trim()
  if ($n -eq "") { continue }
  $n = $n -replace "^\*\s*", ""
  $n = $n -replace "\s*\([^)]*\)\s*$", ""
  $n = $n.Trim()
  if ($n -notmatch "^[A-Za-z0-9._-]+$") { continue }
  if (-not ($names -contains $n)) { $names += $n }
}
if ($names.Length -eq 0) {
  Write-Output "wsl.exe -l 里没有可用的分发名。原始输出如下，请整个发我："
  Write-Output $lst
  exit 3
}
$joined = $names -join ", "
Write-Output "候选分发: $joined"

Write-Output "== 2. 挑一个装了 xtool 的分发 =="
$picked = ""
if ($Distro -ne "") {
  Write-Output "指定分发: $Distro"
  $picked = $Distro
} else {
  foreach ($n in $names) {
    $chk = Invoke-Wsl $n "if command -v xtool >/dev/null 2>&1 || [ -x $XTL ]; then echo YSXTOOL; else echo NXT; fi"
    if ($chk -match "YSXTOOL") { $picked = $n; break }
  }
}
if ($picked -eq "") {
  Write-Output "没找到装了 xtool 的 WSL 分发。已探测: $joined"
  Write-Output "先装 xtool + Darwin SDK："
  Write-Output "  wsl.exe -d <分发> -- bash -lc `"xtool sdk install /path/to/Xcode.xip`""
  Write-Output "只想看数据/启动 App（PMD3-only）就用 Scripts/diag-open.sh。"
  exit 2
}
Write-Output "使用分发: $picked"

Write-Output "== 3. 链路体检 =="
# 设备链：pmd3 必须知道 usbmuxd 的地址，否则报 Failed to connect to usbmuxd socket
$gwout = Invoke-Wsl $picked "ip route show default 2>/dev/null"
$gw = ""
if ($gwout -match "via\s+([0-9]+\.[0-9]+\.[0-9]+\.[0-9]+)") { $gw = $matches[1] }
if ($gw -eq "") {
  Write-Output "读不到 WSL 默认网关，原始输出：$gwout"
  exit 3
}
# 注意：不能写 "$gw:27015"（会被当成作用域变量 $gw:27015，结果是空串）
$ADDR = "${gw}:27015"
Write-Output "网关: $gw   usbmuxd 地址: $ADDR"

# 出口（代理）：xtool 只认 XTL_HTTP_PROXY，格式必须是 host:port。
# 写成 http://host:port 或 socks5h://host:port 会被当主机名，报 UnknownHost。
$PXY = ""
if ($Proxy) {
  $PXY = $Proxy -replace "^[a-z0-9]+://", ""
  Write-Output "出口: $PXY（-Proxy 指定）"
} elseif ($NoProxy) {
  Write-Output "出口: 不用（-NoProxy）"
} elseif ($PXYENV) {
  $PXY = $PXYENV -replace "^[a-z0-9]+://", ""
  Write-Output "出口: $PXY（SHIYING_XTL_PROXY）"
} else {
  foreach ($p in ($PORTS -split ",")) {
    $pp = $p.Trim()
    if ($pp -eq "") { continue }
    $pchk = Invoke-Wsl $picked "timeout 2 bash -c 'echo > /dev/tcp/$gw/$pp' 2>/dev/null && echo YSPXY || echo NOPXY"
    if ($pchk -match "YSPXY") { $PXY = "${gw}:$pp"; break }
  }
  if ($PXY -ne "") {
    Write-Output "出口: $PXY（自动探测；可用 -Proxy 或 SHIYING_XTL_PROXY 指定）"
  } else {
    Write-Output "出口: 没探到可用代理（探过 $PORTS），走直连"
    Write-Output "  如果代理口变了：.\Scripts\自动重签.ps1 -Proxy <网关>:<新端口>"
  }
}

# 别把 $PATH 拼进这个前缀：里面的空格会让 bash 报 unexpected token。ressign.sh 自己会设 PATH。
$PRE = "export HOME=/home/ubuntu; export USBMUXD_SOCKET_ADDRESS=${ADDR}; export USBMUXD_SOCKET_ADDRESS_DEVICE=${ADDR}; "
if ($PXY -ne "") {
  $PRE = $PRE + "export XTL_HTTP_PROXY=$PXY; export http_proxy=$PXY; export https_proxy=$PXY; "
}

$dev = Invoke-Wsl $picked ($PRE + "$PMD3 usbmux list 2>&1")
if ($dev -match "([0-9A-Fa-f]{8}-[0-9A-Fa-f]{16})") {
  $UDID = $matches[1]
  Write-Output "设备: 在线（UDID 已从设备读取，不写死在脚本里）"
  $PRE = $PRE + "export SHIYING_UDID=$UDID; "
} else {
  Write-Output "设备: 没看到 UDID。检查 iPhone 插线并解锁，以及 netsh interface portproxy show v4tov4 是否指向 $gw。"
  if ($dev.Trim() -ne "") { Write-Output $dev }
}

$pmdchk = Invoke-Wsl $picked "if [ -x $PMD3 ]; then echo YSPMD; else echo NOPMD; fi"
if ($pmdchk -match "NOPMD") {
  Write-Output "缺少 pmd3：$PMD3"
  Write-Output "装法（WSL 内）：python3 -m venv ~/.venvs/pmd3 && ~/.venvs/pmd3/bin/pip install -U pymobiledevice3"
}

Write-Output "已装 App："
$apps = Invoke-Wsl $picked ($PRE + "$PMD3 apps list 2>/dev/null | grep -a hiying | head -4")
if ($apps.Trim() -ne "") { Write-Output $apps } else { Write-Output "  （设备上看不到拾影，本次会是全新安装，不是覆盖）" }

# 镜像与仓库是否同步：不同步时说明装的是旧代码
$df = Invoke-Wsl $picked "diff -rq $REPO $MIRROR 2>&1 | grep -vE '\.build|/xtool|\.log|testdata|screens|\.ipa-check' | head -8"
if ($df.Trim() -ne "") {
  Write-Output "提醒：WSL 镜像 $MIRROR 与仓库 Shiying/ 不同步，本次装的可能不是最新代码："
  Write-Output $df
  Write-Output "要同步先跑 Scripts/build-ipa.sh。"
}

# 苹果开发者服务体检：这一步不通，重签一定失败（设备注册拿不到响应 -> X-Apple-I-MD-M）
Write-Output "== 4. 苹果开发者服务体检 =="
$api = Invoke-Wsl $picked ($PRE + "timeout 40 $XTL ds teams list 2>&1")

# 先查登录态：xtool auth 过期时 ds teams list 也会报错，但这不是网络问题，
# 不能当成「苹果服务可用」放行。
if ($api -match "Please log in|Logged out") {
  Write-Output "xtool 登录状态已失效（xtool auth status = Logged out），不是 Apple 网络问题。"
  Write-Output "先重新登录 Apple ID（交互式，会要求密码/双重认证）："
  if ($PXY -ne "") {
    Write-Output "  wsl.exe -d $picked -- bash -lc `"export HOME=/home/ubuntu; export XTL_HTTP_PROXY=$PXY; $XTL auth login`""
  } else {
    Write-Output "  wsl.exe -d $picked -- bash -lc `"export HOME=/home/ubuntu; $XTL auth login`""
  }
  Write-Output "登录成功后再跑 .\Scripts\自动重签.ps1"
  Write-Output ""
  if (-not $Force) { exit 6 }
  Write-Output "已按 -Force 继续。"
}

$apidead = 0
if ($api -match "X-Apple-I-MD-M") { $apidead = 1 }
if ($api -match "UnknownHost|ConnectTimeout|connect timeout|handshakeFailed|HTTP 503|failed: HTTP") { $apidead = 1 }
if ($apidead -eq 1) {
  Write-Output "苹果开发者服务不可达（xtool ds teams list 失败）："
  Write-Output $api.Trim()
  Write-Output ""
  Write-Output "这意味着「设备注册 / 取描述文件 / 签名」都做不成，重签不会成功。"
  Write-Output "排查顺序："
  Write-Output "  1) 出口对不对：换成能出网的口 .\Scripts\自动重签.ps1 -Proxy <网关>:<端口>"
  Write-Output "  2) 直连是否被挡：api.appstoreconnect.apple.com 现在解析到本地虚拟网卡（198.18.x.x）"
  Write-Output "  3) 换一台能访问 Apple 开发者服务的机器签，再把 ipa 用 pmd3 装回来"
  Write-Output ""
  if (-not $Force) {
    Write-Output "（不跑安装。确认要试就加 -Force）"
    exit 5
  }
  Write-Output "已按 -Force 继续。"
} else {
  Write-Output "苹果开发者服务：可用"
}

if ($CheckOnly) {
  Write-Output "== CheckOnly：不动手机，到此结束 =="
  exit 0
}

Write-Output "== 5. 编译 + 签名 + 安装（覆盖安装，保留数据） =="
Write-Output "WSL 侧日志: /home/ubuntu/dev-run.log"
$out = Invoke-Wsl $picked ($PRE + "bash $INNER")

Write-Output "== 6. 关键输出 =="
$keys = "Installing|Provisioning|Signing|Verifying|Build complete|Compilling|Error|错误|RESIGN_GO_EXIT|installed|no such|certificate|revoked|DRIVER|prosky"
foreach ($l in ($out -split "`n")) {
  if ($l -match $keys) { Write-Output $l.Trim() }
}

$done = 0
if ($out -match "RESIGN_GO_EXIT=0") { $done = 1 }
if (($out -notmatch "RESIGN_GO_EXIT") -and ($out -match "===== DONE ====")) { $done = 1 }

if ($done -eq 1) {
  Write-Output "== 重签完成 =="
  Write-Output "截图证据: $PROJ\Shiying\testdata\resign-after.png"
  Write-Output "查剩余天数: .\Scripts\获取剩余天数.cmd（或 wsl.exe -d $picked -- bash -lc `"bash /mnt/e/projects/xcodes/xcode-videos/Scripts/sign-ttl.sh`"）"
  exit 0
}

Write-Output "== 重签失败 =="
Write-Output "下面是不含空行的最后 20 行："
foreach ($l in ($out -split "`n" | Where-Object { $_.Trim() -ne "" } | Select-Object -Last 20)) {
  Write-Output $l.Trim()
}
Write-Output "常见原因：设备锁屏/拔线、端口转发网关变了、出口不对（设备注册报 X-Apple-I-MD-M 就是这条）、证书需要撤销确认。"
Write-Output "完整日志（WSL 内）：cat /home/ubuntu/dev-run.log"
exit 1