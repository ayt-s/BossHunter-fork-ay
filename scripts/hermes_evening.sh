#!/bin/bash
# 晚间补货：17:30 之后采集+评分+选队+生成招呼语，为次日开盘备货
cd /d/cli_ai/boss-hunter || exit 1
CITIES="${1:-南京,苏州,上海,杭州,武汉,西安}"
PAGES="${2:-2}"
LIMIT="${3:-400}"
LOG="data/logs/daily-$(date +%Y%m%d).log"
log() { echo "[$(date '+%F %T')] $*" >> "$LOG"; }

# 先停 monitor，避免和采集抢标签页
powershell -NoProfile -Command "Get-CimInstance Win32_Process -Filter \"Name='bosshunter.exe'\" | Where-Object {\$_.CommandLine -like '*monitor*'} | ForEach-Object { Stop-Process -Id \$_.ProcessId -Force }" >/dev/null 2>&1
sleep 2

log "=== 晚间补货启动 cities=$CITIES pages=$PAGES limit=$LIMIT ==="
python scripts/hermes_prep.py collect --cities "$CITIES" --pages "$PAGES" --limit "$LIMIT" >> "$LOG" 2>&1

for i in 1 2 3; do
  bosshunter score >> "$LOG" 2>&1
  LEFT=$(python -c "import sqlite3;c=sqlite3.connect('data/bosshunter.db');print(c.execute(\"select count(*) from jobs where status='pending'\").fetchone()[0])")
  log "评分轮 $i 完成，剩余 pending $LEFT"
  [ "$LEFT" -eq 0 ] && break
  sleep 20
done

python scripts/hermes_prep.py select --n 300 --floor 70 --days 14 >> "$LOG" 2>&1

for i in 1 2 3; do
  bosshunter greet >> "$LOG" 2>&1
  LEFT=$(python -c "import sqlite3;c=sqlite3.connect('data/bosshunter.db');print(c.execute(\"select count(*) from jobs where status='approved'\").fetchone()[0])")
  log "招呼语轮 $i 完成，剩余 approved $LEFT"
  [ "$LEFT" -eq 0 ] && break
  sleep 20
done

READY=$(python -c "import sqlite3;c=sqlite3.connect('data/bosshunter.db');print(c.execute(\"select count(*) from jobs where status in ('ready','approved') and score>=70 and greeting is not null and trim(greeting)!=''\").fetchone()[0])")
log "晚间补货完成，次日可发(>=70) $READY 条"
log "monitor 启动"
nohup bosshunter monitor --interval 30 >> "$LOG" 2>&1 &
