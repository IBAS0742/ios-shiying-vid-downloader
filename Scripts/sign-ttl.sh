#!/bin/bash
# 兼容旧入口；实际逻辑在 Scripts/获取剩余天数.sh
DIR=$(cd "$(dirname "$0")" && pwd)
exec bash "$DIR/获取剩余天数.sh" "$@"
