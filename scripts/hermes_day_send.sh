#!/bin/bash
# 白天多窗口发送：08:00-11:30 / 14:00-17:30，窗口外自动等待；发满 daily_limit 或池子耗尽后转监听
cd /d/cli_ai/boss-hunter || exit 1
LOG="data/logs/day-$(date +%Y%m%d).log"
LIMIT=150

count() {
  python -c "import sqlite3;c=sqlite3.connect('data/bosshunter.db');print(c.execute(\"select count(*) from history where action='sent' and date(created_at)=date('now')\").fetchone()[0])"
}
in_window() {
  local hm=$((10#$(date +%H%M)))
  { [ "$hm" -ge 800 ] && [ "$hm" -lt 1130 ]; } || { [ "$hm" -ge 1400 ] && [ "$hm" -lt 1730 ]; }
}
stop_monitor() {
  powershell -NoProfile -Command "Get-CimInstance Win32_Process -Filter \"Name='bosshunter.exe'\" | Where-Object {\$_.CommandLine -like '*monitor*'} | ForEach-Object { Stop-Process -Id \$_.ProcessId -Force }" >/dev/null 2>&1
}
start_monitor() {
  nohup bosshunter monitor --interval 30 >> "$LOG" 2>&1 &
}

echo "=== 白天发送任务启动 $(date '+%F %T') 已发 $(count) ===" >> "$LOG"
if ! bosshunter connect >> "$LOG" 2>&1; then
  echo "!!! Chrome/CDP 连接失败，任务退出，请先手动打开 Chrome 并登录 BOSS" >> "$LOG"
  exit 1
fi
stop_monitor
sleep 3

while true; do
  sent=$(count)
  if [ "$sent" -ge "$LIMIT" ]; then
    echo "=== $(date '+%F %T') 已达日限 $LIMIT（共 $sent），停止发送 ===" >> "$LOG"
    break
  fi
  if in_window; then
    echo "=== $(date '+%F %T') send 开始，已发 $sent ===" >> "$LOG"
    bosshunter send >> "$LOG" 2>&1
    after=$(count)
    echo "=== $(date '+%F %T') send 结束，已发 $after ===" >> "$LOG"
    if [ "$after" -le "$sent" ]; then
      echo "=== 本轮无新增，可能池子耗尽或全部失败，退出发送循环 ===" >> "$LOG"
      break
    fi
  else
    sleep 120
  fi
done

echo "=== $(date '+%F %T') monitor 启动 ===" >> "$LOG"
start_monitor
