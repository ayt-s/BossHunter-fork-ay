"""Hermes 辅助脚本：城市优先级排序 / 定向采集 / 按城市优先级挑选投递队列。

用法：
    python scripts/hermes_prep.py reorder          # 按距离合肥远近重排城市
    python scripts/hermes_prep.py collect [--cities 合肥,六安] [--pages 3] [--limit 300]
    python scripts/hermes_prep.py pool             # 打印候选池统计
    python scripts/hermes_prep.py select [--n 160] [--floor 50]
"""

from __future__ import annotations

import argparse
import math
import sqlite3
import sys
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]
CONFIG = ROOT / "config.yaml"
DB = ROOT / "data" / "bosshunter.db"

# 城市名 -> (纬度, 经度)
COORDS = {
    "合肥": (31.8206, 117.2272),
    "六安": (31.7529, 116.5080),
    "淮南": (32.6255, 116.9998),
    "杭州": (30.2741, 120.1551),
    "武汉": (30.5928, 114.3055),
    "西安": (34.3416, 108.9398),
    "成都": (30.5728, 104.0668),
    "广州": (23.1291, 113.2644),
    "深圳": (22.5431, 114.0579),
    "滁州": (32.3039, 118.3167),
    "蚌埠": (32.9155, 117.3893),
    "马鞍山": (31.6705, 118.5063),
    "芜湖": (31.3525, 118.4331),
    "铜陵": (30.9454, 117.8121),
    "池州": (30.6647, 117.4915),
    "安庆": (30.5433, 117.0633),
    "宣城": (30.9407, 118.7583),
    "阜阳": (32.8901, 115.8145),
    "宿州": (33.6461, 116.9642),
    "淮北": (33.9544, 116.7983),
    "南京": (32.0603, 118.7969),
    "苏州": (31.2989, 120.5853),
    "上海": (31.2304, 121.4737),
    "无锡": (31.4912, 120.3119),
    "宁波": (29.8683, 121.5440),
    "长沙": (28.2282, 112.9388),
    "东莞": (23.0207, 113.7518),
    "常州": (31.8107, 119.9740),
    "青岛": (36.0671, 120.3826),
    "厦门": (24.4798, 118.0894),
    "天津": (39.0842, 117.2009),
    "郑州": (34.7466, 113.6254),
    "重庆": (29.5630, 106.5516),
    "佛山": (23.0219, 113.1214),
    "大连": (38.9140, 121.6147),
    "南昌": (28.6820, 115.8579),
    "福州": (26.0745, 119.2965),
    "昆明": (25.0389, 102.7183),
    "贵阳": (26.6470, 106.6302),
    "济南": (36.6512, 117.1201),
    "石家庄": (38.0428, 114.5149),
    "太原": (37.8706, 112.5489),
    "兰州": (36.0611, 103.8343),
    "南宁": (22.8170, 108.3665),
    "沈阳": (41.8057, 123.4315),
}

EXTRA_CITY_CODES = {"淮南": "101220400", "南京": "101190100"}

BASE = COORDS["合肥"]


def km(city: str) -> float:
    lat, lon = COORDS[city]
    dlat = math.radians(lat - BASE[0])
    dlon = math.radians(lon - BASE[1])
    a = math.sin(dlat / 2) ** 2 + math.cos(math.radians(BASE[0])) * math.cos(math.radians(lat)) * math.sin(dlon / 2) ** 2
    return 2 * 6371 * math.asin(math.sqrt(a))


def city_order() -> list[str]:
    return sorted(COORDS, key=km)


def reorder() -> None:
    data = yaml.safe_load(CONFIG.read_text(encoding="utf-8"))
    order = city_order()
    data.setdefault("profile", {})["target_cities"] = order
    for holder in (data.setdefault("search", {}), data.get("platforms", {}).get("boss", {}).setdefault("search", {})):
        holder["cities"] = list(order)
        codes = holder.get("city_codes") or {}
        for city, code in EXTRA_CITY_CODES.items():
            codes.setdefault(city, code)
        holder["city_codes"] = codes
    CONFIG.write_text(yaml.safe_dump(data, allow_unicode=True, sort_keys=False), encoding="utf-8")
    print("城市优先级（由近到远）：")
    for index, city in enumerate(order, 1):
        print(f"  {index:2d}. {city:<4s} {km(city):.0f} km")


