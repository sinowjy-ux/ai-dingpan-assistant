# -*- coding: utf-8 -*-
"""统计页个股弹窗数据：日K（MA5/10/20/30/60）、成交量、MACD、行情盘口、筹码峰（估算）、
近 7 个交易日涨跌表、入选（信号价）到现在的涨跌。

数据源与盯盘/比对一致：腾讯日K（前复权画图，不复权算涨跌金额）+ 腾讯实时报价。
筹码峰为估算：从近 N 日起，每天按换手率让旧筹码衰减，当天成交量按三角分布摊在当日最低~最高价之间。"""
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime
from zoneinfo import ZoneInfo

import indicators as I
import live as L
from journal import tracker as T

TZ = {"cn": "Asia/Shanghai", "us": "America/New_York"}


def _sym(code, market):
    if market == "us":
        return T.us_full_syms([code]).get(code) or ("us" + code)
    c = code.split(".")[0]
    if c[:1] in "48" or c.startswith("92"):
        return "bj" + c
    return ("sh" if c.startswith(("6", "5", "9")) else "sz") + c


def _kline(sym, market, n, fq=True):
    """[[日期, 开, 收, 高, 低, 量]] 升序。"""
    api = "usfqkline" if market == "us" else "fqkline"
    urls = (["https://web.ifzq.gtimg.cn/appstock/app/%s/get?param=%s,day,,,%d,qfq" % (api, sym, n)] if fq else []) + \
           ["https://web.ifzq.gtimg.cn/appstock/app/kline/kline?param=%s,day,,,%d" % (sym, n)]
    for url in urls:
        d = T._get_json(url, tries=2)
        try:
            node = d["data"][sym]
        except (TypeError, KeyError):
            continue
        rs = node.get("qfqday") or node.get("day") or []
        div = 100.0 if sym.startswith(("sh688", "sh689")) else 1.0     # 科创板日K成交量单位是“股”，统一成“手”
        out = []
        for r in rs:
            try:
                out.append([r[0], float(r[1]), float(r[2]), float(r[3]), float(r[4]), float(r[5]) / div if len(r) > 5 else 0.0])
            except (TypeError, ValueError, IndexError):
                continue
        if out:
            return out
    return []


def _merge_quote(k, q):
    """把实时报价并进最后一根 K 线（盘中 K 线接口可能还没有今天）。"""
    if not q or not k:
        return k
    qd = (q.get("time") or "")[:10]
    if len(qd) != 10 or qd < k[-1][0]:
        return k
    bar = [qd, q.get("open") or q["price"], q["price"], q.get("high") or q["price"], q.get("low") or q["price"],
           float(q.get("volume") or 0)]
    if qd == k[-1][0]:
        bar[5] = bar[5] or k[-1][5]
        k[-1] = bar
    else:
        k.append(bar)
    return k


def _r(x, n=2):
    return None if x is None else round(x, n)


def chips(k, float_shares=None, days=120, bins=60):
    """筹码分布估算。k: [[日期, 开, 收, 高, 低, 量(手)]]；float_shares: 流通股（股）。"""
    k = [r for r in k[-days:] if r[3] > 0 and r[4] > 0]
    if not k:
        return None
    lo, hi = min(r[4] for r in k), max(r[3] for r in k)
    if hi <= lo:
        hi = lo * 1.01 + 0.01
    step = (hi - lo) / bins
    dist = [0.0] * bins
    for r in k:
        _, o, c, h, l, v = r
        if float_shares:
            tr = min(1.0, v * 100 / float_shares)
        else:   # 没有流通股本（美股等）时按固定 5% 日换手估算
            tr = 0.05
        dist = [x * (1 - tr) for x in dist]
        avg = (o + c + h + l) / 4
        i0, i1 = int((l - lo) / step), min(bins - 1, int((h - lo) / step))
        ia = min(bins - 1, max(i0, int((avg - lo) / step)))
        w = []
        for i in range(i0, i1 + 1):     # 三角分布：均价处最高
            if i <= ia:
                w.append((i - i0 + 1) / (ia - i0 + 1))
            else:
                w.append((i1 - i + 1) / (i1 - ia + 1))
        sw = sum(w) or 1
        for j, i in enumerate(range(i0, i1 + 1)):
            dist[i] += v * w[j] / sw
    tot = sum(dist) or 1
    mids = [lo + step * (i + 0.5) for i in range(bins)]
    price = k[-1][2]
    avg_cost = sum(m * d for m, d in zip(mids, dist)) / tot
    profit = sum(d for m, d in zip(mids, dist) if m <= price) / tot * 100

    def rng(p):     # 集中度：去掉两端各 (1-p)/2 的筹码
        a = b = None
        acc = 0.0
        for m, d in zip(mids, dist):
            acc += d / tot
            if a is None and acc >= (1 - p) / 2:
                a = m
            if b is None and acc >= 1 - (1 - p) / 2:
                b = m
        return a, b
    a90, b90 = rng(0.9)
    a70, b70 = rng(0.7)
    peak = mids[max(range(bins), key=lambda i: dist[i])]
    return {"lo": _r(lo, 3), "hi": _r(hi, 3), "step": _r(step, 4),
            "bins": [[_r(m, 3), round(d / tot * 100, 3)] for m, d in zip(mids, dist)],
            "avg_cost": _r(avg_cost), "profit": _r(profit, 1), "peak": _r(peak),
            "r90": [_r(a90), _r(b90)], "r70": [_r(a70), _r(b70)],
            "conc90": _r((b90 - a90) / (b90 + a90) * 100, 1) if a90 and b90 else None,
            "days": len(k), "estimated": True}


