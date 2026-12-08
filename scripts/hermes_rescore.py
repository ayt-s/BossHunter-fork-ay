"""用新的 2 年经验简历口径，重评近 14 天被过滤的岗位（45-69 分）。"""
import sqlite3
import subprocess
import sys

DB = "data/bosshunter.db"
FLOOR, CEIL = 45, 69
DAYS = 14


def main() -> None:
    conn = sqlite3.connect(DB)
    rows = conn.execute(
        "select id from jobs where score between ? and ? and date(created_at) >= date('now', ?) "
        "and status in ('filtered','scored')",
        (FLOOR, CEIL, f"-{DAYS} day"),
    ).fetchall()
    ids = [r[0] for r in rows]
    print(f"待重评 {len(ids)} 个", flush=True)
    if not ids:
        return
    for i in range(0, len(ids), 200):
        batch = ids[i:i + 200]
        q = ",".join("?" * len(batch))
        conn.execute(f"update jobs set score=NULL, status='pending' where id in ({q})", batch)
    conn.commit()

    for attempt in range(1, 6):
        proc = subprocess.run(["bosshunter", "score"], capture_output=True, text=True)
        tail = (proc.stdout or "").strip().splitlines()[-3:]
        print(f"[评分第 {attempt} 轮] " + " / ".join(tail), flush=True)
        left = conn.execute("select count(*) from jobs where status='pending'").fetchone()[0]
        print(f"  剩余 pending {left}", flush=True)
        if left == 0:
            break

    print("[选队]", flush=True)
    subprocess.run([sys.executable, "scripts/hermes_prep.py", "select", "--n", "400", "--floor", "70", "--days", "14"])
    print("[招呼语]", flush=True)
    for attempt in range(1, 4):
        subprocess.run(["bosshunter", "greet"])
        left = conn.execute("select count(*) from jobs where status='approved'").fetchone()[0]
        print(f"  第 {attempt} 轮后剩余未生成 {left}", flush=True)
        if left == 0:
            break
    ready = conn.execute(
        "select count(*) from jobs where status in ('ready','approved') and score>=70 "
        "and greeting is not null and trim(greeting)!=''"
    ).fetchone()[0]
    print(f"完成。可发 {ready} 条", flush=True)


if __name__ == "__main__":
    sys.exit(main())