def collect(cities: list[str], pages: int, limit: int | None, districts: list[str] | None = None) -> None:
    sys.path.insert(0, str(ROOT / "src"))
    import os

    os.chdir(ROOT)
    from bosshunter.browser import configure
    from bosshunter.config import load_config
    from bosshunter.scraper.jobs import scrape_jobs

    config = load_config(CONFIG)
    configure(config)
    config["search"]["cities"] = cities
    config["search"]["max_pages"] = pages
    if districts:
        base_filters = config["search"].get("filters")
        merged = dict(base_filters) if isinstance(base_filters, dict) else {}
        merged["district"] = districts
        config["search"]["filters"] = merged
    if isinstance(config.get("platforms"), dict) and config["platforms"].get("boss"):
        config["platforms"]["boss"]["search"]["cities"] = cities
        config["platforms"]["boss"]["search"]["max_pages"] = pages
        if districts:
            config["platforms"]["boss"]["search"]["filters"] = config["search"]["filters"]
    keywords = config["search"]["keywords"]
    print(f"采集城市顺序: {cities}  关键词 {len(keywords)} 个  每组合最多 {pages} 页")
    total = 0
    for city in cities:
        config["search"]["cities"] = [city]
        if config["platforms"].get("boss"):
            config["platforms"]["boss"]["search"]["cities"] = [city]
        before = total
        added = scrape_jobs(config, keywords, limit)
        total += added or 0
        print(f"  [{city}] 新增 {added} 个（累计 {total}）", flush=True)
        if limit is not None and total >= limit:
            print("达到本次采集上限，停止")
            break
    print(f"采集完成，共新增 {total} 个岗位")


def pool() -> None:
    conn = sqlite3.connect(DB)
    conn.row_factory = sqlite3.Row
    rows = conn.execute(
        """
        SELECT city, CASE
                 WHEN score >= 70 THEN '70+'
                 WHEN score >= 60 THEN '60-69'
                 WHEN score >= 50 THEN '50-59'
                 WHEN score >= 40 THEN '40-49'
                 ELSE '<40' END AS bucket,
               COUNT(*) AS n
        FROM jobs
        WHERE status IN ('filtered', 'scored')
          AND deleted_at IS NULL
        GROUP BY city, bucket
        """
    ).fetchall()
    by_city: dict[str, dict[str, int]] = {}
    for row in rows:
        by_city.setdefault(row["city"], {})[row["bucket"]] = row["n"]
    print(f"{'城市':<8s}{'70+':>6s}{'60-69':>7s}{'50-59':>7s}{'40-49':>7s}{'<40':>7s}{'合计':>7s}")
    total = 0
    for city in city_order():
        bucket = by_city.get(city)
        if not bucket:
            continue
        s = sum(bucket.values())
        total += s
        print(f"{city:<8s}{bucket.get('70+',0):>6d}{bucket.get('60-69',0):>7d}{bucket.get('50-59',0):>7d}{bucket.get('40-49',0):>7d}{bucket.get('<40',0):>7d}{s:>7d}")
    print(f"优先城市候选合计: {total}")


def select(n: int, floor: int, days: int | None = None, dedupe_company: bool = True) -> None:
    conn = sqlite3.connect(DB)
    conn.row_factory = sqlite3.Row
    order = {city: index for index, city in enumerate(city_order())}
    rows = conn.execute(
        """
        SELECT id, city, company, title, score, created_at, status
        FROM jobs
        WHERE status IN ('filtered', 'scored', 'ready')
          AND deleted_at IS NULL
          AND score >= ?
        """,
        (floor,),
    ).fetchall()
    candidates = [dict(row) for row in rows if row["city"] in order]
    if dedupe_company:
        # 同一家公司只打一次招呼：已在队列/已发/已回的公司剔除（'ready' 只是评分合格，不算已联系）
        contacted = {
            " ".join(str(row["company"] or "").split()).lower()
            for row in conn.execute(
                "SELECT DISTINCT company FROM jobs WHERE status IN "
                "('approved','sent','replied','needs_resume','resume_sent')"
            )
            if row["company"]
        }
        candidates = [
            job for job in candidates
            if " ".join(str(job["company"] or "").split()).lower() not in contacted
        ]
    # 新鲜度优先：先取 days 天内发布的岗位，不够再用老岗位兜底（老岗位关闭率高，约 45% 白跑）
    fresh = candidates
    stale: list[dict] = []
    if days:
        conn.execute("SELECT 1")  # 保持连接状态
        fresh, stale = [], []
        for job in candidates:
            row = conn.execute(
                "SELECT julianday('now') - julianday(?) <= ?", (job["created_at"], days)
            ).fetchone()
            (fresh if row[0] else stale).append(job)
    key = lambda job: (order[job["city"]], -(job["score"] or 0))
    fresh.sort(key=key)
    stale.sort(key=key)
    picked = (fresh + stale)[:n]
    picked_ids = {job["id"] for job in picked}
    picked_fresh = [job for job in fresh if job["id"] in picked_ids]
    if not picked:
        print("没有符合条件的历史岗位，请先采集")
        return
    conn.executemany("UPDATE jobs SET status='approved' WHERE id=?", [(job["id"],) for job in picked])
    conn.commit()
    horizon = f"，{days} 天内 {len(picked_fresh)} 个 / 老岗位 {len(picked) - len(picked_fresh)} 个" if days else ""
    print(f"已标记 approved：{len(picked)} 个（分数下限 {floor}，同公司去重{'开' if dedupe_company else '关'}{horizon}）")
    per_city: dict[str, int] = {}
    for job in picked:
        per_city[job["city"]] = per_city.get(job["city"], 0) + 1
    for city, count in per_city.items():
        print(f"  {city}: {count}")
    scores = [job["score"] for job in picked]
    print(f"  分数区间: {min(scores)} - {max(scores)}，未入选剩余 {len(candidates) - len(picked)}")


