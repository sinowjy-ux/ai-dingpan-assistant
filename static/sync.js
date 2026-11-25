// 电脑 ⇄ 手机 实时同步（所有页面共用，放在其他脚本之前加载）
// 每个页面连 /api/sync/events：后台状态有变化（盯盘、扫描、复盘、收藏、自选…）立刻推过来；
// 另一端做了操作会弹一条提示。页面用 SYNC.watch(取值函数, 回调) 订阅自己关心的那部分状态。
// 每个打开的页面一个编号：同步推送时用来认出“这是我自己刚做的操作”，不再重复提示
const CLIENT_ID = Math.random().toString(36).slice(2, 10);
const IS_LOCAL = ["127.0.0.1", "localhost", "::1", "[::1]"].includes(location.hostname);   // 电脑本机打开（不是手机）
const EMBED = new URLSearchParams(location.search).has("embed") || sessionStorage.getItem("aidp_embed") === "1";  // Mac App 里嵌入的页面

// 所有发往本程序 /api/ 的请求都带上页面编号
(function () {
  const raw = window.fetch.bind(window);
  window.fetch = (input, init) => {
    if (typeof input === "string" && input.startsWith("/api/")) {
      init = {...(init || {})};
      const h = new Headers(init.headers || {});
      h.set("X-AIDP-Client", CLIENT_ID);
      init.headers = h;
    }
    return raw(input, init);
  };
})();

function syncToast(t) {
  if (typeof window.toast === "function") return window.toast(t);
  let el = document.getElementById("sync-toast");
  if (!el) {
    el = document.createElement("div"); el.id = "sync-toast";
    el.style.cssText = "position:fixed;left:50%;bottom:28px;transform:translateX(-50%);background:var(--panel2,#141B24);border:1px solid var(--gold,#F5C451);" +
      "color:var(--ink,#E6EDF3);border-radius:99px;padding:8px 18px;font-weight:600;box-shadow:0 6px 20px rgba(0,0,0,.25);z-index:200;max-width:90vw";
    document.body.appendChild(el);
  }
  el.textContent = t; el.hidden = false;
  clearTimeout(el._t); el._t = setTimeout(() => el.hidden = true, 3000);
}

const SYNC = {
  state: null, es: null, online: false, fns: [], watchers: [], recent: [], quiet: false, _hideT: null, _retryT: null,
  on(fn) { this.fns.push(fn); },
  /** sel(state) 的结果变化时调用 cb(新值, 旧值)；now=true 时拿到第一份状态也调用一次 */
  watch(sel, cb, now) {
    const w = {sel, cb, now, last: undefined, seen: false};
    this.watchers.push(w);
    if (this.state) this._run(w);
  },
  _run(w) {
    let v; try { v = w.sel(this.state); } catch (e) { v = undefined; }
    const k = JSON.stringify(v === undefined ? null : v);
    if (w.seen && k === w.last) return;
    const first = !w.seen, old = w.lastV;
    w.seen = true; w.last = k; w.lastV = v;
    if (!first || w.now) { try { w.cb(v, old); } catch (e) { console.error(e); } }
  },
  _status(on) {
    if (this.online === on) return;
    this.online = on;
    this.fns.forEach(f => { try { f({type: "conn", online: on}); } catch (e) { console.error(e); } });
  },
  connect() {
    if (this.es || !window.EventSource) return;
    clearTimeout(this._retryT);
    const es = this.es = new EventSource("/api/sync/events?cid=" + CLIENT_ID);
    es.onopen = () => this._status(true);
    es.onmessage = e => { let ev; try { ev = JSON.parse(e.data); } catch (x) { return; } this._status(true); this.handle(ev); };
    es.onerror = () => {
      this._status(false);
      if (es.readyState === 2) { this.es = null; this._retryT = setTimeout(() => this.connect(), 5000); }  // 浏览器放弃重连时自己再试
    };
  },
  close() { if (this.es) { this.es.close(); this.es = null; } this._status(false); },
  handle(ev) {
    if (ev.type === "hello" || ev.type === "state") {
      this.state = ev.state || {};
      if (ev.recent) this.recent = ev.recent;
      this.watchers.forEach(w => this._run(w));
    } else if (ev.type === "action") {
      this.recent = this.recent.concat([ev]).slice(-20);
      if (ev.cid !== CLIENT_ID && !this.quiet) syncToast(ev.who + "：" + ev.text);
    } else if (ev.type === "open" && ev.cid !== CLIENT_ID) {
      openOnDesktop(ev);
    }
    this.fns.forEach(f => { try { f(ev); } catch (e) { console.error(e); } });
  },
};
// 页面在后台超过 1 分钟就先断开（浏览器对同一地址的连接数有限），回到前台立刻重连并拿最新状态
document.addEventListener("visibilitychange", () => {
  clearTimeout(SYNC._hideT);
  if (document.hidden) SYNC._hideT = setTimeout(() => SYNC.close(), 60000);
  else { SYNC.connect(); markFocus(); }
});
// 手机上点“在电脑上打开”：只让电脑上最近用过的那个页面跳转（开了多个标签页时不会全都跳）
function markFocus() { if (IS_LOCAL && !EMBED) try { localStorage.setItem("aidp_focus", CLIENT_ID); } catch (e) { /* 忽略 */ } }
window.addEventListener("focus", markFocus);
function openOnDesktop(ev) {
  if (!IS_LOCAL || EMBED) return;
  let mine = true; try { mine = (localStorage.getItem("aidp_focus") || CLIENT_ID) === CLIENT_ID; } catch (e) { /* 忽略 */ }
  if (!mine) return;
  syncToast("📱 手机请求打开：" + ev.label);
  setTimeout(() => { location.href = ev.path; }, 600);
}


document.addEventListener("DOMContentLoaded", () => { markFocus(); if (!window.NO_SYNC) SYNC.connect(); });
