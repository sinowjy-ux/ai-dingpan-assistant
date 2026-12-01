# -*- coding: utf-8 -*-
"""强势层：右侧上升通道（日K计算）+ 主力资金流向（腾讯行情全市场主力净流入）。

上升通道（第 t 天，只用 t 及之前的数据）：
  1) 均线多头：收盘 > 20 日线 > 60 日线
  2) 20 日线向上（比 5 天前高），60 日线向上（比 20 天前高）
  3) 低点抬高：近 20 日最低价 > 之前 20 日（第 21–40 日）最低价
  4) 近 60 日涨幅 > 0，且收盘离近 60 日最高价不超过 15%（还在通道上沿附近，没有掉头）
主力资金：
  流入强：今日主力净流入 > 0 且近 5 日主力净流入 > 0
  流入：  近 5 日主力净流入 > 0
  流出：  近 5 日主力净流入 ≤ 0
用法：python3 strength.py    更新全市场主力资金并打印概况
"""
import json
import os
import time
import urllib.request
from concurrent.futures import ThreadPoolExecutor

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
FLOW_CACHE = os.path.join(HERE, "cache", "flow_latest.json")
T = {"ma_up_short": 5, "ma_up_long": 20, "near_high": 0.15}


# ---------- 上升通道 ----------
def trend_at(c, h, l, ma20, ma60, t):
    """返回 {"ok": bool, "why": [...], "r20": 20 日涨幅%, "r60": 60 日涨幅%, "to_high": 距 60 日高点%}；数据不够返回 None"""
    if t < 80 or np.isnan(ma60[t - T["ma_up_long"]]):
        return None
    hi60 = h[t - 59:t + 1].max()
    r20 = (c[t] / c[t - 20] - 1) * 100
    r60 = (c[t] / c[t - 60] - 1) * 100
    to_high = (1 - c[t] / hi60) * 100
    low_a, low_b = l[t - 19:t + 1].min(), l[t - 39:t - 19].min()
    conds = [
        (c[t] > ma20[t] > ma60[t], "均线多头（收盘 > 20 日线 > 60 日线）", "均线不是多头排列"),
        (ma20[t] > ma20[t - T["ma_up_short"]] and ma60[t] > ma60[t - T["ma_up_long"]], "20 日线、60 日线都向上", "均线没有同时向上"),
        (low_a > low_b, "低点抬高（近 20 日低点 %.2f > 前 20 日低点 %.2f）" % (low_a, low_b), "低点没有抬高"),
        (r60 > 0 and to_high <= T["near_high"] * 100, "近 60 日涨 %.1f%%，距 60 日高点 %.1f%%" % (r60, to_high),
         "近 60 日涨 %.1f%%、距高点 %.1f%%，不在通道上沿" % (r60, to_high)),
    ]
    ok = all(x[0] for x in conds)
    return {"ok": bool(ok), "why": [x[1] if x[0] else x[2] for x in conds], "r20": round(float(r20), 1),
            "r60": round(float(r60), 1), "to_high": round(float(to_high), 1)}


def trend_ctx(ctx, t):
    return trend_at(ctx.c, ctx.h, ctx.l, ctx.ma[20], ctx.ma[60], t)


# ---------- 主力资金 ----------
UA = {"User-Agent": "Mozilla/5.0"}


def _get(url, tries=3):
    for k in range(tries):
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=15) as r:
                return json.loads(r.read().decode("utf-8", "ignore"))
        except Exception:  # noqa: BLE001
            if k == tries - 1:
                raise
            time.sleep(1 + k)


def _f(x):
    try:
        return float(x)
    except (TypeError, ValueError):
        return None


def fetch_flow(log=print):
    """全市场主力资金（腾讯）：今日主力净流入、近 5 日主力净流入（万元）。失败时沿用本地缓存。"""
    url = "https://proxy.finance.qq.com/cgi/cgi-bin/rank/hs/getBoardRankList?_appver=11.17.0&board_code=aStock&sort_type=price&direct=down&offset=%d&count=200"
    try:
        first = _get(url % 0)["data"]
        total = int(first.get("total", 0))
        items = list(first["rank_list"])
        with ThreadPoolExecutor(6) as ex:
            for d in ex.map(lambda o: _get(url % o)["data"]["rank_list"], range(200, total, 200)):
                items += d
        out = {}
        for x in items:
            code = x.get("code", "")[2:]
            today, i5, o5 = _f(x.get("zljlr")), _f(x.get("zllr_d5")), _f(x.get("zllc_d5"))
            if not code or today is None:
                continue
            amt = _f(x.get("turnover"))   # 当日成交额（万元）
            out[code] = {"today": today, "d5": (i5 - o5) if i5 is not None and o5 is not None else None,
                         "today_pct": round(today / amt * 100, 1) if amt else None}
        if len(out) < 3000:
            raise ValueError("只拿到 %d 只" % len(out))
        db = {"time": time.strftime("%Y-%m-%d %H:%M", time.gmtime(time.time() + 8 * 3600)), "flow": out}
        tmp = FLOW_CACHE + ".tmp"
        json.dump(db, open(tmp, "w", encoding="utf-8"), ensure_ascii=False)
        os.replace(tmp, FLOW_CACHE)
        return db
    except Exception as e:  # noqa: BLE001
        log("主力资金数据更新失败：%s（沿用本地缓存）" % e)
        return load_flow()


def load_flow():
    try:
        return json.load(open(FLOW_CACHE, encoding="utf-8"))
    except Exception:  # noqa: BLE001
        return {"time": "", "flow": {}}


def flow_grade(rec):
    """rec = {"today": 万元, "d5": 万元}；返回 {"grade": 流入强/流入/流出, "why": [...]}"""
    if not rec or rec.get("d5") is None:
        return None
    td, d5 = rec["today"], rec["d5"]
    g = "流入强" if (td > 0 and d5 > 0) else ("流入" if d5 > 0 else "流出")
    yi = lambda x: "%+.2f 亿" % (x / 1e4)  # noqa: E731
    why = ["今日主力净流入 %s%s" % (yi(td), "（占成交额 %.1f%%）" % rec["today_pct"] if rec.get("today_pct") is not None else ""),
           "近 5 日主力净流入 %s" % yi(d5)]
    return {"grade": g, "today": round(td / 1e4, 3), "d5": round(d5 / 1e4, 3), "why": why}


# ---------- 东方财富个股资金流历史（约 120 个交易日，回测用） ----------
HIST = os.path.join(HERE, "cache", "flow_hist.json")


def flow_history(code):
    sec = ("1." if code.startswith("6") else "0.") + code
    url = ("https://push2his.eastmoney.com/api/qt/stock/fflow/daykline/get?secid=%s&lmt=0&klt=101"
           "&fields1=f1,f2,f3&fields2=f51,f52,f53,f54,f55,f56" % sec)
    req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0", "Referer": "https://data.eastmoney.com/"})
    with urllib.request.urlopen(req, timeout=15) as r:
        d = json.loads(r.read().decode("utf-8"))
    return {k.split(",")[0]: float(k.split(",")[1]) / 1e4 for k in ((d.get("data") or {}).get("klines") or [])}   # 日期 → 主力净流入（万元）


if __name__ == "__main__":
    db = fetch_flow()
    gs = {}
    for c, r in db["flow"].items():
        g = flow_grade(r)
        if g:
            gs[g["grade"]] = gs.get(g["grade"], 0) + 1
    print("主力资金 %s：%d 只，%s" % (db["time"], len(db["flow"]), gs))
