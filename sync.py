# -*- coding: utf-8 -*-
"""电脑端与手机端实时同步。

所有打开的页面（电脑浏览器、Mac App 里的网页、手机）都连到 /api/sync/events（Server-Sent Events）：
· 后台每 2 秒检查一次状态（实盘盯盘、扫描、复盘、数据库、自选），有变化就推给所有页面；
· 任何一端做了操作（开始盯盘、扫描、生成复盘、收藏……），其他端马上收到一条“操作”提示。
数据仍然只在这台电脑上，手机只是远程查看和操作。"""
import json
import os
import queue
import threading
import time
import traceback

BASE = os.path.dirname(os.path.abspath(__file__))
_subs = set()
_lock = threading.Lock()
_seq = [0]
_state = {"value": None}
_recent = []          # 最近的操作（新打开的页面也能看到最近发生了什么）
# server.py 启动时填入（server.py 以 __main__ 运行，这里不能再 import server，否则会得到另一份状态）
HOOKS = {"scan_status": None, "review": None, "scan_out": None, "user_file": None}


def subscribe():
    q = queue.Queue(maxsize=300)
    with _lock:
        _subs.add(q)
    return q


def unsubscribe(q):
    with _lock:
        _subs.discard(q)


def clients():
    with _lock:
        return len(_subs)


def publish(kind, **data):
    with _lock:
        _seq[0] += 1
        ev = {"type": kind, "seq": _seq[0], "ts": time.strftime("%H:%M:%S"), **data}
        if kind == "action":
            _recent.append(ev)
            del _recent[:-20]
        subs = list(_subs)
    for q in subs:
        try:
            q.put_nowait(ev)
        except queue.Full:   # 页面卡住不读，丢掉这一条，不影响其他页面
            pass
    return ev


def recent():
    with _lock:
        return list(_recent)


# ---------------- 状态快照 ----------------

def _hit(s):
    return {k: s.get(k) for k in ("code", "name", "strategy_name", "time", "price", "score", "grade", "verdict", "stop")}


def compute():
    """当前状态（只放会变化、各端需要同步的东西；不含每秒都变的时钟，避免无意义推送）。"""
    H = HOOKS
    from monitor import service as M
    from journal import db
    out = {}
    lives = {}
    for mk, lv in M.LIVES.items():
        with lv.lock:
            sigs = list(lv.signals)
        hits = [s for s in sigs if s.get("grade") != "C"]
        lives[mk] = {"status": lv.status, "n": lv.n, "date": lv.date, "total": len(sigs), "hits": len(hits),
                     "notify": lv.notify, "last_hit": _hit(hits[-1]) if hits else None,
                     "log": lv.log[-1] if lv.log else ""}
    out["live"] = lives
    st = H["scan_status"]()
    out["scan"] = {"running": st["running"], "started": st["started"], "exit": st["exit"]}
    try:
        out["scan"]["generated"] = time.strftime("%Y-%m-%d %H:%M:%S", time.localtime(os.path.getmtime(H["scan_out"])))
    except OSError:
        out["scan"]["generated"] = None
    out["building"] = sorted("%s:%s" % k for k, j in M._jobs.items() if j.get("building"))
    rv = db.rows("SELECT date, kind, created FROM reviews ORDER BY date DESC LIMIT 1")
    out["review"] = {"running": H["review"]["running"], "latest": rv[0] if rv else None}
    out["db"] = {k: db.rows("SELECT COUNT(*) n FROM %s" % k)[0]["n"] for k in ("picks", "favorites", "reviews", "analyses")}
    try:
        out["user"] = os.path.getmtime(H["user_file"])
    except OSError:
        out["user"] = 0
    try:
        import remote
        out["remote"] = remote.brief()
    except Exception:  # noqa: BLE001
        out["remote"] = None
    return out


def current():
    if _state["value"] is None:
        try:
            _state["value"] = compute()
        except Exception:  # noqa: BLE001
            traceback.print_exc()
            return {}
    return _state["value"]


def watcher(interval=2.0):
    """后台线程：状态有变化就推送给所有页面。"""
    last = None
    while True:
        try:
            s = compute()
            key = json.dumps(s, sort_keys=True, ensure_ascii=False, default=str)
            if key != last:
                last = key
                _state["value"] = s
                publish("state", state=s)
        except Exception:  # noqa: BLE001
            traceback.print_exc()
        time.sleep(interval)


def start_watcher():
    threading.Thread(target=watcher, daemon=True, name="sync-watcher").start()
