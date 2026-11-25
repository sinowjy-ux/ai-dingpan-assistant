# -*- coding: utf-8 -*-
"""手机控制：在局域网里开一个需要配对的端口，让同一 Wi-Fi 下的手机查看和操作这台电脑上的 AI 盯盘助手。

· 默认关闭。在电脑上打开“手机控制”页面开启后才监听局域网（端口 8780，可用环境变量 AIDP_REMOTE_PORT 修改）。
· 手机必须先配对：扫电脑上显示的二维码，或在手机上输入配对码。配对后手机得到一个设备凭证（Cookie），
  之后打开就自动连上、自动同步。电脑上可以随时移除某台设备，或者“重置配对码”让所有手机都失效。
· 手机端不能退出程序、不能删除数据、不能修改手机控制的设置。
· 数据不经过任何外部服务器：手机直接连这台电脑。"""
import hashlib
import hmac
import json
import os
import secrets
import socket
import threading
import time
from http.cookies import SimpleCookie
from http.server import ThreadingHTTPServer

BASE = os.path.dirname(os.path.abspath(__file__))
CONF = os.path.join(BASE, "data", "remote.json")
DEFAULT_PORT = int(os.environ.get("AIDP_REMOTE_PORT", 8780))
COOKIE = "aidp_dev"
ALPHABET = "23456789ABCDEFGHJKMNPQRSTUVWXYZ"     # 去掉容易看错的 0/O、1/I/L
MAX_DEVICES = 20

_lock = threading.RLock()
_conf = {}
_srv = {"server": None, "thread": None, "port": None, "error": None}
_online = {}           # 设备 id 的哈希 → 正在连接的同步通道数
_fails = {"n": 0, "t": 0.0}


def _new_code():
    return "".join(secrets.choice(ALPHABET) for _ in range(10))


def _hash(v):
    return hashlib.sha256(v.encode("utf-8")).hexdigest()


def _load():
    with _lock:
        if _conf:
            return _conf
        try:
            with open(CONF, encoding="utf-8") as f:
                d = json.load(f)
        except (OSError, ValueError):
            d = {}
        d.setdefault("enabled", False)
        d.setdefault("code", _new_code())
        d.setdefault("port", DEFAULT_PORT)
        d.setdefault("devices", {})
        _conf.update(d)
        if not os.path.exists(CONF):
            _save()
        return _conf


def _save():
    with _lock:
        os.makedirs(os.path.dirname(CONF), exist_ok=True)
        tmp = CONF + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(_conf, f, ensure_ascii=False, indent=1)
        os.replace(tmp, CONF)
        try:
            os.chmod(CONF, 0o600)
        except OSError:
            pass


# ---------------- 网络地址 ----------------

def lan_ips():
    """这台电脑在局域网里的 IP（第一个是默认出口网卡的）。"""
    ips = []
    try:   # UDP connect 不会真的发包，只是让系统选出默认网卡
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("10.255.255.255", 1))
        ips.append(s.getsockname()[0])
        s.close()
    except OSError:
        pass
    try:
        for info in socket.getaddrinfo(socket.gethostname(), None, socket.AF_INET):
            ips.append(info[4][0])
    except OSError:
        pass
    out = []
    for ip in ips:
        if ip and not ip.startswith("127.") and not ip.startswith("169.254.") and ip not in out:
            out.append(ip)
    return out


def hostname_local():
    h = socket.gethostname().split(".")[0]
    return (h + ".local") if h and all(c.isalnum() or c == "-" for c in h) else None


def urls():
    port = _srv["port"] or _load()["port"]
    out = ["http://%s:%d/" % (ip, port) for ip in lan_ips()]
    h = hostname_local()
    if h:
        out.append("http://%s:%d/" % (h, port))
    return out


# ---------------- 服务启停 ----------------

def running():
    return _srv["server"] is not None


def start(handler_cls):
    """在局域网端口上启动（端口被占用时依次尝试后面 5 个）。"""
    with _lock:
        if running():
            return True
        base = _load()["port"]
        err = None
        for port in range(base, base + 6):
            try:
                srv = ThreadingHTTPServer(("0.0.0.0", port), handler_cls)
            except OSError as e:
                err = e
                continue
            srv.daemon_threads = True
            t = threading.Thread(target=srv.serve_forever, daemon=True, name="remote-http")
            t.start()
            _srv.update(server=srv, thread=t, port=port, error=None)
            print("手机控制已开启：%s" % "  ".join(urls()), flush=True)
            return True
        _srv["error"] = "端口 %d–%d 都被占用：%s" % (base, base + 5, err)
        return False