def report() -> None:
    conn = sqlite3.connect(DB)
    conn.row_factory = sqlite3.Row

    def one(sql: str, args: tuple = ()) -> int:
        row = conn.execute(sql, args).fetchone()
        return int(row[0] or 0) if row else 0

    today_sent = one("SELECT COUNT(*) FROM history WHERE action='sent' AND date(created_at)=date('now')")
    preset = one("SELECT COUNT(*) FROM history WHERE action='sent' AND detail LIKE '%预设%' AND date(created_at)=date('now')")
    failed = one("SELECT COUNT(*) FROM history WHERE action='error' AND date(created_at)=date('now')")
    ready = one("SELECT COUNT(*) FROM jobs WHERE status='ready'")
    needs_resume = one("SELECT COUNT(*) FROM jobs WHERE status='needs_resume'")
    replied_total = one("SELECT COUNT(*) FROM jobs WHERE status IN ('replied','needs_resume','resume_sent')")
    sent_total = one("SELECT COUNT(*) FROM jobs WHERE status IN ('sent','replied','needs_resume','resume_sent')")
    print("=== BossHunter 日报 ===")
    print(f"今日已发: {today_sent}（定制 {today_sent - preset} / 平台预设 {preset}），失败 {failed}")
    print(f"待发池: {ready}；待手动发简历: {needs_resume}")
    print(f"历史: 发 {sent_total} 条，回复 {replied_total} 条，回复率 {round(replied_total / max(sent_total, 1) * 100, 2)}%")
    print("今日回复岗位:")
    rows = conn.execute(
        """
        SELECT company, city, score, title FROM jobs
        WHERE status IN ('replied','needs_resume','resume_sent') AND date(updated_at) >= date('now')
        ORDER BY score DESC
        """
    ).fetchall()
    if not rows:
        print("  （无）")
    for row in rows:
        print(f"  {row['score']} {row['city']} {row['company'][:16]} {row['title'][:24]}")
    print("今日待发简历清单:")
    rows = conn.execute(
        "SELECT company, title, url FROM jobs WHERE status='needs_resume' ORDER BY score DESC LIMIT 15"
    ).fetchall()
    if not rows:
        print("  （无）")
    for row in rows:
        print(f"  {row['company'][:16]} {row['title'][:24]} {row['url']}")


def main() -> None:
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="cmd", required=True)
    sub.add_parser("reorder")
    collect_cmd = sub.add_parser("collect")
    collect_cmd.add_argument("--cities", default="")
    collect_cmd.add_argument("--pages", type=int, default=3)
    collect_cmd.add_argument("--limit", type=int, default=None)
    collect_cmd.add_argument("--district", default="", help="BOSS 区县代码，逗号分隔，如 340104（蜀山区）")
    sub.add_parser("pool")
    select_cmd = sub.add_parser("select")
    select_cmd.add_argument("--n", type=int, default=160)
    select_cmd.add_argument("--floor", type=int, default=50)
    select_cmd.add_argument("--days", type=int, default=None, help="新鲜度优先天数（先取 N 天内发布，再用老岗位兜底）")
    select_cmd.add_argument("--no-dedupe-company", action="store_true", help="允许同一公司重复打招呼")
    sub.add_parser("report")
    args = parser.parse_args()

    if args.cmd == "reorder":
        reorder()
    elif args.cmd == "collect":
        cities = [c.strip() for c in args.cities.split(",") if c.strip()] or city_order()
        districts = [d.strip() for d in args.district.split(",") if d.strip()]
        collect(cities, args.pages, args.limit, districts)
    elif args.cmd == "pool":
        pool()
    elif args.cmd == "select":
        select(args.n, args.floor, args.days, not args.no_dedupe_company)
    elif args.cmd == "report":
        report()


if __name__ == "__main__":
    main()
