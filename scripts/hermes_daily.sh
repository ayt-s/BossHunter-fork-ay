#!/bin/bash
# 每日全流程：采集（合肥+轮换邻城）→ 评分 → 按城市优先级+新鲜度选队列 → 生成招呼语 → 窗口内多轮发送 → 日报 → 常驻监听
# 用法: bash scripts/hermes_daily.sh [每日目标条数，默认 100]
# 窗口：08:00-11:30 / 14:00-17:30（config.yaml throttle.send_windows，发送循环逐条复检，到点硬停）
cd /d/cli_ai/boss-hunter || exit 1
TARGET="${1:-150}"
FLOOR="${2:-70}"          # 评分下限：按用户要求只发 70 分以上，宁缺毋滥，不自动降档
DAYS="${3:-10}"           # 只优先投近 10 天岗位（老岗位关闭率约 45%）
LOG="data/logs/daily-$(date +%Y%m%d).log"

count() {
  python -c "import sqlite3;c=sqlite3.connect('data/bosshunter.db');print(c.execute(\"select count(*) from history where action='sent' and date(created_at)=date('now')\").fetchone()[0])"
}
in_window() {
  local hm=$((10#$(date +%H%M)))
  { [ "$hm" -ge 800 ] && [ "$hm" -lt 1130 ]; } || { [ "$hm" -ge 1400 ] && [ "$hm" -lt 1730 ]; }
}
log() { echo "[$(date '+%F %T')] $*" >> "$LOG"; }

log "=== 每日任务启动 target=$TARGET floor=$FLOOR days=$DAYS ==="

# 0) 周末不投递：整条流水线不启动（周六=6，周日=7）
DOW=$(date +%u)
if [ "$DOW" -ge 6 ]; then
  log "今天周$DOW，按规则周末不投递，任务退出"
  exit 0
fi

# 1) 浏览器自检（必要时用专用调试 profile 启动 Chrome，端口 9229）
ensure_chrome() {
  # 优先复用用户已登录的日常 Chrome（9222 调试口），其次专用 profile（9229）
  curl -s -m 3 http://127.0.0.1:9222/json/version >/dev/null 2>&1 && return 0
  curl -s -m 3 http://127.0.0.1:9229/json/version >/dev/null 2>&1 && return 0
  local chrome="$LOCALAPPDATA/Google/Chrome/Application/chrome.exe"
  [ -f "$chrome" ] || chrome="/c/Program Files/Google/Chrome/Application/chrome.exe"
  powershell -NoProfile -Command "Start-Process -FilePath '$(cygpath -w "$chrome" 2>/dev/null || echo "$chrome")' -ArgumentList '--remote-debugging-port=9229','--user-data-dir=$LOCALAPPDATA\\BossHunterChrome','https://www.zhipin.com/web/geek/chat'" >/dev/null 2>&1
  for _ in $(seq 1 25); do
    sleep 1
    curl -s -m 2 http://127.0.0.1:9229/json/version >/dev/null 2>&1 && return 0
  done
  return 1
}
ensure_chrome || log "!!! 未能启动 Chrome 调试实例（端口 9229）"
if ! bosshunter connect >> "$LOG" 2>&1; then
  log "!!! Chrome/CDP 未连接，任务中止（请在已开远程调试的 Chrome 里登录 BOSS 后重跑）"
  exit 1
fi

# 1.5) 先停掉可能还在跑的 monitor，避免和发送抢标签页；发送结束会自动重启
powershell -NoProfile -Command "Get-CimInstance Win32_Process -Filter \"Name='bosshunter.exe'\" | Where-Object {\$_.CommandLine -like '*monitor*'} | ForEach-Object { Stop-Process -Id \$_.ProcessId -Force }" >/dev/null 2>&1
sleep 2

# 2) 采集：合肥每天采，邻城按星期轮换 4 个（加大供给，12 词×5 城×2 页 ≈ 30 分钟）
DOW=$(date +%u)
case "$DOW" in
  1) EXTRA="六安,淮南,杭州,武汉" ;;
  2) EXTRA="铜陵,芜湖,南京,上海" ;;
  3) EXTRA="蚌埠,滁州,西安,成都" ;;
  4) EXTRA="安庆,南京,杭州,广州" ;;
  5) EXTRA="马鞍山,蚌埠,武汉,深圳" ;;
  6) EXTRA="宣城,阜阳,杭州,苏州" ;;
  7) EXTRA="南京,苏州,上海,武汉" ;;
esac
log "采集城市: ${CITIES:-合肥,$EXTRA}"
python scripts/hermes_prep.py collect --cities "${CITIES:-合肥,$EXTRA}" --pages "${PAGES:-2}" --limit 200 >> "$LOG" 2>&1

# 3) 评分新岗位
bosshunter score >> "$LOG" 2>&1

# 4) 选队列：70 分以下是硬下限，不发；队列不足就少发，不降档
NEED=$(python -c "print(int($TARGET*1.8))")
python scripts/hermes_prep.py select --n "$NEED" --floor "$FLOOR" --days "$DAYS" >> "$LOG" 2>&1
QUEUED=$(python -c "import sqlite3;c=sqlite3.connect('data/bosshunter.db');print(c.execute(\"select count(*) from jobs where status in ('approved','ready') and score>=70\").fetchone()[0])")
if [ "$QUEUED" -lt "$TARGET" ]; then
  log "警告：70 分以上候选只有 $QUEUED 条，不足 $TARGET，今天按实际数量发（不降档）"
fi

# 5) 生成招呼语（只处理 approved 且无招呼语的）
bosshunter greet >> "$LOG" 2>&1

# 6) 窗口内多轮发送
while true; do
  sent=$(count)
  if [ "$sent" -ge "$TARGET" ]; then
    log "已达目标 $TARGET（共 $sent）"
    break
  fi
  if in_window; then
    # 把 daily_limit 直接设成目标总数（send 内部按「已发数」算剩余额度，因此是绝对值不是相对值）
    python - "$TARGET" <<'PY'
import sys, yaml
target = int(sys.argv[1])
p = 'config.yaml'
d = yaml.safe_load(open(p, encoding='utf-8'))
d.setdefault('throttle', {})['daily_limit'] = target
yaml.safe_dump(d, open(p, 'w', encoding='utf-8'), allow_unicode=True, sort_keys=False)
PY
    log "send 开始，已发 $sent（今日总上限 $TARGET）"
    bosshunter send >> "$LOG" 2>&1
    after=$(count)
    log "send 结束，已发 $after"
    if [ "$after" -le "$sent" ]; then
      log "本轮无新增（池子耗尽或全部失败），退出发送循环"
      break
    fi
  else
    sleep 120
  fi
done

# 7) 日报
python scripts/hermes_prep.py report >> "$LOG" 2>&1

# 8) 常驻监听 HR 回复
log "monitor 启动"
nohup bosshunter monitor --interval 30 >> "$LOG" 2>&1 &
