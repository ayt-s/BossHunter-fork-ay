#!/bin/bash
# 先发存量、午间补采集、下午继续发——适合开盘时已有大量备好招呼语的情况
cd /d/cli_ai/boss-hunter || exit 1
TARGET="${1:-150}"
CITIES="${CITIES:-合肥,六安,淮南,杭州,武汉}"
LOG="data/logs/daily-$(date +%Y%m%d).log"
log() { echo "[$(date '+%F %T')] $*" >> "$LOG"; }
sent_count() {
  python -c "import sqlite3;c=sqlite3.connect('data/bosshunter.db');print(c.execute(\"select count(*) from history where action='sent' and date(created_at)=date('now')\").fetchone()[0])"
}
in_window() {
  local hm=$((10#$(date +%H%M)))
  { [ "$hm" -ge 800 ] && [ "$hm" -lt 1130 ]; } || { [ "$hm" -ge 1400 ] && [ "$hm" -lt 1730 ]; }
}
wait_window_open() {
  while ! in_window; do sleep 120; done
}
send_until_window_close() {
  while in_window; do
    local before=$(sent_count)
    if [ "$before" -ge "$TARGET" ]; then return; fi
    log "send 开始，已发 $before"
    bosshunter send >> "$LOG" 2>&1
    local after=$(sent_count)
    log "send 结束，已发 $after"
    [ "$after" -le "$before" ] && { log "本轮无新增，结束本轮发送"; return; }
  done
}

log "=== 先发后采模式启动 target=$TARGET cities=$CITIES ==="

# 1) 先发存量
while in_window; do send_until_window_close; break; done

# 2) 午间：先清一波 HR 回复（含周末/隔夜积压），再补采集
if [ "$(sent_count)" -lt "$TARGET" ]; then
  log "午间处理 HR 回复（单轮）"
  bosshunter monitor --once >> "$LOG" 2>&1
  log "午间补采集: $CITIES"
  python scripts/hermes_prep.py collect --cities "$CITIES" --pages 2 --limit 250 >> "$LOG" 2>&1
  bosshunter score >> "$LOG" 2>&1
  python scripts/hermes_prep.py select --n 270 --floor 70 --days 14 >> "$LOG" 2>&1
  QUEUED=$(python -c "import sqlite3;c=sqlite3.connect('data/bosshunter.db');print(c.execute(\"select count(*) from jobs where status in ('approved','ready') and score>=70\").fetchone()[0])")
  if [ "$QUEUED" -lt "$TARGET" ]; then
    log "警告：70 分以上候选只有 $QUEUED 条，今天按实际数量发（不降档）"
  fi
  bosshunter greet >> "$LOG" 2>&1
  log "采集+生成完成，待发池 $(python -c "import sqlite3;c=sqlite3.connect('data/bosshunter.db');print(c.execute(\"select count(*) from jobs where status='ready' and greeting is not null and trim(greeting)!=''\").fetchone()[0])")"
fi

# 3) 下午窗口继续发
wait_window_open
send_until_window_close

# 4) 日报 + 监听
python scripts/hermes_prep.py report >> "$LOG" 2>&1
log "monitor 启动"
nohup bosshunter monitor --interval 30 >> "$LOG" 2>&1 &
