# -*- coding: utf-8 -*-
"""业绩层：A股季报/年报业绩（东方财富数据中心“业绩报表” RPT_LICO_FN_CPD），给每只股票打业绩等级。

每条财报带公告日期（NOTICE_DATE），grade_at(code, date) 只用当天之前已公告的财报 → 回测里没有未来函数。
用法：python3 fundamentals.py            更新最近两期（日常，扫描时自动调用，一天最多一次）
      python3 fundamentals.py history    下载近 6 年全部季报（回测用，约 2–4 分钟）
      python3 fundamentals.py 600519     看某只股票的业绩等级

等级（财报都是年初至今累计口径；ROE 按月份年化）：
  优：盈利，净利润同比 ≥20%，营收同比 ≥10%，年化 ROE ≥10%，每股经营现金流 >0，且上一期净利润同比也 >0（增长有持续性）
  良：盈利，净利润同比 >0，营收同比 >0（不满足“优”）
  中：盈利但增长不满足“良”（例如利润下滑但没超过 30%）
  差：亏损，或净利润同比 ≤ −30%
"""
import json
import os
import sys
import time
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
CACHE = os.path.join(HERE, "cache", "fundamentals.json")
API = "https://datacenter-web.eastmoney.com/api/data/v1/get"
COLS = "SECURITY_CODE,REPORTDATE,NOTICE_DATE,TOTAL_OPERATE_INCOME,YSTZ,PARENT_NETPROFIT,SJLTZ,WEIGHTAVG_ROE,XSMLL,MGJYXJJE,BASIC_EPS,BOARD_NAME"
UA = {"User-Agent": "Mozilla/5.0", "Referer": "https://data.eastmoney.com/"}
GRADES = ["优", "良", "中", "差"]

# 等级阈值（可调）
G = {"np_yoy_a": 20.0, "rev_yoy_a": 10.0, "roe_a": 10.0, "bad_np_yoy": -30.0}


def _get(params, tries=3):
    url = API + "?" + urllib.parse.urlencode(params, safe="(),'=\"")
    for k in range(tries):
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=20) as r:
                d = json.loads(r.read().decode("utf-8"))
            return d.get("result") or {"data": [], "pages": 0, "count": 0}
        except Exception:  # noqa: BLE001
            if k == tries - 1:
                raise
            time.sleep(1 + k)


def quarter_ends(n, before=None):
    """最近 n 个季度末（含当前季度之前最近的一个），新→旧"""
    t = time.gmtime(time.time() + 8 * 3600)
    y, m = t.tm_year, t.tm_mon
    out = []
    q = (m - 1) // 3  # 当前季度之前已结束的季度数
    while len(out) < n:
        if q == 0:
            y, q = y - 1, 4
        out.append("%d-%s" % (y, ["03-31", "06-30", "09-30", "12-31"][q - 1]))
        q -= 1
    return out


def fetch_period(rd):
    flt = "(REPORTDATE='%s')" % rd
    first = _get({"reportName": "RPT_LICO_FN_CPD", "columns": COLS, "pageNumber": 1, "pageSize": 500,
                  "sortColumns": "SECURITY_CODE", "sortTypes": 1, "filter": flt})
    rows = list(first.get("data") or [])
    pages = first.get("pages") or 0
    if pages > 1:
        with ThreadPoolExecutor(4) as ex:
            for r in ex.map(lambda p: _get({"reportName": "RPT_LICO_FN_CPD", "columns": COLS, "pageNumber": p, "pageSize": 500,
                                             "sortColumns": "SECURITY_CODE", "sortTypes": 1, "filter": flt}), range(2, pages + 1)):
                rows += r.get("data") or []
    out = {}
    for r in rows:
        c = r.get("SECURITY_CODE")
        if not c or not r.get("NOTICE_DATE") or not c.startswith(("60", "00", "30", "68")):   # 只要沪深A股（去掉新三板、北交所、B股）
            continue
        out[c] = {"rd": rd, "nd": r["NOTICE_DATE"][:10], "rev": r.get("TOTAL_OPERATE_INCOME"), "rev_yoy": r.get("YSTZ"),
                  "np": r.get("PARENT_NETPROFIT"), "np_yoy": r.get("SJLTZ"), "roe": r.get("WEIGHTAVG_ROE"),
                  "gm": r.get("XSMLL"), "ocf": r.get("MGJYXJJE"), "eps": r.get("BASIC_EPS"), "ind": r.get("BOARD_NAME")}
    return out


def load():
    try:
        return json.load(open(CACHE, encoding="utf-8"))
    except Exception:  # noqa: BLE001
        return {"updated": "", "periods": {}}


def save(db):
    tmp = CACHE + ".tmp"
    json.dump(db, open(tmp, "w", encoding="utf-8"), ensure_ascii=False)
    os.replace(tmp, CACHE)


