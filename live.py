# -*- coding: utf-8 -*-
"""个股实时信息（beta.2）：报价与盘口、分时、日K、个股资金流（主力/散户、超大单/大单/中单/小单）、
大盘走势（上证/深证/创业板分时）、大盘资金流向（申万一级行业主力资金合计）。

数据源：腾讯行情 qt.gtimg.cn / ifzq.gtimg.cn、腾讯资金流 proxy.finance.qq.com（东方财富对本机限流，不用）。
资金流向只有 A 股有；港股、美股只给报价、分时和日K。"""
import json
import threading
import time
import urllib.request
from concurrent.futures import ThreadPoolExecutor

import data as D

UA = {"User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)"}
INDEX = [("sh000001", "上证指数"), ("sz399001", "深证成指"), ("sz399006", "创业板指"), ("sh000688", "科创50")]
_cache, _lock = {}, threading.Lock()


def _get(url, enc="utf-8", timeout=8):
    for k in range(2):
        try:
            return urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=timeout).read().decode(enc, "ignore")
        except Exception:  # noqa: BLE001
            time.sleep(0.4 * (k + 1))
    return ""


def _cached(key, ttl, fn):
    now = time.time()
    with _lock:
        hit = _cache.get(key)
        if hit and now - hit[0] < ttl:
            return hit[1]
    val = fn()
    with _lock:
        _cache[key] = (now, val)
    return val


def _f(x, d=None):
    try:
        return float(x)
    except (TypeError, ValueError):
        return d


def quote(sym):
    """腾讯报价全字段：价格、涨跌、开高低、涨跌停、换手、量比、振幅、市盈率、市值、五档盘口、内外盘。"""
    t = _get("https://qt.gtimg.cn/q=" + sym, "gbk")
    try:
        f = t.split('"')[1].split("~")
    except IndexError:
        return None
    if len(f) < 50 or not _f(f[3]):
        return None
    a = sym[:2] in ("sh", "sz", "bj")
    px, vol, amt = _f(f[3], 0), _f(f[6], 0), _f(f[37], 0)
    # A股成交量单位：主板/创业板“手”，科创板“股”——按成交额判定，统一成“手”
    lots = vol if not a or not (vol and px and amt) or abs(amt * 1e4 / (vol * 100 * px) - 1) < 0.5 else vol / 100
    ts = f[30]
    q = {"sym": sym, "name": f[1], "code": f[2], "price": px, "prev_close": _f(f[4]), "open": _f(f[5]),
         "high": _f(f[33]), "low": _f(f[34]), "chg_amt": _f(f[31]), "chg": _f(f[32]),
         "volume": round(lots), "amount": round(amt / 1e4, 2) if a else _f(f[37]),   # A股：成交额（亿元）
         "turnover_rate": _f(f[38]), "pe": _f(f[39]), "amplitude": _f(f[43]),
         "float_mcap": _f(f[44]), "mcap": _f(f[45]), "pb": _f(f[46]),
         "limit_up": _f(f[47]) if a else None, "limit_down": _f(f[48]) if a else None,
         "vol_ratio": _f(f[49]) if a else None, "avg_price": _f(f[51]) if a and len(f) > 51 else None,
         "outer": _f(f[7]) if a else None, "inner": _f(f[8]) if a else None,
         "bids": [[_f(f[9 + 2 * i]), _f(f[10 + 2 * i])] for i in range(5)],
         "asks": [[_f(f[19 + 2 * i]), _f(f[20 + 2 * i])] for i in range(5)],
         "time": ("%s-%s-%s %s:%s:%s" % (ts[:4], ts[4:6], ts[6:8], ts[8:10], ts[10:12], ts[12:14])) if ts[:8].isdigit() else ts}
    if a and q["limit_up"] and q["limit_down"]:
        q["at_limit"] = "up" if px >= q["limit_up"] else ("down" if px <= q["limit_down"] else "")
    return q


