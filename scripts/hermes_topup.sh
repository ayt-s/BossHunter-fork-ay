#!/usr/bin/env bash
# 等待下午队列发空 -> 补采 3 个新切片 -> 评分/选队/招呼语 -> 发到 17:30
set -u
cd /d/cli_ai/boss-hunter || exit 1

queue_empty() {
  python -c "
import sqlite3
c=sqlite3.connect('data/bosshunter.db')
n=c.execute(\"select count(*) from jobs where status in ('ready','approved') and score>=70 and greeting is not null and trim(greeting)!=''\").fetchone()[0]
print(0 if n==0 else n)
"
}

echo "[topup] $(date +%H:%M) 等待队列发空"
while :; do
  now=$(date +%H%M | sed 's/^0*//')
  [ "$now" -ge 1715 ] && { echo "[topup] 已过 17:15，放弃补货"; exit 0; }
  q=$(queue_empty)
  [ "$q" = "0" ] && break
  sleep 120
done

echo "[topup] $(date +%H:%M) 队列已空，开始补采"
python scripts/hermes_prep.py collect --cities "西安" --pages 1 --district 610112
python scripts/hermes_prep.py collect --cities "南京" --pages 1 --district 320102
python scripts/hermes_prep.py collect --cities "上海" --pages 1 --district 310104

echo "[topup] $(date +%H:%M) 采集完成，评分"
bosshunter score || true
python scripts/hermes_prep.py select --n 400 --floor 70 --days 14
bosshunter greet || true

echo "[topup] $(date +%H:%M) 开始发送"
while :; do
  now=$(date +%H%M | sed 's/^0*//')
  [ "$now" -ge 1730 ] && break
  out=$(bosshunter send 2>&1 | tail -2 | tr '\n' ' ')
  echo "[topup] $out"
  case "$out" in *"发送完成: 0 条"*) break ;; esac
done

python scripts/hermes_prep.py report 2>&1 | head -6