def update(n=2, force=False, log=print):
    """更新最近 n 期（一天最多一次）。拿不到数据时保留旧缓存，不影响扫描。"""
    db = load()
    today = time.strftime("%Y-%m-%d", time.gmtime(time.time() + 8 * 3600))
    if not force and db.get("updated") == today and n <= 3:
        return db
    got = 0
    for rd in quarter_ends(n):
        try:
            p = fetch_period(rd)
        except Exception as e:  # noqa: BLE001
            log("业绩数据 %s 下载失败：%s（沿用本地缓存）" % (rd, e))
            continue
        if p:
            db["periods"][rd] = p
            got += len(p)
    if got:
        db["updated"] = today
        save(db)
    return db


class Book:
    """按股票整理成“公告日升序”的财报列表，按日期取当时已公告的最新一期"""

    def __init__(self, db=None):
        db = db or load()
        self.by = {}
        for rd, p in db.get("periods", {}).items():
            for c, r in p.items():
                if not c.startswith(("60", "00", "30", "68")):
                    continue
                self.by.setdefault(c, []).append(r)
        for c in self.by:
            self.by[c].sort(key=lambda r: (r["nd"], r["rd"]))
        self.updated = db.get("updated", "")

    def latest(self, code, date=None):
        """date 当天（含）之前已公告的最新一期（按报告期取最新，防止补发旧报告覆盖新报告），以及它的上一期"""
        lst = self.by.get(code) or []
        seen = [r for r in lst if date is None or r["nd"] <= date]
        if not seen:
            return None, None
        seen.sort(key=lambda r: r["rd"])
        cur = seen[-1]
        prev = seen[-2] if len(seen) >= 2 else None
        return cur, prev

    def grade_at(self, code, date=None):
        cur, prev = self.latest(code, date)
        return grade(cur, prev)


def _f(x):
    try:
        return float(x)
    except (TypeError, ValueError):
        return None


def grade(cur, prev=None):
    """返回 {"grade": 优/良/中/差, "why": [...], 主要数字…}；没有财报返回 None"""
    if not cur:
        return None
    np_, npy, rvy, roe, ocf = _f(cur["np"]), _f(cur["np_yoy"]), _f(cur["rev_yoy"]), _f(cur["roe"]), _f(cur["ocf"])
    months = {"03": 3, "06": 6, "09": 9, "12": 12}.get(cur["rd"][5:7], 12)
    roe_y = roe * 12 / months if roe is not None else None
    pnpy = _f(prev["np_yoy"]) if prev else None
    per = {"03": "一季报", "06": "中报", "09": "三季报", "12": "年报"}.get(cur["rd"][5:7], "")
    label = "%s%s" % (cur["rd"][:4], per)
    why = []
    if np_ is None:
        return None
    if np_ <= 0:
        g = "差"
        why.append("%s 亏损（归母净利润 %.2f 亿）" % (label, np_ / 1e8))
    elif npy is not None and npy <= G["bad_np_yoy"]:
        g = "差"
        why.append("%s 净利润同比 %.0f%%，大幅下滑" % (label, npy))
    else:
        a = (npy is not None and npy >= G["np_yoy_a"] and rvy is not None and rvy >= G["rev_yoy_a"]
             and roe_y is not None and roe_y >= G["roe_a"] and ocf is not None and ocf > 0 and pnpy is not None and pnpy > 0)
        b = npy is not None and npy > 0 and rvy is not None and rvy > 0
        g = "优" if a else ("良" if b else "中")
        why.append("%s 营收同比 %s、净利润同比 %s" % (label, _pct(rvy), _pct(npy)))
        if roe_y is not None:
            why.append("ROE %.1f%%（年化 %.1f%%）" % (roe, roe_y))
        if ocf is not None:
            why.append("每股经营现金流 %.2f 元%s" % (ocf, "" if ocf > 0 else "（为负，利润含金量低）"))
        if prev and pnpy is not None:
            why.append("上一期净利润同比 %s" % _pct(pnpy))
    return {"grade": g, "period": label, "notice": cur["nd"], "rev_yoy": _r(rvy), "np_yoy": _r(npy), "roe_y": _r(roe_y),
            "ocf": _r(ocf, 2), "gm": _r(_f(cur.get("gm"))), "np": _r(np_ / 1e8, 2), "industry": cur.get("ind"), "why": why}


def _pct(x):
    return "—" if x is None else "%+.0f%%" % x


def _r(x, k=1):
    return None if x is None else round(x, k)


if __name__ == "__main__":
    a = sys.argv[1:]
    if a and a[0] == "history":
        db = load()
        for rd in quarter_ends(int(a[1]) if len(a) > 1 else 24):
            if rd in db["periods"] and len(db["periods"][rd]) > 3000 and rd not in quarter_ends(2):
                continue
            p = fetch_period(rd)
            db["periods"][rd] = p
            print("  %s：%d 家" % (rd, len(p)), flush=True)
            save(db)
        print("完成：%d 期" % len(db["periods"]))
    elif a and a[0].isdigit():
        b = Book(update())
        cur, prev = b.latest(a[0])
        print(json.dumps(grade(cur, prev), ensure_ascii=False, indent=1))
    else:
        db = update(force=True)
        b = Book(db)
        cnt = {}
        for c in b.by:
            g = b.grade_at(c)
            if g:
                cnt[g["grade"]] = cnt.get(g["grade"], 0) + 1
        print("业绩数据已更新：%d 家，等级分布 %s" % (len(b.by), cnt))
