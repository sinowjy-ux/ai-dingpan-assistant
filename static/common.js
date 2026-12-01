// 各页面共用：导航、界面颜色、首次使用免责声明、收藏、退出程序、提示条
{ const q = new URLSearchParams(location.search).get("theme");    // 链接里带 ?theme=light/dark/system 时直接切换
  if (["dark", "light", "system"].includes(q)) localStorage.setItem("aidp_theme", q); }
document.documentElement.dataset.theme = localStorage.getItem("aidp_theme") || "dark";
const NAV = [["/dashboard.html", "统计"], ["/review.html", "每日复盘"], ["/monitor.html", "AI 盯盘"],
             ["/screener.html", "主力选股"], ["/", "个股研判"]];
const APP_NAME = "AI 盯盘助手";

async function api(p, opt) {
  const r = await fetch(p, opt);
  const j = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(j.error || ("HTTP " + r.status));
  return j;
}
const post = (p, body) => api(p, {method: "POST", headers: {"Content-Type": "application/json"}, body: JSON.stringify(body || {})});
const esc = s => String(s == null ? "" : s).replace(/[&<>"']/g, c => ({"&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;"}[c]));
const sgn = (x, d = 2) => x == null || isNaN(x) ? "—" : (x > 0 ? "+" : "") + Number(x).toFixed(d) + "%";
const cls = x => x > 0 ? "pos" : x < 0 ? "neg" : "dim";
const yi = x => x == null ? "—" : Math.abs(x) >= 10000 ? (x / 10000).toFixed(2) + " 万亿" : x.toFixed(1) + " 亿";

function toast(t) {
  let el = document.getElementById("toast");
  if (!el) { el = document.createElement("div"); el.id = "toast"; el.className = "toast"; document.body.appendChild(el); }
  el.textContent = t; el.hidden = false;
  clearTimeout(el._t); el._t = setTimeout(() => el.hidden = true, 2600);
}

function renderNav() {
  const nav = document.querySelector("nav.top");
  if (!nav) return;
  const here = location.pathname === "/index.html" ? "/" : location.pathname;
  nav.innerHTML = `<span class="brand">${APP_NAME}<small id="app-ver" style="font-weight:600;font-size:10.5px"></small></span>` +
    `<span class="seg">` + NAV.map(([h, t]) => `<a href="${h}" class="${h === here ? "on" : ""}">${t}</a>`).join("") + `</span>` +
    `<span class="sp"></span><button class="quit" id="mob-btn" title="在同一 Wi-Fi 下用手机、iPad 浏览器查看行情、复盘、选股和收藏" style="color:var(--ink)">📱 手机访问</button>` +
    `<select class="theme" id="theme-sel" title="界面颜色"><option value="dark">◐ 深色</option><option value="light">◑ 浅色</option><option value="system">◒ 跟随系统</option></select>` +
    `<button class="quit" id="quit-btn" title="关闭后台程序（Windows 版关闭窗口后请点这里）">退出程序</button>`;
  const ts = document.getElementById("theme-sel");
  ts.value = localStorage.getItem("aidp_theme") || "dark";
  ts.onchange = () => { localStorage.setItem("aidp_theme", ts.value); document.documentElement.dataset.theme = ts.value; window.dispatchEvent(new Event("resize")); };
  api("/api/version").then(v => { const e = document.getElementById("app-ver"); if (e) e.textContent = "v" + v.version + " " + v.channel; }).catch(() => {});
  document.getElementById("mob-btn").onclick = mobilePanel;
  document.getElementById("quit-btn").onclick = async () => {
    if (!confirm("退出后台程序？正在进行的盯盘和扫描会停止。")) return;
    try { await post("/api/shutdown"); } catch (e) { /* 已退出 */ }
    document.body.innerHTML = `<div class="empty" style="padding:80px">${APP_NAME} 已退出，可以关闭这个窗口。</div>`;
  };
}

// 手机访问（与 Mac App 的“手机访问”一致）：开关局域网手机网页版，显示地址和二维码；可选 Tailscale 外网地址。手机只读，带访问码
async function mobilePanel() {
  if (!window.QR) await new Promise((ok, no) => { const sc = document.createElement("script"); sc.src = "/qr.js"; sc.onload = ok; sc.onerror = no; document.head.appendChild(sc); });
  let box = document.getElementById("mob-pop");
  if (box) { box.remove(); return; }
  box = document.createElement("div"); box.id = "mob-pop";
  box.style.cssText = "position:fixed;top:52px;right:16px;z-index:150;width:470px;max-width:calc(100vw - 24px);max-height:calc(100vh - 70px);overflow:auto;background:var(--panel);border:1px solid var(--line);border-radius:12px;padding:16px 18px;box-shadow:0 16px 50px rgba(0,0,0,.35);font-size:12.5px;color:var(--ink)";
  document.body.appendChild(box);
  const qrImg = (u, px) => { try { return `<div style="background:#fff;padding:6px;border-radius:8px;line-height:0;flex:none">${QR.svg(u, px)}</div>`; } catch (e) { return ""; } };
  const copy = (b, t) => { navigator.clipboard.writeText(t).then(() => { b.textContent = "已复制"; }).catch(() => prompt("复制这个地址：", t)); };
  const draw = (m, err) => {
    box.innerHTML = `<div style="display:flex;align-items:center;gap:10px"><label style="display:flex;align-items:center;gap:8px;cursor:pointer"><input type="checkbox" id="mob-on" ${m.on ? "checked" : ""}>
        <b style="font-size:16px">手机访问</b></label><span style="color:${m.on ? "var(--good)" : "var(--faint)"}">${m.on ? "已开启" : "已关闭"}</span>
        <span style="flex:1"></span><button class="btn" id="mob-x" style="padding:2px 10px">关闭</button></div>
      <p class="dim" style="margin:8px 0 10px">手机和这台电脑连同一个 Wi-Fi，用手机相机扫下面的二维码，或在手机浏览器输入地址。手机上只能查看，不能修改数据；电脑睡眠或程序退出后手机就打不开了。Windows 第一次开启时如果弹出防火墙提示，请选“允许”（专用网络）。</p>
      ${err ? `<div style="color:var(--bad)">${esc(err)}</div>` : ""}
      ${m.on && m.url ? `<div style="display:flex;gap:14px;align-items:flex-start">${qrImg(m.url, 4)}<div style="min-width:0">
          <div class="dim" style="font-size:11px">地址</div><div class="num" style="word-break:break-all;margin:2px 0 6px">${esc(m.url)}</div>
          <button class="btn" data-copy="${esc(m.url)}">复制地址</button>
          <p class="dim" style="font-size:11px;margin:8px 0 0">访问码 ${esc(m.token)} 已包含在地址里。手机浏览器里可“添加到主屏幕”，当作 App 使用；iPad 扫同一个二维码会自动打开 iPad 版。</p>
          ${m.lan ? "" : `<p style="color:var(--bad);font-size:11px">没有检测到局域网地址，请确认电脑已连上 Wi-Fi。</p>`}</div></div>
        ${m.pad_url ? `<div style="margin-top:8px;display:flex;gap:8px;align-items:center"><b class="dim" style="font-size:11px">iPad 版</b><span class="num" style="overflow:hidden;text-overflow:ellipsis;white-space:nowrap;flex:1">${esc(m.pad_url)}</span><button class="btn" data-copy="${esc(m.pad_url)}" style="padding:2px 10px">复制</button></div>` : ""}
        <hr style="border:0;border-top:1px solid var(--line);margin:12px 0"><b>离家使用（安卓手机、折叠屏也可以）</b>
        ${m.ts_url ? `<div style="display:flex;gap:14px;align-items:flex-start;margin-top:8px">${qrImg(m.ts_url, 3)}<div style="min-width:0">
            <div class="dim" style="font-size:11px">外网地址（Tailscale）</div><div class="num" style="word-break:break-all;margin:2px 0 6px">${esc(m.ts_url)}</div>
            <button class="btn" data-copy="${esc(m.ts_url)}">复制外网地址</button>
            <p class="dim" style="font-size:11px;margin:8px 0 0">手机装 Tailscale 并登录和电脑同一个账号、打开连接开关后，用手机流量或任何 Wi-Fi 都能打开这个地址。只有你自己账号里的设备能访问，不对公网开放。</p></div></div>`
          : `<p class="dim" style="font-size:11px;margin:6px 0 0">想在外面用手机流量访问：电脑和手机都装免费的 Tailscale，登录同一个账号并打开连接，这里会出现外网地址和二维码。</p>`}`
        : `<div class="dim">已关闭。勾选左上角开关后会显示二维码。</div>`}`;
    box.querySelector("#mob-x").onclick = () => box.remove();
    box.querySelectorAll("[data-copy]").forEach(b => b.onclick = () => copy(b, b.dataset.copy));
    box.querySelector("#mob-on").onchange = async e => {
      e.target.disabled = true;
      try { draw(await post("/api/mobile", {on: e.target.checked ? 1 : 0})); } catch (er) { draw(m, er.message); }
    };
  };
  box.innerHTML = `<div class="dim">正在读取…</div>`;
  try { draw(await api("/api/mobile")); } catch (e) { box.innerHTML = `<div style="color:var(--bad)">${esc(e.message)}</div>`; }
}

function disclaimer() {
  if (localStorage.getItem("aidp_disclaimer_v1")) return;
  const m = document.createElement("div");
  m.className = "modal";
  m.innerHTML = `<div class="box"><h3>使用前请阅读</h3><ol>
    <li>本软件是个人编写的<b>学习与研究工具</b>，所有选股、盯盘信号都是规则的机械输出，<b>不构成任何投资建议</b>，不推荐任何具体股票。</li>
    <li>回测和实盘统计只反映历史，不代表未来收益。股市有风险，投资决策和盈亏由使用者自行负责。</li>
    <li>行情数据来自腾讯、新浪、东方财富、Yahoo、Nasdaq 等公开接口，可能延迟、缺失或出错，仅供个人学习使用，请勿用于商业用途或二次分发数据。</li>
    <li>软件免费、开源，作者不收费、不带单、不提供荐股服务。任何以本软件名义收费的行为都与作者无关。</li>
    <li>所有数据只保存在你自己的电脑上，不上传任何服务器。</li></ol>
    <div style="text-align:right;margin-top:12px"><button class="btn" id="dis-ok">我已了解，继续使用</button></div></div>`;
  document.body.appendChild(m);
  document.getElementById("dis-ok").onclick = () => { localStorage.setItem("aidp_disclaimer_v1", "1"); m.remove(); };
  document.getElementById("dis-ok").focus();
}

// 收藏：source|market|date|code|method（source：screener 选股 / monitor 盯盘 / stock 个股研判）
const FAV = {
  keys: new Set(),
  key: (s, m, d, c, me) => [s, m, d, c, me].join("|"),
  async load() {
    try {
      const r = await api("/api/db/favorites");
      this.keys = new Set(r.favorites.map(f => this.key(f.source, f.market, f.date, f.code, f.method)));
    } catch (e) { /* 忽略 */ }
  },
  btn(it) {
    const k = this.key(it.source, it.market, it.date, it.code, it.method);
    const on = this.keys.has(k);
    return `<button class="star ${on ? "on" : ""}" data-fav='${esc(JSON.stringify(it))}' title="${on ? "取消收藏" : "收藏（存进数据库）"}">${on ? "★" : "☆"}</button>`;
  },
  async toggle(btn) {
    const it = JSON.parse(btn.dataset.fav);
    const k = this.key(it.source, it.market, it.date, it.code, it.method);
    const on = !this.keys.has(k);
    await post("/api/db/favorite", {item: it, on: on ? 1 : 0});
    on ? this.keys.add(k) : this.keys.delete(k);
    btn.classList.toggle("on", on); btn.textContent = on ? "★" : "☆";
    toast(on ? "★ 已收藏 " + it.name : "已取消收藏 " + it.name);
  },
};
document.addEventListener("click", e => {
  const b = e.target.closest("button.star[data-fav]");
  if (b) { e.stopPropagation(); FAV.toggle(b).catch(err => toast("收藏失败：" + err.message)); }
}, true);

function bjNow(fmt) {
  const d = new Date(Date.now() + (new Date().getTimezoneOffset() + 480) * 60000);
  const p = n => String(n).padStart(2, "0");
  return fmt === "time" ? `${p(d.getHours())}:${p(d.getMinutes())}:${p(d.getSeconds())}`
    : `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}`;
}

document.addEventListener("DOMContentLoaded", () => { renderNav(); disclaimer(); });
