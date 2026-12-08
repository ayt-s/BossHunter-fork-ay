#!/bin/bash
# 当天补跑：生成招呼语 → 窗口内多轮发送 → 日报 → 监听
cd /d/cli_ai/boss-hunter || exit 1
LOG="data/logs/daily-$(date +%Y%m%d).log"
TARGET="${1:-150}"
log() { echo "[$(date '+%F %T')] $*" >> "$LOG"; }
sent_count() {
  python -c "import sqlite3;c=sqlite3.connect('data/bosshunter.db');print(c.execute(\"select count(*) from history where action='sent' and date(created_at)=date('now')\").fetchone()[0])"
}

log "=== 补跑启动：greet + send（目标 $TARGET）==="
bosshunter greet >> "$LOG" 2>&1
log "greet 结束，待发池 $(python -c "import sqlite3;c=sqlite3.connect('data/bosshunter.db');print(c.execute(\"select count(*) from jobs where status='ready' and greeting is not null and trim(greeting)!=''\").fetchone()[0])") 条已备好招呼语"

for round in 1 2 3 4 5 6; do
  sent=$(sent_count)
  if [ "$sent" -ge "$TARGET" ]; then log "已达目标 $TARGET"; break; fi
  log "send 开始，已发 $sent"
  bosshunter send >> "$LOG" 2>&1
  after=$(sent_count)
  log "send 结束，已发 $after"
  if [ "$after" -le "$sent" ]; then log "本轮无新增，退出"; break; fi
done

python scripts/hermes_prep.py report >> "$LOG" 2>&1
log "monitor 启动"
nohup bosshunter monitor --interval 30 >> "$LOG" 2>&1 &
