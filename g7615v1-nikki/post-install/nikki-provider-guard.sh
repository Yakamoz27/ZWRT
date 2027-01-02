#!/bin/sh
# 订阅守护：启动时若订阅拉取失败导致 provider 为空，则周期重试刷新
# 由 cron 每 2 分钟调用；日志写 /tmp/nikki-provider-guard.log
CFG=/etc/nikki/run/config.yaml
[ -f "$CFG" ] || exit 0
SECRET=$(sed -n 's/^secret:[[:space:]]*"\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' "$CFG" | head -1)
[ -n "$SECRET" ] || exit 0
API=http://127.0.0.1:9090
LOG=/tmp/nikki-provider-guard.log

for p in H27 July; do
  body=$(curl -s -m 5 -H "Authorization: Bearer $SECRET" "$API/providers/proxies/$p" 2>/dev/null)
  [ -n "$body" ] || continue
  case "$body" in
    *'"proxies":[]'*|*'"proxies": []'*)
      echo "$(date '+%F %T') provider $p empty, refreshing" >> "$LOG"
      curl -s -m 45 -X PUT -H "Authorization: Bearer $SECRET" "$API/providers/proxies/$p" >/dev/null 2>&1
      ;;
  esac
done