def minute(sym):
    """当日分时：[时间, 价格, 均价, 本分钟成交量(手)]。"""
    t = _get("https://web.ifzq.gtimg.cn/appstock/app/minute/query?code=" + sym)
    try:
        d = json.loads(t)["data"][sym]
        rows, date = d["data"]["data"], d["data"].get("date", "")
    except (ValueError, KeyError, TypeError):
        return {"date": "", "rows": []}
    out, prev_v = [], 0.0
    for r in rows:
        p = r.split(" ")
        if len(p) < 3:
            continue
        price, cv = _f(p[1]), _f(p[2], 0)
        camt = _f(p[3]) if len(p) > 3 else None
        avg = round(camt / (cv * 100), 3) if camt and cv and sym[:2] in ("sh", "sz", "bj") else None
        if avg and price and abs(avg / price - 1) > 0.5:      # 科创板单位是“股”
            avg = round(camt / cv, 3)
        out.append([p[0][:2] + ":" + p[0][2:4], price, avg, max(cv - prev_v, 0)])
        prev_v = cv
    return {"date": date, "rows": out}


def kline(code, market, sym, days=120):
    """日K（前复权）：[日期, 开, 收, 高, 低, 量]。A股/港股用腾讯，美股用已有的历史数据。"""
    if sym and sym[:2] in ("sh", "sz", "bj", "hk"):
        t = _get("https://web.ifzq.gtimg.cn/appstock/app/fqkline/get?param=%s,day,,,%d,qfq" % (sym, days))
        try:
            d = json.loads(t)["data"][sym]
            arr = d.get("qfqday") or d.get("day") or []
            return [[r[0]] + [_f(x) for x in r[1:6]] for r in arr]
        except (ValueError, KeyError, TypeError):
            pass
    try:
        h = D.fetch_history(code, market, "1y")
        return [[r["date"], r["open"], r["close"], r["high"], r["low"], r["volume"]] for r in h["rows"][-days:]]
    except Exception:  # noqa: BLE001
        return []


def _fund(sym, typ):
    t = _get("https://proxy.finance.qq.com/cgi/cgi-bin/fundflow/hsfundtab?code=%s&type=%s&klineNeeded=0" % (sym, typ))
    try:
        return json.loads(t)["data"]
    except (ValueError, KeyError, TypeError):
        return {}


def stock_flow(sym):
    """个股资金流：当日合计、分钟走势（主力/散户/超大单/大单/中单/小单 累计净流入，元）、近 5 日、近 30 日。"""
    with ThreadPoolExecutor(4) as ex:
        today, trend, five, hist = ex.map(lambda t: _fund(sym, t), ("todayFundFlow", "todayFundTrend", "fiveDayFundFlow", "historyFundFlow"))
    tf = (today or {}).get("todayFundFlow") or {}
    yi = lambda x: round(_f(x, 0) / 1e8, 3)  # noqa: E731
    out = {"today": None, "trend": [], "five": [], "history": []}
    if tf:
        out["today"] = {k: yi(tf.get(k)) for k in ("mainNetIn", "mainIn", "mainOut", "retailIn", "retailOut")}
        out["today"]["retailNetIn"] = round(out["today"]["retailIn"] - out["today"]["retailOut"], 3)
    ml = ((trend or {}).get("todayFundTrend") or {}).get("minList") or []
    out["trend"] = [[m["time"][8:10] + ":" + m["time"][10:12], yi(m.get("MainNetInflow")), yi(m.get("RetailNetInflow")),
                     yi(m.get("SuperNetInflow")), yi(m.get("BigNetInflow")), yi(m.get("NormalNetInflow")), yi(m.get("SmallNetInflow"))]
                    for m in ml]
    if ml:   # 分单：用当日最后一分钟的累计值
        last = out["trend"][-1]
        out["orders"] = {"super": last[3], "big": last[4], "normal": last[5], "small": last[6]}
    fd = ((five or {}).get("fiveDayFundFlow") or {}).get("DayMainNetInList") or []
    out["five"] = [[x["date"], yi(x["mainNetIn"])] for x in fd]
    hl = ((hist or {}).get("historyFundFlow") or {}).get("oneDayKlineList") or []
    out["history"] = [[x["date"], yi(x["mainNetIn"]), _f(x.get("price"))] for x in hl[-30:]]
    return out


