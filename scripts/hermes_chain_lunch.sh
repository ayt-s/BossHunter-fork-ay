#!/usr/bin/env bash
# 等待发送结束 -> 午饭时段采货(区县切片) -> 评分/选队/招呼语 -> 14:00 后继续发送
set -u
cd /d/cli_ai/boss-hunter || exit 1

echo "[chain] $(date +%H:%M) 等待当前发送结束..."
# Windows 的 git-bash 没有 pgrep，改用 powershell 查进程命令行
sender_running() {
  powershell -NoProfile -Command "(Get-CimInstance Win32_Process | Where-Object { \$_.CommandLine -like '*bosshunter*send*' -and \$_.Name -ne 'bash.exe' -and \$_.Name -ne 'powershell.exe' } | Measure-Object).Count" 2>/dev/null | tr -d '\r'
}
while [ "$(sender_running)" != "0" ]; do sleep 20; done
echo "[chain] $(date +%H:%M) 发送已结束，开始采货"

python scripts/hermes_prep.py collect --cities "杭州" --pages 1 --district 330102
python scripts/hermes_prep.py collect --cities "杭州" --pages 1 --district 330105
python scripts/hermes_prep.py collect --cities "上海" --pages 1 --district 310105
python scripts/hermes_prep.py collect --cities "苏州" --pages 1 --district 320508

echo "[chain] $(date +%H:%M) 采集完成，评分"
bosshunter score || true
python scripts/hermes_prep.py select --n 400 --floor 70 --days 14
bosshunter greet || true

echo "[chain] $(date +%H:%M) 等待 14:00 窗口"
while [ "$(date +%H%M | sed 's/^0*//')" -lt 1400 ]; do sleep 60; done

echo "[chain] $(date +%H:%M) 开始发送直到 17:30 或队列空"
while :; do
  now=$(date +%H%M | sed 's/^0*//')
  [ "$now" -ge 1730 ] && break
  out=$(bosshunter send 2>&1 | tail -2 | tr '\n' ' ')
  echo "[chain] $out"
  case "$out" in *"发送完成: 0 条"*) break ;; esac
done

python scripts/hermes_prep.py report 2>&1 | head -6
