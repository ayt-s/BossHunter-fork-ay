#!/bin/bash
# 下午窗口发送：等到 14:00，多轮发送到目标或 17:30，出日报，启监听
cd /d/cli_ai/boss-hunter || exit 1
TARGET="${1:-150}"
LOG="data/logs/daily-$(date +%Y%m%d).log"
log() { echo "[$(date '+%F %T')] $*" >> "$LOG"; }
sent_count() {
  python -c "import sqlite3;c=sqlite3.connect('data/bosshunter.db');print(c.execute(\"select count(*) from history where action='sent' and date(created_at)=date('now')\").fetchone()[0])"
}
in_window() {
  local hm=$((10#$(date +%H%M)))
  { [ "$hm" -ge 800 ] && [ "$hm" -lt 1130 ]; } || { [ "$hm" -ge 1400 ] && [ "$hm" -lt 1730 ]; }
}

log "=== 下午发送启动 target=$TARGET 当前已发 $(sent_count) ==="
while ! in_window; do sleep 60; done
while in_window; do
  before=$(sent_count)
  if [ "$before" -ge "$TARGET" ]; then log "已达目标 $TARGET"; break; fi
  log "send 开始，已发 $before"
  bosshunter send >> "$LOG" 2>&1
  after=$(sent_count)
  log "send 结束，已发 $after"
  if [ "$after" -le "$before" ]; then log "本轮无新增，结束"; break; fi
done

python scripts/hermes_prep.py report >> "$LOG" 2>&1
log "monitor 启动"
nohup bosshunter monitor --interval 30 >> "$LOG" 2>&1 &
