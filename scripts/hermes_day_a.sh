#!/usr/bin/env bash
# A 号 2026-11-19 起的日流程：新城市（无锡/宁波）+ 本地 5 城新区 -> 评分 -> 招呼语 -> 窗口内多轮发送
set -u
cd /d/cli_ai/boss-hunter || exit 1

echo "[A] $(date +%H:%M) 先处理 HR 回复（优先，不占用采集页）"
bosshunter monitor --once || true

echo "[A] $(date +%H:%M) 开始采集"
python scripts/hermes_prep.py collect --cities "无锡" --pages 1
python scripts/hermes_prep.py collect --cities "宁波" --pages 1
python scripts/hermes_prep.py collect --cities "西安" --pages 1 --district 610103

echo "[A] $(date +%H:%M) 评分"
bosshunter score || true
python scripts/hermes_prep.py select --n 400 --floor 70 --days 14
bosshunter greet || true

echo "[A] $(date +%H:%M) 等待/发送（09:00-11:30）"
while :; do
  n=$(date +%H%M | sed 's/^0*//')
  [ "$n" -ge 900 ] && break
  sleep 60
done
while :; do
  n=$(date +%H%M | sed 's/^0*//')
  [ "$n" -ge 1130 ] && break
  out=$(bosshunter send 2>&1 | tail -2 | tr '\n' ' ')
  echo "[A] $out"
  case "$out" in *"发送完成: 0 条"*) break ;; esac
done

python scripts/hermes_prep.py report 2>&1 | head -5
