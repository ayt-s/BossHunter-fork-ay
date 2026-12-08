#!/bin/bash
# 多轮发送直到打满日限（150）→ 再进入持续监听
cd /d/cli_ai/boss-hunter || exit 1
LOG="data/logs/run2-$(date +%Y%m%d-%H%M).log"
count() {
  python -c "import sqlite3;c=sqlite3.connect('data/bosshunter.db');print(c.execute(\"select count(*) from history where action='sent' and date(created_at)=date('now')\").fetchone()[0])"
}
echo "=== 多轮发送启动 $(date '+%F %T') ===" >> "$LOG"
last=$(count)
echo "起始已发: $last" >> "$LOG"
for round in 1 2 3 4 5; do
  cur=$(count)
  if [ "$cur" -ge 150 ]; then
    echo "已达日限 150，停止发送" >> "$LOG"
    break
  fi
  echo "=== 第 $round 轮 send 开始 $(date '+%F %T') 已发 $cur ===" >> "$LOG"
  bosshunter send --force >> "$LOG" 2>&1
  new=$(count)
  echo "=== 第 $round 轮 send 结束 $(date '+%F %T') 已发 $new ===" >> "$LOG"
  if [ "$new" -le "$cur" ]; then
    echo "本轮无新增发送，退出循环" >> "$LOG"
    break
  fi
done
echo "=== monitor 开始 $(date '+%F %T') ===" >> "$LOG"
bosshunter monitor --interval 30 >> "$LOG" 2>&1
echo "=== monitor 退出 $(date '+%F %T') ===" >> "$LOG"