def card(code, market="cn", date=None, price=None, time=None):
    market = market if market in ("cn", "us") else "cn"
    sym = _sym(code, market)
    with ThreadPoolExecutor(3) as ex:
        fq = ex.submit(L._cached, "q:" + sym, 10, lambda: L.quote(sym))
        fk = ex.submit(L._cached, "ck:" + sym, 60, lambda: _kline(sym, market, 260))
        fr = ex.submit(L._cached, "cr:" + sym, 60, lambda: _kline(sym, market, 40, fq=False))
        q, k, raw = fq.result(), fk.result(), fr.result()
    if q and sym.startswith(("sh688", "sh689")):     # 科创板内外盘单位是“股”，换成“手”
        q = dict(q, outer=q["outer"] / 100 if q.get("outer") else q.get("outer"), inner=q["inner"] / 100 if q.get("inner") else q.get("inner"))
    k = _merge_quote([list(r) for r in k], q)
    raw = _merge_quote([list(r) for r in raw], q)
    if not k and not q:
        raise ValueError("没有取到 %s 的行情" % code)
    closes = [r[2] for r in k]
    ma = {str(n): [_r(x, 3) for x in I.sma(closes, n)] for n in (5, 10, 20, 30, 60)}
    md = I.macd(closes) if closes else {"dif": [], "dea": [], "hist": []}
    now = datetime.now(ZoneInfo(TZ[market]))
    today = now.strftime("%Y-%m-%d")
    from monitor.service import trading_phase
    phase = trading_phase(market=market)
    qdate = (q or {}).get("time", "")[:10]
    live_today = bool(q) and qdate == today and phase in ("open", "lunch")

    # 近 7 个交易日（不复权，涨跌金额才是真实价格）
    days = []
    for i in range(max(1, len(raw) - 7), len(raw)):
        d, c, pc = raw[i][0], raw[i][2], raw[i - 1][2]
        days.append({"date": d, "open": raw[i][1], "high": raw[i][3], "low": raw[i][4], "close": c,
                     "chg_amt": _r(c - pc, 3), "chg": _r((c / pc - 1) * 100) if pc else None,
                     "volume": raw[i][5], "live": live_today and d == qdate})
    if days and q and days[-1]["date"] == qdate and q.get("prev_close"):   # 今天这一行以报价为准
        days[-1].update(close=q["price"], chg_amt=q.get("chg_amt"), chg=q.get("chg"), prev_close=q["prev_close"])
    days.reverse()

    float_shares = None
    if q and q.get("float_mcap") and q.get("price") and market == "cn":
        float_shares = q["float_mcap"] * 1e8 / q["price"]
    cp = chips(k, float_shares)

    cur = (q or {}).get("price") or (closes[-1] if closes else None)
    since = None
    if price and cur:
        after = [r for r in raw if date and r[0] > date]
        since = {"date": date, "time": time or "", "price": price, "now": cur,
                 "chg_amt": _r(cur - price, 3), "chg": _r((cur / price - 1) * 100),
                 "days": len(after), "high": max(r[3] for r in after) if after else None}
        if since["high"]:
            since["max_chg"] = _r((since["high"] / price - 1) * 100)
    K = 120     # 图上显示最近 120 根
    return {"code": code, "market": market, "sym": sym, "name": (q or {}).get("name") or code,
            "quote": q, "phase": phase, "live": live_today, "today": today,
            "kline": k[-K:], "ma": {n: v[-K:] for n, v in ma.items()},
            "macd": {n: [_r(x, 4) for x in v[-K:]] for n, v in md.items()},
            "chips": cp, "days": days, "since": since}


