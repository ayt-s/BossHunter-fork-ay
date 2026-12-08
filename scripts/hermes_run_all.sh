#!/bin/bash
# 全流程：生成招呼语 → 按城市优先级发送 → 持续监听 HR 回复
cd /d/cli_ai/boss-hunter || exit 1
LOG="data/logs/run-$(date +%Y%m%d-%H%M).log"
echo "=== BossHunter 全流程启动 $(date '+%F %T') ===" >> "$LOG"

echo "=== greet 开始 $(date '+%F %T') ===" >> "$LOG"
bosshunter greet >> "$LOG" 2>&1
echo "=== greet 结束 $(date '+%F %T') ===" >> "$LOG"

echo "=== send 开始 $(date '+%F %T') ===" >> "$LOG"
bosshunter send --force >> "$LOG" 2>&1
echo "=== send 结束 $(date '+%F %T') ===" >> "$LOG"

echo "=== monitor 开始 $(date '+%F %T') ===" >> "$LOG"
bosshunter monitor --interval 30 >> "$LOG" 2>&1
echo "=== monitor 退出 $(date '+%F %T') ===" >> "$LOG"
