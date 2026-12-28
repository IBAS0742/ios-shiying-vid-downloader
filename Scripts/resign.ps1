# resign.ps1 -- 兼容旧入口，实际逻辑在 Scripts\自动重签.ps1
# 直接运行中文入口：.\Scripts\自动重签.ps1 或双击 Scripts\自动重签.cmd
param([switch]$CheckOnly, [string]$Distro = "", [string]$Proxy = "", [switch]$NoProxy, [switch]$Force)
& (Join-Path $PSScriptRoot "自动重签.ps1") -CheckOnly:$CheckOnly -Distro $Distro -Proxy $Proxy -NoProxy:$NoProxy -Force:$Force
exit $LASTEXITCODE
