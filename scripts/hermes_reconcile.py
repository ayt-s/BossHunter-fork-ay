"""核对当天 send_not_confirmed/no_chat_input 的岗位是否真的已送达，并按已送达记账。

读取 BOSS 会话列表（前 40 条），把「公司名 + 送达」命中的 error 岗位改成 sent。
用法: python scripts/hermes_reconcile.py [--apply]
"""

from __future__ import annotations

import argparse
import json
import sqlite3
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DB = ROOT / "data" / "bosshunter.db"
CHAT_URL = "https://www.zhipin.com/web/geek/chat"

EXTRACT_JS = """
(() => {
    const rows = Array.from(document.querySelectorAll('li[role=listitem], .friend-content'));
    return JSON.stringify(rows.map((row) => (row.innerText || row.textContent || '').replace(/\\s+/g, ' ').trim()));
})()
"""


def proxy(path: str, body: str | None = None) -> dict:
    cmd = ["curl", "-s", "-m", "20", f"http://127.0.0.1:3456{path}"]
    if body is not None:
        cmd += ["-X", "POST", "--data-binary", body]
    out = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8").stdout
    return json.loads(out or "{}")


def chat_rows() -> list[str]:
    # 会话列表的「送达」标记只在前台新开的标签里刷新，旧标签可能是过期快照
    created = proxy(f"/new?url={CHAT_URL}&background=1")
    chat_target = created.get("targetId")
    if not chat_target:
        print("无法打开会话页")
        return []
    try:
        import time

        time.sleep(4)
        value = proxy(f"/eval?target={chat_target}", EXTRACT_JS).get("value")
        return json.loads(value) if value else []
    finally:
        proxy(f"/close?target={chat_target}")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--apply", action="store_true")
    args = parser.parse_args()

    rows = chat_rows()
    print(f"会话列表行数: {len(rows)}")
    conn = sqlite3.connect(DB)
    conn.row_factory = sqlite3.Row
    jobs = conn.execute(
        """
        SELECT id, company, last_error_code, greeting
        FROM jobs
        WHERE status = 'error'
          AND date(updated_at) = date('now')
          AND last_error_code IN ('send_not_confirmed', 'no_chat_input', 'preset_delivery_unverified',
                                  'first_contact_delivery_unverified', 'send_not_confirmed')
        """
    ).fetchall()
    print(f"待核对 error 岗位: {len(jobs)}")
    confirmed, unknown = [], []
    for job in jobs:
        company = " ".join(str(job["company"] or "").split())
        hit = next((row for row in rows if company and company in row and "送达" in row), None)
        if hit:
            confirmed.append((job, hit[:90]))
        else:
            unknown.append((job, None))
    for job, hit in confirmed:
        print(f"  ✓ 已送达: {job['company'][:20]} | {hit[:60]}")
    for job, _ in unknown:
        print(f"  ? 未确认: {job['company'][:20]} ({job['last_error_code']})")

    if not args.apply:
        print("\n只读模式（加 --apply 落库）")
        return
    for job, _ in confirmed:
        conn.execute("UPDATE jobs SET status='sent', last_error=NULL, last_error_code=NULL WHERE id=?", (job["id"],))
        conn.execute(
            "INSERT INTO history (job_id, action, detail) VALUES (?, 'sent', ?)",
            (job["id"], "平台预设招呼语送达（核对会话列表后补记）"),
        )
    conn.commit()
    left = conn.execute("SELECT COUNT(*) FROM jobs WHERE status='error' AND date(updated_at)=date('now')").fetchone()[0]
    sent_today = conn.execute("SELECT COUNT(*) FROM history WHERE action='sent' AND date(created_at)=date('now')").fetchone()[0]
    print(f"\n已补记为 sent: {len(confirmed)}；仍为 error: {left}；今日 sent 合计: {sent_today}")


if __name__ == "__main__":
    sys.exit(main())
