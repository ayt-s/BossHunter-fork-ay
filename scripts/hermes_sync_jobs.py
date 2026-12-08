"""把 B 实例采集到的高分岗位导入 A 实例（A 负责发送，B 只做采集）。

用法（在 A 目录下）：
    python scripts/hermes_sync_jobs.py            # 干跑，只报告可导入数量
    python scripts/hermes_sync_jobs.py --apply    # 真正写入

规则：
- 只导入 B 库 score>=70、status in ('ready','scored','approved','pending') 的岗位
- 按 url 去重（A 已存在则跳过）
- 按 company 去重（A 已联系过的公司跳过，避免二次打扰）
- 导入后 status='approved'、greeting=NULL，交给 A 的 `bosshunter greet` 生成定制招呼语
"""
from __future__ import annotations

import argparse
import sqlite3
from pathlib import Path

A_DB = Path("data/bosshunter.db")
B_DB = Path("../boss-hunter-b/data/bosshunter.db")
FLOOR = 70


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--apply", action="store_true")
    ap.add_argument("--b-db", default=str(B_DB))
    ap.add_argument("--floor", type=int, default=FLOOR)
    args = ap.parse_args()

    b_path = Path(args.b_db)
    if not b_path.exists():
        raise SystemExit(f"B 库不存在: {b_path.resolve()}")

    a = sqlite3.connect(A_DB)
    a.row_factory = sqlite3.Row
    b = sqlite3.connect(b_path)
    b.row_factory = sqlite3.Row

    a_urls = {r[0] for r in a.execute("select url from jobs") if r[0]}
    a_companies = {
        r[0]
        for r in a.execute(
            "select distinct company from jobs where status in ('sent','replied','resume_sent','follow_up_sent')"
        )
        if r[0]
    }

    rows = b.execute(
        "select id,url,title,company,city,salary,score,jd,greeting,created_at "
        "from jobs where score >= ? and status in ('ready','scored','approved','pending','filtered')",
        (args.floor,),
    ).fetchall()

    incoming = [r for r in rows if r["url"] and r["url"] not in a_urls and r["company"] not in a_companies]
    print(f"B 库候选 {len(rows)} 条，去重后待导入 {len(incoming)} 条")
    for r in incoming[:5]:
        print(f"  {r['score']} {r['company'][:16]} {r['title'][:22]} {r['city']}")

    if not args.apply:
        print("干跑结束（加 --apply 真正写入）")
        return

    cols = [d[0] for d in b.execute("select * from jobs limit 0").description]
    insert_cols = [c for c in cols if c != "rowid"]
    placeholders = ",".join("?" * len(insert_cols))
    sql = f"insert or replace into jobs ({','.join(insert_cols)}) values ({placeholders})"

    n = 0
    for r in incoming:
        data = dict(r)
        data["status"] = "approved"
        data["greeting"] = None
        a.execute(sql, [data.get(c) for c in insert_cols])
        n += 1
    a.commit()
    print(f"已导入 {n} 条，status=approved/greeting=NULL，等 A 的 greet 生成定制招呼语")
    print("A 当前 approved 未生成:", a.execute("select count(*) from jobs where status='approved'").fetchone()[0])


if __name__ == "__main__":
    main()