def indices():
    """大盘走势：四个指数的报价 + 分时。"""
    def one(it):
        sym, name = it
        q = quote(sym) or {}
        m = minute(sym)
        return {"sym": sym, "name": name, "price": q.get("price"), "chg": q.get("chg"), "chg_amt": q.get("chg_amt"),
                "amount": q.get("amount"), "prev_close": q.get("prev_close"), "minute": [[r[0], r[1]] for r in m["rows"]]}
    with ThreadPoolExecutor(4) as ex:
        return list(ex.map(one, INDEX))


def market_flow():
    """大盘资金流向：申万一级行业主力净流入合计（亿元），以及流入、流出前五的行业。"""
    from journal import review as R
    items, off = [], 0
    while True:
        t = _get("https://proxy.finance.qq.com/cgi/cgi-bin/rank/pt/getRank?board_type=hy&sort_type=price&direct=down&offset=%d&count=200" % off)
        try:
            d = json.loads(t)["data"]
        except (ValueError, KeyError, TypeError):
            break
        items += d["rank_list"]
        off += 200
        if off >= int(d.get("total", 0)) or not d["rank_list"]:
            break
    rows = [{"name": x["name"], "zdf": R._f(x.get("zdf"), 0), "flow": round(R._f(x.get("zljlr"), 0) / 1e4, 2),
             "flow5": round(R._f(x.get("zljlr_d5"), 0) / 1e4, 2)} for x in items]
    if not rows:
        return None
    rows.sort(key=lambda x: x["flow"], reverse=True)
    return {"main": round(sum(r["flow"] for r in rows), 2), "main5": round(sum(r["flow5"] for r in rows), 2),
            "top_in": rows[:5], "top_out": rows[::-1][:5], "count": len(rows)}


def live(code, market="A股"):
    """个股实时信息总入口。行情 15 秒缓存，大盘 30 秒，大盘资金 60 秒。"""
    sym = D.tencent_symbol(code, market)
    if not sym:
        raise ValueError("这个代码不支持实时行情")
    a = sym[:2] in ("sh", "sz", "bj")
    with ThreadPoolExecutor(6) as ex:
        fq = ex.submit(_cached, "q:" + sym, 10, lambda: quote(sym))
        fm = ex.submit(_cached, "m:" + sym, 15, lambda: minute(sym))
        fk = ex.submit(_cached, "k:" + sym, 300, lambda: kline(code, market, sym))
        ff = ex.submit(_cached, "f:" + sym, 30, lambda: stock_flow(sym)) if a else None
        fi = ex.submit(_cached, "idx", 30, indices)
        fmk = ex.submit(_cached, "mflow", 60, market_flow) if a else None
        q = fq.result()
        if not q:
            raise ValueError("没有取到 %s 的实时行情" % code)
        return {"code": code, "market": market, "sym": sym, "quote": q, "minute": fm.result(), "kline": fk.result(),
                "flow": ff.result() if ff else None, "indices": fi.result(), "market_flow": fmk.result() if fmk else None,
                "now": time.strftime("%H:%M:%S")}


if __name__ == "__main__":
    import sys
    r = live(sys.argv[1] if len(sys.argv) > 1 else "600519", sys.argv[2] if len(sys.argv) > 2 else "A股")
    q = r["quote"]
    print(q["name"], q["price"], q["chg"], "涨停", q["limit_up"], "跌停", q["limit_down"], "换手", q["turnover_rate"], "量比", q["vol_ratio"])
    print("分时", len(r["minute"]["rows"]), r["minute"]["rows"][:2], "日K", len(r["kline"]), r["kline"][-1:])
    f = r["flow"] or {}
    print("资金 today", f.get("today"), "分单", f.get("orders"), "趋势", len(f.get("trend", [])), "5日", f.get("five"))
    print("指数", [(i["name"], i["price"], i["chg"], len(i["minute"])) for i in r["indices"]])
    mf = r["market_flow"] or {}
    print("大盘资金", mf.get("main"), [x["name"] for x in mf.get("top_in", [])])
