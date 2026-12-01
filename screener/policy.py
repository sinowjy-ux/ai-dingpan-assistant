# -*- coding: utf-8 -*-
"""政策层：政策方向清单（policy_themes.json，人工整理，写明出处）+ 板块走强确认（腾讯行业 / 概念板块）。

判定（只看最新交易日，用于筛选和展示，不改评分）：
  属于政策方向：股票是清单里任一板块的成分股（成分超过 500 只的泛概念板块不算）
  板块走强：该板块近 20 日涨幅 > 大盘基准（31 个申万一级行业近 20 日涨幅的中位数），且近 5 日主力净流入 > 0
  等级：政策·走强 = 至少一个所属政策板块走强；政策 = 属于政策方向但所属板块都没走强；不属于清单 = 无
回测：清单和概念成分都只有“今天”的版本，回测过去有后见之明，所以清单本身不回测；
      “板块走强”这一部分用本地日K按申万行业近似回测（backtest.py policy / work/strong_research.py）。
用法：python3 policy.py          更新板块数据并打印概况
      python3 policy.py 600519   查单只股票
"""
import json
import os
import sys
import time
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
THEMES = os.path.join(HERE, "policy_themes.json")
CACHE = os.path.join(HERE, "cache", "policy_latest.json")
RANK = "https://proxy.finance.qq.com/cgi/cgi-bin/rank/pt/getRank?board_type=%s&sort_type=price&direct=down&offset=%d&count=200"
MAX_N = 500   # 成分股超过这个数的泛概念板块（几乎什么股票都沾边）不算
MEMB = "https://proxy.finance.qq.com/cgi/cgi-bin/rank/hs/getBoardRankList?_appver=11.17.0&board_code=%s&sort_type=price&direct=down&offset=%d&count=200"


def _get(url):
    import strength
    return strength._get(url)


def _f(x):
    try:
        return float(x)
    except (TypeError, ValueError):
        return None


def load_themes():
    return json.load(open(THEMES, encoding="utf-8"))


def _boards(kind):
    out, off = [], 0
    while True:
        d = _get(RANK % (kind, off))["data"]
        out += d["rank_list"]
        off += 200
        if off >= int(d.get("total", 0)) or not d["rank_list"]:
            return out


def _members(code):
    out, off = [], 0
    while True:
        d = _get(MEMB % (code, off))["data"]
        out += [x["code"][2:] for x in d["rank_list"] if x.get("code", "")[:2] in ("sh", "sz")]
        off += 200
        if off >= int(d.get("total", 0)) or not d["rank_list"]:
            return out


def update(log=print):
    """拉取清单里各板块的近 20 日涨幅、近 5 日主力净流入和成分股，写入 cache/policy_latest.json。失败时沿用本地缓存。"""
    try:
        th = load_themes()
        hy, gn = _boards("hy"), _boards("gn")
        r20s = sorted(v for v in (_f(x.get("zdf_d20")) for x in hy) if v is not None)
        if len(r20s) < 20:
            raise ValueError("行业板块只有 %d 个" % len(r20s))
        bench = r20s[len(r20s) // 2]
        idx = {x["name"]: x for x in hy + gn}
        want = sorted({b for t in th["themes"] for b in t["boards"]})
        miss = [b for b in want if b not in idx]
        if miss:
            log("政策清单里这些板块在腾讯行情里找不到，已跳过：%s" % "、".join(miss))
        want = [b for b in want if b in idx]
        with ThreadPoolExecutor(6) as ex:
            mem = dict(zip(want, ex.map(lambda b: _members(idx[b]["code"]), want)))
        wide = [b for b in want if len(mem[b]) > MAX_N]
        if wide:
            log("这些板块成分股超过 %d 只，太宽泛，已跳过：%s" % (MAX_N, "、".join(wide)))
        boards = {}
        for b in [b for b in want if b not in wide]:
            x = idx[b]
            r20, f5 = _f(x.get("zdf_d20")), _f(x.get("zljlr_d5"))
            boards[b] = {"r20": r20, "f5": round(f5 / 1e4, 2) if f5 is not None else None,
                         "n": len(mem[b]), "strong": bool(r20 is not None and f5 is not None and r20 > bench and f5 > 0)}
        db = {"time": time.strftime("%Y-%m-%d %H:%M", time.gmtime(time.time() + 8 * 3600)), "bench_r20": bench,
              "boards": boards, "members": {b: mem[b] for b in boards}}
        tmp = CACHE + ".tmp"
        json.dump(db, open(tmp, "w", encoding="utf-8"), ensure_ascii=False)
        os.replace(tmp, CACHE)
        return db
    except Exception as e:  # noqa: BLE001
        log("政策板块数据更新失败：%s（沿用本地缓存）" % e)
        return load()


def load():
    try:
        return json.load(open(CACHE, encoding="utf-8"))
    except Exception:  # noqa: BLE001
        return {"time": "", "bench_r20": None, "boards": {}, "members": {}}


class Book:
    """code → 政策判定。"""

    def __init__(self, db=None, themes=None):
        self.db = db if db is not None else load()
        self.themes = (themes or load_themes())["themes"]
        self.by = {}
        for b, codes in self.db.get("members", {}).items():
            for c in codes:
                self.by.setdefault(c, set()).add(b)

    def grade(self, code):
        """返回 {"grade": "政策·走强"/"政策", "themes": [...], "why": [...]}；不属于清单返回 None"""
        mine = self.by.get(code)
        if not mine:
            return None
        bd, bench = self.db["boards"], self.db.get("bench_r20")
        themes, why, any_strong = [], [], False
        for t in self.themes:
            hit = [b for b in t["boards"] if b in mine and b in bd]
            if not hit:
                continue
            st = [b for b in hit if bd[b]["strong"]]
            any_strong |= bool(st)
            themes.append({"name": t["name"], "strong": bool(st), "boards": hit})
            parts = ["%s（20 日 %+.1f%%，5 日主力 %+.2f 亿%s）" % (b, bd[b]["r20"] or 0, bd[b]["f5"] or 0, "，走强" if bd[b]["strong"] else "")
                     for b in hit]
            why.append("%s：%s ｜ 出处：%s" % (t["name"], "；".join(parts), "、".join(t["source"])))
        if not themes:
            return None
        if bench is not None:
            why.append("板块走强 = 近 20 日涨幅高于大盘基准 %+.1f%%（申万一级行业中位数）且近 5 日主力净流入为正" % bench)
        return {"grade": "政策·走强" if any_strong else "政策", "themes": [t["name"] for t in themes],
                "strong_themes": [t["name"] for t in themes if t["strong"]], "why": why}


if __name__ == "__main__":
    if len(sys.argv) > 1:
        g = Book().grade(sys.argv[1])
        print(json.dumps(g, ensure_ascii=False, indent=1) if g else "不属于政策方向清单")
    else:
        db = update()
        bk = Book(db)
        gs = {}
        for c in bk.by:
            g = bk.grade(c)
            if g:
                gs[g["grade"]] = gs.get(g["grade"], 0) + 1
        st = [b for b, v in db["boards"].items() if v["strong"]]
        print("政策板块 %s：%d 个板块，其中走强 %d 个（%s）；大盘基准 20 日 %+.1f%%；股票 %s"
              % (db["time"], len(db["boards"]), len(st), "、".join(st), db["bench_r20"] or 0, gs))
