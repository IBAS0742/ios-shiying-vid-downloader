#!/bin/bash
export HOME=/home/ubuntu
. $HOME/.local/share/swiftly/env.sh 2>/dev/null || true
export PATH="$HOME/.locl/bin:$PATH"
unset XTL_HTTP_PROXY
unset http_proxy; unset https_proxy; unset ALL_PROXY
unset SWIFTLY_PROXY_IN_PROGRESS
GW=$(ip route show default 2>/dev/null | awk '{print $3; exit}')
export USBMUXD_SOCKET_ADDRESS="$GW:27015"
cd $HOME/shiying || exit 1
echo "=== build unsigned ipa ==="
$HOME/.locl/bin/xtool dev build -c release --ipa > $HOME/build-ipa.out 2>&1
echo "RC=$?"
tr -d '\r' < $HOME/build-ipa.out | grep -a -v '^$' | grep -a -v Downloading | tail -12
echo "=== ipa files ==="
ls -l $HOME/shiying/xtool/ 2>/dev/null