def stop():
    with _lock:
        srv = _srv["server"]
        _srv.update(server=None, thread=None, port=None)
    if srv:
        threading.Thread(target=lambda: (srv.shutdown(), srv.server_close()), daemon=True).start()


def set_enabled(on, handler_cls):
    with _lock:
        _load()["enabled"] = bool(on)
        _save()
    if on:
        return start(handler_cls)
    stop()
    return True


def autostart(handler_cls):
    if _load()["enabled"]:
        start(handler_cls)


# ---------------- 配对与设备 ----------------

def _device_name(ua):
    ua = ua or ""
    for k, v in (("iPhone", "iPhone"), ("iPad", "iPad"), ("HarmonyOS", "鸿蒙手机"), ("Android", "安卓手机"),
                 ("Macintosh", "Mac"), ("Windows", "Windows 电脑")):
        if k in ua:
            return v
    return "未知设备"


def pair(code, ip, ua):
    """手机输入/扫码得到的配对码正确时，返回新设备凭证（写进手机 Cookie）；否则返回 None。"""
    c = _load()
    given = (code or "").upper().replace("-", "").replace(" ", "")
    if not given or not hmac.compare_digest(given, c["code"]):
        _fails["n"] += 1
        _fails["t"] = time.time()
        time.sleep(min(3.0, 0.5 * _fails["n"]))     # 连续输错越来越慢，防止在局域网里乱猜
        return None
    _fails["n"] = 0
    token = secrets.token_urlsafe(24)
    now = time.strftime("%Y-%m-%d %H:%M")
    with _lock:
        devs = c["devices"]
        devs[_hash(token)] = {"id": secrets.token_hex(4), "name": _device_name(ua), "ua": (ua or "")[:200],
                              "ip": ip, "paired": now, "last": now}
        if len(devs) > MAX_DEVICES:   # 太多时去掉最久没用的
            for k in sorted(devs, key=lambda k: devs[k]["last"])[:len(devs) - MAX_DEVICES]:
                devs.pop(k)
        _save()
    return token


def device_from(headers):
    """从请求 Cookie 找到已配对的设备；返回 (哈希, 设备信息) 或 (None, None)。"""
    raw = headers.get("Cookie")
    if not raw:
        return None, None
    try:
        ck = SimpleCookie(raw)
    except Exception:  # noqa: BLE001
        return None, None
    m = ck.get(COOKIE)
    if not m or not m.value:
        return None, None
    h = _hash(m.value)
    d = _load()["devices"].get(h)
    return (h, d) if d else (None, None)


def touch(h, ip):
    with _lock:
        d = _load()["devices"].get(h)
        if not d:
            return
        now = time.strftime("%Y-%m-%d %H:%M")
        changed = d.get("last") != now or d.get("ip") != ip
        d["last"], d["ip"] = now, ip
        if changed:     # 最多每分钟写一次
            _save()


def connected(h, delta):
    with _lock:
        _online[h] = max(0, _online.get(h, 0) + delta)
        if not _online[h]:
            _online.pop(h, None)


def valid(h):
    return h in _load()["devices"]


def forget(dev_id):
    with _lock:
        devs = _load()["devices"]
        for k in [k for k, d in devs.items() if d["id"] == dev_id]:
            devs.pop(k)
        _save()


def reset_code():
    """换新配对码，同时让所有已配对的手机失效。"""
    with _lock:
        c = _load()
        c["code"] = _new_code()
        c["devices"] = {}
        _save()
    return c["code"]


def fmt_code(code):
    return code[:5] + "-" + code[5:]


# ---------------- 状态 ----------------

def status(include_secret=True):
    c = _load()
    us = urls()
    devs = [{**{k: v for k, v in d.items() if k != "ua"}, "online": _online.get(h, 0) > 0}
            for h, d in sorted(c["devices"].items(), key=lambda x: x[1]["last"], reverse=True)]
    out = {"enabled": c["enabled"], "running": running(), "port": _srv["port"] or c["port"], "error": _srv["error"],
           "urls": us, "devices": devs, "online": sum(1 for d in devs if d["online"])}
    if include_secret:
        out["code"] = fmt_code(c["code"])
        out["pair_urls"] = [u + "?k=" + c["code"] for u in us]
    return out


def brief():
    """给同步状态用的摘要（不含配对码）。"""
    c = _load()
    return {"enabled": c["enabled"], "running": running(), "devices": len(c["devices"]),
            "online": sum(1 for h in c["devices"] if _online.get(h, 0) > 0)}