# ---------------- 弹窗周期切换：分时 / 5日 / 10日 / 日K / 周K / 月K / 年K ----------------
PERIODS = {"min": "分时", "5d": "5日", "10d": "10日", "day": "日K", "week": "周K", "month": "月K", "year": "年K"}


def _kline_p(sym, market, period, n):
    """周/月 K（前复权）：[[日期, 开, 收, 高, 低, 量(手)]] 升序。"""
    api = "usfqkline" if market == "us" else "fqkline"
    d = T._get_json("https://web.ifzq.gtimg.cn/appstock/app/%s/get?param=%s,%s,,,%d,qfq" % (api, sym, period, n), tries=2)
    try:
        node = d["data"][sym]
    except (TypeError, KeyError):
        return []
    rs = node.get("qfq" + period) or node.get(period) or []
    div = 100.0 if sym.startswith(("sh688", "sh689")) else 1.0
    out = []
    for r in rs:
        try:
            out.append([r[0], float(r[1]), float(r[2]), float(r[3]), float(r[4]), float(r[5]) / div if len(r) > 5 else 0.0])
        except (TypeError, ValueError, IndexError):
            continue
    return out


def _years(month):
    """年K 由月K 合成。"""
    out = []
    for r in month:
        y = r[0][:4]
        if out and out[-1][0][:4] == y:
            b = out[-1]
            b[0], b[2], b[3], b[4], b[5] = r[0], r[2], max(b[3], r[3]), min(b[4], r[4]), b[5] + r[5]
        else:
            out.append(list(r))
    for b in out:
        b[0] = b[0][:4]
    return out


def _days_minute(sym, ndays):
    """多日分时（1 分钟）：腾讯 day/query 最多 5 天。返回 [[“MM-DD HH:MM”, 价, 均价, 量(手)]]、每天起点下标、各天昨收。"""
    d = T._get_json("https://web.ifzq.gtimg.cn/appstock/app/day/query?code=" + sym, tries=2)
    try:
        days = d["data"][sym]["data"]
    except (TypeError, KeyError):
        return [], [], []
    rows, breaks, precs = [], [], []
    for day in reversed(days[:ndays]):     # 接口是新→旧
        dt = day.get("date", "")
        breaks.append(len(rows)); precs.append(float(day.get("prec") or 0) or None)
        prev_v = 0.0
        for r in day.get("data", []):
            p = r.split(" ")
            if len(p) < 3:
                continue
            try:
                price, cv = float(p[1]), float(p[2])
                camt = float(p[3]) if len(p) > 3 else None
            except ValueError:
                continue
            avg = camt / (cv * 100) if camt and cv else None
            if avg and abs(avg / price - 1) > 0.5:
                avg = camt / cv
            rows.append(["%s-%s %s:%s" % (dt[4:6], dt[6:8], p[0][:2], p[0][2:4]), price, _r(avg, 3), max(cv - prev_v, 0)])
            prev_v = cv
    return rows, breaks, precs


def _m5(sym, ndays):
    """近 N 天 5 分钟 K：[[“MM-DD HH:MM”, 开, 收, 高, 低, 量(手)]]、每天起点下标。"""
    d = T._get_json("https://ifzq.gtimg.cn/appstock/app/kline/mkline?param=%s,m5,,%d" % (sym, ndays * 50 + 10), tries=2)
    try:
        rs = d["data"][sym]["m5"]
    except (TypeError, KeyError):
        return [], []
    div = 100.0 if sym.startswith(("sh688", "sh689")) else 1.0
    bars = []
    for r in rs:
        try:
            bars.append([r[0], float(r[1]), float(r[2]), float(r[3]), float(r[4]), float(r[5]) / div])
        except (TypeError, ValueError, IndexError):
            continue
    dates = sorted({b[0][:8] for b in bars})[-ndays:]
    bars = [b for b in bars if b[0][:8] in dates]
    breaks, last = [], None
    for i, b in enumerate(bars):
        if b[0][:8] != last:
            breaks.append(i); last = b[0][:8]
        b[0] = "%s-%s %s:%s" % (b[0][4:6], b[0][6:8], b[0][8:10], b[0][10:12])
    return bars, breaks


def series(code, market="cn", period="day"):
    """弹窗 K 线区按周期取数：kind=line（分时类，带均价线）或 candle（K 线，带 MA）；都附成交量和 MACD，方便同步缩放。"""
    market = market if market in ("cn", "us") else "cn"
    period = period if period in PERIODS else "day"
    sym = _sym(code, market)
    q = L._cached("q:" + sym, 10, lambda: L.quote(sym)) or {}
    out = {"code": code, "market": market, "period": period, "label": PERIODS[period], "prev_close": q.get("prev_close"), "breaks": []}
    if period == "min":
        m = L._cached("m:" + sym, 15, lambda: L.minute(sym))
        rows = [r for r in (m.get("rows") or []) if market == "us" or r[0] <= "15:00"]   # 去掉创业板/科创板盘后定价
        out["slots"] = 391 if market == "us" else 242
        bars = [[r[0], r[1], r[1], r[1], r[1], r[3]] for r in rows if r[1] is not None]
        out.update(kind="line", avg=[r[2] for r in rows if r[1] is not None], date=m.get("date", ""))
    elif period == "5d":
        if market == "us":
            raise ValueError("美股暂不支持 5 日分时")
        rows, breaks, precs = L._cached("d5:" + sym, 30, lambda: _days_minute(sym, 5))
        bars = [[r[0], r[1], r[1], r[1], r[1], r[3]] for r in rows]
        out.update(kind="line", avg=[r[2] for r in rows], breaks=breaks, prev_close=precs[0] if precs else out["prev_close"])
    elif period == "10d":
        if market == "us":
            raise ValueError("美股暂不支持 10 日分时")
        bars, breaks = L._cached("m10:" + sym, 30, lambda: _m5(sym, 10))
        out.update(kind="candle", breaks=breaks, note="5 分钟K")
    else:
        if period == "day":
            bars = L._cached("ck:" + sym, 60, lambda: _kline(sym, market, 260))
        elif period == "year":
            bars = _years(L._cached("cmo:" + sym, 300, lambda: _kline_p(sym, market, "month", 400)))
        else:
            bars = L._cached("c%s:%s" % (period, sym), 300, lambda: _kline_p(sym, market, period, 300))
        bars = [list(r) for r in bars]
        if period == "day":
            bars = _merge_quote(bars, q)
        out.update(kind="candle")
    if not bars:
        raise ValueError("没有取到 %s 的%s数据" % (code, PERIODS[period]))
    closes = [b[2] for b in bars]
    md = I.macd(closes)
    out["bars"] = bars
    out["macd"] = {n: [_r(x, 4) for x in v] for n, v in md.items()}
    if out["kind"] == "candle":
        out["ma"] = {str(n): [_r(x, 3) for x in I.sma(closes, n)] for n in ((5, 10, 20, 30, 60) if period != "10d" else (5, 10, 20))}
    return out


def quotes(items):
    """批量现价：items=[(market, code)] → {"market:code": (现价, 当日涨跌幅, 报价时间)}，一次请求 60 只。"""
    syms = {}
    for mk, code in items:
        syms[("us" + code) if mk == "us" else _sym(code, mk)] = "%s:%s" % (mk, code)
    out, keys = {}, list(syms)

    def one(chunk):
        t = L._get("https://qt.gtimg.cn/q=" + ",".join(chunk), "gbk")
        for line in t.split(";"):
            if "=" not in line or '"' not in line:
                continue
            sym = line.split("=")[0].strip().replace("v_", "")
            f = line.split('"')[1].split("~")
            k = syms.get(sym) or next((v for s2, v in syms.items() if s2.lower() == sym.lower()), None)
            if k and len(f) > 32 and L._f(f[3]):
                out[k] = (L._f(f[3]), L._f(f[32]), f[30])
    with ThreadPoolExecutor(4) as ex:
        list(ex.map(one, [keys[i:i + 60] for i in range(0, len(keys), 60)]))
    return out


def streaks(date, source="all", hit=False):
    from journal import db
    r = db.streaks(date, source, hit=hit)
    q = L._cached("sq:%s:%s:%s" % (date, source, hit), 15, lambda: quotes([(x["market"], x["code"]) for x in r["items"]])) if r["items"] else {}
    for x in r["items"]:
        v = q.get("%s:%s" % (x["market"], x["code"]))
        if v and x["first_price"]:
            x["now"], x["chg_today"], x["quote_time"] = v
            x["since_amt"] = round(v[0] - x["first_price"], 3)
            x["since"] = round((v[0] / x["first_price"] - 1) * 100, 2)
    return r
