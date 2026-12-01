// 个股信息卡：上半部 K 线区（分时 / 5日 / 10日 / 日K / 周K / 月K / 年K，可缩放平移，成交量与 MACD 同步）| 筹码峰 | 行情 + 筹码分布 + 五档；
// 入选以来涨跌；下半部 近 7 个交易日表。
// 用法：StockCard.open({code, market, name, date, price, time, method})            —— 弹窗（可拖动、拖角缩放、放大/缩小/全屏）
//       StockCard.mount(el, {code, market, name, compact: true})                   —— 嵌进页面（个股研判页用，不含入选条和 7 日表）
const StockCard = (() => {
  const MA_C = {5: "var(--ink)", 10: "#F5C451", 20: "#F472B6", 30: "#3CC48A", 60: "#60A5FA"};
  const PERIODS = [["min", "分时"], ["5d", "5日"], ["10d", "10日"], ["day", "日K"], ["week", "周K"], ["month", "月K"], ["year", "年K"]];
  const WD = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"];
  let pop = null, timer = null;
  // 自带小工具：研判页没有加载 common.js
  const E = s => String(s == null ? "" : s).replace(/[&<>"']/g, c => ({"&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;"}[c]));
  const J = async u => { const r = await fetch(u); const d = await r.json().catch(() => ({})); if (!r.ok) throw new Error(d.error || ("HTTP " + r.status)); return d; };
  const css = `
.sc-mask{position:fixed;inset:0;background:rgba(0,0,0,.55);z-index:200}
.sc-box{position:fixed;left:50%;top:50%;transform:translate(-50%,-50%);width:min(1320px,96vw);height:min(880px,94vh);min-width:860px;min-height:560px;max-width:100vw;max-height:100vh;
  resize:both;background:var(--panel);border:1px solid var(--line);border-radius:14px;display:flex;flex-direction:column;overflow:hidden;color:var(--ink);box-shadow:0 18px 60px rgba(0,0,0,.35)}
.sc-box.full{left:0 !important;top:0 !important;transform:none !important;width:100vw !important;height:100vh !important;border-radius:0;resize:none}
.sc-embed{display:flex;flex-direction:column;height:560px;border:1px solid var(--line);border-radius:12px;overflow:hidden;background:var(--panel)}
.sc-hd{display:flex;align-items:center;gap:14px;padding:9px 12px 9px 16px;border-bottom:1px solid var(--line);user-select:none}
.sc-box .sc-hd{cursor:move}
.sc-hd h3{margin:0;font-size:19px;white-space:nowrap}.sc-hd .px{font:700 22px var(--f-num)}
.sc-hd .wb{margin-left:auto;display:flex;gap:4px}
.sc-hd .wb button{width:28px;height:26px;border-radius:6px;border:1px solid var(--line);background:var(--panel2);color:var(--ink2);cursor:pointer;font-size:14px;line-height:1;padding:0}
.sc-hd .wb button:hover{color:var(--ink);border-color:var(--accent)}
.sc-hd .wb .x:hover{background:var(--bad);color:#fff;border-color:var(--bad)}
.sc-since{display:flex;align-items:center;gap:14px;padding:7px 16px;font-size:13px;border-bottom:1px solid var(--line)}
.sc-since .big{font:800 22px var(--f-num)}
.sc-since .tag{font-size:11px;padding:1px 8px;border-radius:99px;border:1px solid var(--line);color:var(--ink2)}
.sc-top{display:grid;grid-template-columns:minmax(0,1fr) 110px 286px;flex:1;min-height:0}
.sc-chart{position:relative;min-width:0;border-right:1px solid var(--line);display:flex;flex-direction:column}
.sc-tb{display:flex;align-items:center;gap:6px;padding:5px 8px;border-bottom:1px solid var(--line);font-size:11.5px}
.sc-tb .seg{display:inline-flex;background:var(--panel2);border:1px solid var(--line);border-radius:7px;padding:2px}
.sc-tb .seg button{border:0;background:none;color:var(--ink2);padding:2px 10px;border-radius:5px;font-size:12px;cursor:pointer}
.sc-tb .seg button.on{background:var(--accent);color:#fff}
.sc-tb .zm button{width:24px;height:22px;border-radius:5px;border:1px solid var(--line);background:var(--panel2);color:var(--ink);cursor:pointer;padding:0}
.sc-tb .hint{color:var(--faint);margin-left:auto;font-size:10.5px}
.sc-svg{position:relative;flex:1;min-height:0;cursor:crosshair}
.sc-svg.drag{cursor:grabbing}
.sc-chip{position:relative;border-right:1px solid var(--line)}
.sc-q{padding:8px 12px;overflow:auto;font-size:12.5px}
.sc-q table{width:100%;font-size:12.5px;table-layout:fixed;border-collapse:collapse}
.sc-q td{padding:2.5px 0 !important;border:0 !important;white-space:nowrap}
.sc-q td:nth-child(odd){color:var(--ink2)}
.sc-q td:nth-child(even){text-align:right;font-family:var(--f-num)}
.sc-q td:nth-child(3){padding-left:22px !important}
.sc-q .sec{margin-top:8px;padding-top:6px;border-top:1px solid var(--line)}
.sc-q .sec b{font-size:12px}
.sc-legend{position:absolute;left:8px;top:3px;font:11px var(--f-num);pointer-events:none;white-space:nowrap}
.sc-legend span{margin-right:8px}
.sc-tip{position:absolute;pointer-events:none;background:var(--panel2);border:1px solid var(--line);border-radius:6px;padding:5px 8px;font:11px var(--f-num);white-space:nowrap;z-index:2}
.sc-bot{height:236px;overflow:auto;border-top:1px solid var(--line);padding:6px 16px;flex:none}
.sc-bot table{font-size:12.5px}.sc-bot td,.sc-bot th{padding:4px 8px !important}
.sc-live{font-size:10px;font-weight:700;color:#fff;background:var(--up);border-radius:4px;padding:0 5px;margin-left:4px}
`;
  const fx = (x, d = 2) => x == null || isNaN(x) ? "—" : Number(x).toFixed(d);
  const sx = (x, d = 2) => x == null || isNaN(x) ? "—" : (x > 0 ? "+" : "") + Number(x).toFixed(d);
  const upc = x => x > 0 ? "var(--up)" : x < 0 ? "var(--down)" : "var(--ink2)";
  const vol = v => v == null ? "—" : v >= 1e8 ? (v / 1e8).toFixed(2) + "亿" : v >= 1e4 ? (v / 1e4).toFixed(2) + "万" : Math.round(v) + "";
  const cssv = (n, f) => getComputedStyle(document.documentElement).getPropertyValue(n).trim() || f;

  function ensureCss() {
    if (document.getElementById("sc-css")) return;
    const s = document.createElement("style"); s.id = "sc-css"; s.textContent = css; document.head.appendChild(s);
  }

  // ---------------- 实例：弹窗或嵌入共用 ----------------
  function make(root, p, mode) {
    const I = {root, p, mode, d: null, period: localStorage.getItem("aidp_sc_period") || "day", series: {}, view: {}, ro: null, alive: true};
    I.load = async first => {
      const qs = new URLSearchParams({code: p.code, market: p.market || "cn", date: p.date || "", price: p.price ?? "", time: p.time || ""});
      let d;
      try { d = await J("/api/db/stock?" + qs); } catch (e) {
        if (first) root.querySelector(".sc-hd .dim").textContent = "取行情失败：" + e.message; return; }
      if (!I.alive) return;
      I.d = d;
      if (!first && I.period === "min") delete I.series.min;          // 盘中刷新分时
      if (!first && I.period === "day") delete I.series.day;
      render(I);
    };
    return I;
  }

  async function open(p) {
    ensureCss(); close();
    const m = document.createElement("div"); m.className = "sc-mask";
    m.innerHTML = `<div class="sc-box"><div class="sc-hd"><h3>${E(p.name || p.code)} <span class="dim num" style="font-size:13px">${E(p.code)}</span></h3>
      <span class="dim">加载行情…</span><div class="wb"><button class="x" title="关闭 (Esc)">✕</button></div></div></div>`;
    const t0 = Date.now();   // 双击打开时第二下会落在刚出现的遮罩上：刚打开 0.5 秒内、或连击（detail>1）点遮罩不关闭
    m.onclick = e => { if (e.target.closest(".wb .x") || (e.target === m && e.detail < 2 && Date.now() - t0 > 500)) close(); };
    document.body.appendChild(m); document.addEventListener("keydown", onKey);
    const box = m.querySelector(".sc-box");
    const sz = JSON.parse(localStorage.getItem("aidp_sc_size") || "null");
    if (sz && sz.w && sz.h) { box.style.width = Math.min(sz.w, innerWidth) + "px"; box.style.height = Math.min(sz.h, innerHeight) + "px"; }
    pop = make(box, p, "pop");
    winCtl(pop);
    await pop.load(true);
    timer = setInterval(() => { if (pop && pop.d && pop.d.live) pop.load(false); }, 15000);   // 盘中 15 秒刷新一次
  }
  function close() {
    clearInterval(timer); timer = null;
    if (pop) { pop.alive = false; pop.ro && pop.ro.disconnect(); }
    pop = null; document.querySelector(".sc-mask")?.remove(); document.removeEventListener("keydown", onKey);
  }
  const onKey = e => { if (e.key === "Escape") { const b = document.querySelector(".sc-box.full"); if (b) { b.classList.remove("full"); return; } close(); } };

  async function mount(el, p) {
    ensureCss();
    el.classList.add("sc-embed");
    el.innerHTML = `<div class="sc-hd"><h3>${E(p.name || p.code)}</h3><span class="dim">加载行情…</span></div>`;
    if (el._sc) { el._sc.alive = false; el._sc.ro && el._sc.ro.disconnect(); clearInterval(el._sc.timer); }
    const I = make(el, Object.assign({compact: true}, p), "embed");
    el._sc = I;
    await I.load(true);
    I.timer = setInterval(() => { if (!document.body.contains(el)) { clearInterval(I.timer); I.alive = false; return; } if (I.d && I.d.live) I.load(false); }, 15000);
    return I;
  }

  // 弹窗：拖动标题栏移动；右下角拖拽缩放（CSS resize）；放大 / 缩小 / 全屏按钮；尺寸记住
  function winCtl(I) {
    const box = I.root;
    const fix = () => { if (box.classList.contains("full")) return; const r = box.getBoundingClientRect();
      box.style.transform = "none"; box.style.left = r.left + "px"; box.style.top = r.top + "px"; };
    box.addEventListener("mousedown", e => {
      const hd = e.target.closest(".sc-hd"); if (!hd || e.target.closest("button") || box.classList.contains("full")) return;
      fix(); const sx0 = e.clientX, sy0 = e.clientY, l0 = parseFloat(box.style.left), t0 = parseFloat(box.style.top);
      const mv = ev => { box.style.left = Math.max(-box.offsetWidth + 120, Math.min(innerWidth - 120, l0 + ev.clientX - sx0)) + "px";
                         box.style.top = Math.max(0, Math.min(innerHeight - 40, t0 + ev.clientY - sy0)) + "px"; };
      const up = () => { removeEventListener("mousemove", mv); removeEventListener("mouseup", up); };
      addEventListener("mousemove", mv); addEventListener("mouseup", up); e.preventDefault();
    });
    box.addEventListener("dblclick", e => { if (e.target.closest(".sc-hd") && !e.target.closest("button")) toggleFull(); });
    const scale = f => { fix(); const r = box.getBoundingClientRect();
      const w = Math.max(860, Math.min(innerWidth, r.width * f)), h = Math.max(560, Math.min(innerHeight, r.height * f));
      box.style.width = w + "px"; box.style.height = h + "px";
      box.style.left = Math.max(0, Math.min(innerWidth - w, r.left - (w - r.width) / 2)) + "px";
      box.style.top = Math.max(0, Math.min(innerHeight - h, r.top - (h - r.height) / 2)) + "px"; };
    const toggleFull = () => box.classList.toggle("full");
    I.win = {scale, toggleFull};
    box.addEventListener("click", e => {
      const b = e.target.closest(".wb button"); if (!b) return;
      if (b.dataset.w === "in") scale(1.12); else if (b.dataset.w === "out") scale(0.88); else if (b.dataset.w === "full") toggleFull();
    });
    let t = null;
    I.ro = new ResizeObserver(() => { clearTimeout(t); t = setTimeout(() => {
      if (!box.classList.contains("full")) localStorage.setItem("aidp_sc_size", JSON.stringify({w: box.offsetWidth, h: box.offsetHeight}));
      if (I.d) drawAll(I); }, 60); });
    I.ro.observe(box);
  }

  function render(I) {
    const d = I.d, p = I.p, q = d.quote || {}, root = I.root, cn = d.market === "cn", s = d.since, compact = p.compact;
    const tm = (q.time || "").slice(5, 16);
    root.innerHTML = `<div class="sc-hd"><h3>${E(d.name)} <span class="dim num" style="font-size:13px">${E(d.code)}</span></h3>
      <span class="px" style="color:${upc(q.chg)}">${fx(q.price)}</span><span class="num" style="color:${upc(q.chg)};font-weight:600">${sx(q.chg_amt)} &nbsp;${sx(q.chg)}%</span>
      ${q.at_limit === "up" ? `<span class="sc-live" style="background:var(--up)">涨停</span>` : q.at_limit === "down" ? `<span class="sc-live" style="background:var(--down)">跌停</span>` : ""}
      <span class="dim" style="font-size:11.5px">${d.live ? "盘中实时 · 15 秒刷新" : "收盘"} · ${E(tm)}</span>
      <span class="dim" style="font-size:11.5px">${E(p.method || "")}</span>
      ${I.mode === "pop" ? `<div class="wb"><button data-w="out" title="缩小窗口">－</button><button data-w="in" title="放大窗口">＋</button>
        <button data-w="full" title="全屏 / 还原（也可双击标题栏）">⛶</button><button class="x" title="关闭 (Esc)">✕</button></div>` : ""}</div>
    ${s && !compact ? `<div class="sc-since" style="background:color-mix(in srgb,${upc(s.chg)} 9%,transparent)">
      <span>入选 <b class="num">${E(s.date)}${s.time ? " " + E(s.time) : ""}</b> · 信号价 <b class="num">${fx(s.price)}</b></span>
      <span>→ 现价 <b class="num">${fx(s.now)}</b></span>
      <span class="big" style="color:${upc(s.chg)}">${sx(s.chg_amt)} 元</span><span class="big" style="color:${upc(s.chg)}">${sx(s.chg)}%</span>
      <span class="tag">${s.days ? "持有 " + s.days + " 个交易日" : "入选当天"}</span>
      ${s.max_chg != null ? `<span class="tag">此后最高 ${fx(s.high)}（${sx(s.max_chg)}%）</span>` : ""}
      ${d.live ? `<span class="sc-live">实时</span>` : ""}</div>` : ""}
    <div class="sc-top"><div class="sc-chart"><div class="sc-tb"><span class="seg">${PERIODS.map(([k, t]) => `<button data-p="${k}" class="${k === I.period ? "on" : ""}">${t}</button>`).join("")}</span>
        <span class="zm"><button data-z="in" title="放大K线（也可滚轮）">＋</button> <button data-z="out" title="缩小K线">－</button> <button data-z="reset" title="复位" style="width:auto;padding:0 6px">复位</button></span>
        <span class="hint">滚轮缩放 · 拖动平移 · 双击复位</span></div><div class="sc-svg"></div></div>
      <div class="sc-chip"></div><div class="sc-q">${quoteHtml(q, d, cn)}</div></div>
    ${compact ? "" : `<div class="sc-bot">${daysHtml(d, p)}</div>`}`;
    root.querySelector(".sc-tb").onclick = e => {
      const b = e.target.closest("button"); if (!b) return;
      if (b.dataset.p) { I.period = b.dataset.p; localStorage.setItem("aidp_sc_period", I.period); root.querySelectorAll(".sc-tb .seg button").forEach(x => x.classList.toggle("on", x === b)); drawAll(I); }
      else if (b.dataset.z) zoom(I, b.dataset.z === "in" ? 0.7 : b.dataset.z === "out" ? 1.4 : 0);
    };
    if (I.mode === "embed" && !I.ro) { let t = null; I.ro = new ResizeObserver(() => { clearTimeout(t); t = setTimeout(() => I.d && drawAll(I), 60); }); I.ro.observe(root); }
    drawAll(I);
  }

  function quoteHtml(q, d, cn) {
    const c = d.chips, cg = `<colgroup><col style="width:17%"><col style="width:31%"><col style="width:23%"><col style="width:29%"></colgroup>`;
    const row = (a, b, c2, d2) => `<tr><td>${a}</td><td>${b}</td><td>${c2}</td><td>${d2}</td></tr>`;
    const col = (v, ref) => ref && v ? `<span style="color:${upc(v - ref)}">${fx(v)}</span>` : fx(v);
    let bk = "";
    if (q.asks && q.bids && q.asks.some(x => x[0])) {
      const r5 = (t, x) => `<tr><td>${t}</td><td>${col(x[0], q.prev_close)}</td><td></td><td>${x[1] ?? "—"}</td></tr>`;
      bk = `<div class="sec"><b>五档盘口</b><table>${cg}${q.asks.slice().reverse().map((x, i) => r5("卖" + (5 - i), x)).join("")}
        <tr><td colspan="4" style="border-top:1px solid var(--line) !important;padding:0 !important"></td></tr>
        ${q.bids.map((x, i) => r5("买" + (i + 1), x)).join("")}</table></div>`;
    }
    return `<table>${cg}
      ${row("最新", col(q.price, q.prev_close), "开盘", col(q.open, q.prev_close))}
      ${row("涨跌", `<span style="color:${upc(q.chg_amt)}">${sx(q.chg_amt)}</span>`, "最高", col(q.high, q.prev_close))}
      ${row("涨幅", `<span style="color:${upc(q.chg)}">${sx(q.chg)}%</span>`, "最低", col(q.low, q.prev_close))}
      ${row("昨收", fx(q.prev_close), "均价", fx(q.avg_price))}
      ${row("振幅", q.amplitude == null ? "—" : fx(q.amplitude) + "%", "量比", fx(q.vol_ratio))}
      ${row("总手", vol(q.volume), "换手", q.turnover_rate == null ? "—" : fx(q.turnover_rate) + "%")}
      ${row("金额", cn ? (q.amount == null ? "—" : fx(q.amount) + "亿") : vol(q.amount), "市盈", fx(q.pe))}
      ${cn ? row("外盘", vol(q.outer), "内盘", vol(q.inner)) : ""}
      ${row("总市值", q.mcap == null ? "—" : fx(q.mcap) + "亿", "流通值", q.float_mcap == null ? "—" : fx(q.float_mcap) + "亿")}
      ${cn ? row("涨停", `<span style="color:var(--up)">${fx(q.limit_up)}</span>`, "跌停", `<span style="color:var(--down)">${fx(q.limit_down)}</span>`) : ""}
      ${row("市净", fx(q.pb), "", "")}</table>
      ${c ? `<div class="sec"><b>筹码分布</b> <span class="dim" style="font-size:10.5px">近 ${c.days} 日估算</span>
        <table>${cg}${row("平均成本", `<span style="color:var(--gold)">${fx(c.avg_cost)}</span>`, "获利比例", `<span style="color:${c.profit >= 50 ? "var(--up)" : "var(--down)"}">${fx(c.profit, 1)}%</span>`)}
        ${row("筹码峰", fx(c.peak), "90%集中", c.conc90 == null ? "—" : fx(c.conc90, 1) + "%")}
        <tr><td>90%成本</td><td colspan="3">${fx(c.r90[0])} – ${fx(c.r90[1])}</td></tr>
        <tr><td>70%成本</td><td colspan="3">${fx(c.r70[0])} – ${fx(c.r70[1])}</td></tr></table></div>` : ""}
      ${bk}`;
  }

  function daysHtml(d, p) {
    return `<div style="display:flex;align-items:baseline;gap:10px"><b>近 ${d.days.length} 个交易日</b><span class="dim" style="font-size:11px">历史为收盘数据（不复权）；${d.live ? "今天这一行是实时行情" : "今天已收盘"}</span></div>
      <table class="num"><thead><tr><th class="l">日期</th><th>开盘</th><th>最高</th><th>最低</th><th>收盘 / 现价</th><th>涨跌金额</th><th>涨跌幅</th><th>成交量</th></tr></thead><tbody>
      ${d.days.map(r => `<tr${r.date === p.date ? ` style="background:rgba(91,141,239,.08)"` : ""}><td class="l">${r.date} <span class="dim" style="font-size:10.5px">${WD[new Date(r.date + "T00:00:00").getDay()]}</span>${r.live ? `<span class="sc-live">实时</span>` : ""}${r.date === p.date ? ` <span class="dim" style="font-size:10.5px">入选日</span>` : ""}</td>
        <td>${fx(r.open)}</td><td>${fx(r.high)}</td><td>${fx(r.low)}</td><td style="font-weight:700;color:${upc(r.chg)}">${fx(r.close)}</td>
        <td style="color:${upc(r.chg_amt)}">${sx(r.chg_amt)}</td><td style="color:${upc(r.chg)};font-weight:600">${sx(r.chg)}%</td><td class="dim">${vol(r.volume)}</td></tr>`).join("")}</tbody></table>`;
  }

  // ---------------- K 线区 ----------------
  async function drawAll(I) {
    const per = I.period, el = I.root.querySelector(".sc-svg");
    if (!el) return;
    let S = I.series[per];
    if (!S) {
      el.innerHTML = `<div class="empty" style="padding-top:80px">加载${PERIODS.find(x => x[0] === per)[1]}…</div>`;
      try { S = await J(`/api/db/stock_series?code=${encodeURIComponent(I.p.code)}&market=${I.p.market || "cn"}&period=${per}`); }
      catch (e) { if (I.period === per) el.innerHTML = `<div class="empty" style="padding-top:80px">${E(e.message)}</div>`; drawChips(I, null); return; }
      I.series[per] = S;
      prefetch(I);
      if (I.period !== per || !I.alive) return;
    }
    const N = Math.max(S.slots || 0, S.bars.length);
    if (!I.view[per] || I.view[per].N !== N) {
      const def = S.kind === "line" ? N : Math.min(N, per === "10d" ? 240 : 120);
      const old = I.view[per];
      I.view[per] = old && old.e >= old.N - 1 ? {N, e: N - 1, len: Math.min(old.len, N)} : {N, e: N - 1, len: def};
    }
    drawChart(I, S);
  }

  // 预取常用周期（依次取，不抢带宽），切换时立刻显示
  async function prefetch(I) {
    if (I._pf) return; I._pf = true;
    for (const p of ["min", "5d", "week", "month", "day"]) {
      if (!I.alive) return; if (I.series[p]) continue;
      try { I.series[p] = await J(`/api/db/stock_series?code=${encodeURIComponent(I.p.code)}&market=${I.p.market || "cn"}&period=${p}`); } catch (e) { /* 切到时再取 */ }
    }
  }

  function zoom(I, f, anchor) {
    const v = I.view[I.period]; if (!v) return;
    const S = I.series[I.period], minLen = S && S.kind === "line" ? 30 : 15;
    if (!f) { delete I.view[I.period]; return drawAll(I); }
    const a = anchor == null ? v.e : anchor, s0 = v.e - v.len + 1;
    const len = Math.max(minLen, Math.min(v.N, Math.round(v.len * f)));
    const ratio = (a - s0) / Math.max(1, v.len - 1);
    let s = Math.round(a - ratio * (len - 1)); s = Math.max(0, Math.min(v.N - len, s));
    v.len = len; v.e = s + len - 1; drawAll(I);
  }

  function drawChart(I, S) {
    const el = I.root.querySelector(".sc-svg"), d = I.d, v = I.view[I.period];
    const W = el.clientWidth, H = el.clientHeight;
    if (W < 50 || H < 50) return;
    const UP = cssv("--up", "#F0605A"), DN = cssv("--down", "#3CC48A");
    const line = S.kind === "line", bars = S.bars, st = v.e - v.len + 1, en = v.e;
    const idx = []; for (let i = st; i <= en; i++) if (i < bars.length) idx.push(i);
    const PR = 56, top = 24, kH = H * 0.58, vT = kH + 18, vH = H * 0.15, mT = vT + vH + 18, mH = H - mT - 16;
    const bw = (W - PR - 6) / v.len, X = i => 4 + bw * (i - st + 0.5);
    const avg = S.avg || [];
    let lo = Infinity, hi = -Infinity;
    idx.forEach(i => { const b = bars[i]; lo = Math.min(lo, b[4]); hi = Math.max(hi, b[3]); if (line && avg[i] != null) { lo = Math.min(lo, avg[i]); hi = Math.max(hi, avg[i]); } });
    if (line && S.prev_close && I.period === "min") { lo = Math.min(lo, S.prev_close); hi = Math.max(hi, S.prev_close);
      const m = Math.max(hi - S.prev_close, S.prev_close - lo); lo = S.prev_close - m; hi = S.prev_close + m; }   // 分时以昨收为中轴
    if (!isFinite(lo)) { lo = 0; hi = 1; }
    const pad = (hi - lo) * 0.06 || 0.01; lo -= pad; hi += pad;
    const Y = x => top + (kH - top) * (1 - (x - lo) / (hi - lo));
    const mxV = Math.max(1, ...idx.map(i => bars[i][5]));
    const VY = x => vT + vH * (1 - x / mxV);
    const md = S.macd, mm = Math.max(1e-6, ...idx.map(i => Math.max(Math.abs(md.hist[i] || 0), Math.abs(md.dif[i] || 0), Math.abs(md.dea[i] || 0))));
    const MY = x => mT + mH / 2 - (x / mm) * mH / 2;
    const ref = I.period === "min" ? S.prev_close : null;
    const grid = [0, 1, 2, 3, 4].map(g => { const val = lo + (hi - lo) * g / 4, y = Y(val);
      const pct = ref ? `<tspan fill="${upc(val - ref)}" font-size="9">${sx((val / ref - 1) * 100, 1)}%</tspan>` : "";
      return `<line x1="0" x2="${W - PR}" y1="${y}" y2="${y}" stroke="var(--line)" stroke-dasharray="2 4"/><text x="${W - PR + 4}" y="${y + 4}" font-size="10" fill="var(--ink2)">${val.toFixed(2)}</text>`
        + (pct ? `<text x="${W - PR + 4}" y="${y + 14}">${pct}</text>` : ""); }).join("");
    const path = (arr, f, from = st, to = en) => { let s = ""; for (let i = from; i <= to; i++) { const x = arr[i]; if (x == null) { continue; } s += (s ? "L" : "M") + X(i).toFixed(1) + " " + f(x).toFixed(1); } return s; };
    let body = "", vols = "";
    if (line) {
      const pr = bars.map(b => b[2]);
      const pth = path(pr, Y, st, Math.min(en, bars.length - 1));
      if (pth) body = `<path d="${pth}L${X(Math.min(en, bars.length - 1))} ${kH}L${X(idx[0])} ${kH}Z" fill="var(--accent)" opacity=".08"/>
        <path d="${pth}" fill="none" stroke="var(--accent)" stroke-width="1.4"/><path d="${path(avg, Y, st, Math.min(en, bars.length - 1))}" fill="none" stroke="#E8B931" stroke-width="1.1"/>`;
      if (S.prev_close) body += `<line x1="0" x2="${W - PR}" y1="${Y(S.prev_close)}" y2="${Y(S.prev_close)}" stroke="var(--ink2)" stroke-dasharray="3 3" opacity=".7"/>`;
      vols = idx.map(i => { const up = i ? bars[i][2] >= bars[i - 1][2] : true, w = Math.max(1, bw * 0.7);
        return `<rect x="${X(i) - w / 2}" y="${VY(bars[i][5])}" width="${w}" height="${vT + vH - VY(bars[i][5])}" fill="${up ? UP : DN}" opacity=".75"/>`; }).join("");
    } else {
      body = idx.map(i => { const [, o, c, h, l] = bars[i], up = c >= o, col = up ? UP : DN, x = X(i), w = Math.max(1, bw * 0.7);
        return `<line x1="${x}" x2="${x}" y1="${Y(h)}" y2="${Y(l)}" stroke="${col}"/><rect x="${x - w / 2}" y="${Y(Math.max(o, c))}" width="${w}" height="${Math.max(1, Math.abs(Y(o) - Y(c)))}" fill="${up ? "var(--panel)" : col}" stroke="${col}"/>`; }).join("");
      body = Object.entries(S.ma || {}).map(([n, a]) => `<path d="${path(a, Y)}" fill="none" stroke="${MA_C[n]}" stroke-width="1.1"/>`).join("") + body;
      vols = idx.map(i => { const [, o, c, , , vv] = bars[i], w = Math.max(1, bw * 0.7);
        return `<rect x="${X(i) - w / 2}" y="${VY(vv)}" width="${w}" height="${vT + vH - VY(vv)}" fill="${c >= o ? UP : DN}" opacity=".75"/>`; }).join("");
    }
    // 多日分时 / 10日 的日分隔线
    const brk = (S.breaks || []).filter(b => b > st && b <= en).map(b => `<line x1="${X(b) - bw / 2}" x2="${X(b) - bw / 2}" y1="${top}" y2="${mT + mH}" stroke="var(--line)"/>`).join("");
    const hist = idx.map(i => `<line x1="${X(i)}" x2="${X(i)}" y1="${MY(0)}" y2="${MY(md.hist[i])}" stroke="${md.hist[i] >= 0 ? UP : DN}" stroke-width="${Math.max(1, bw * 0.4)}"/>`).join("");
    // 信号价 / 平均成本 横线（右侧轴外标签）
    const hl = (val, c, t, dash, dy = 0) => val == null || val < lo || val > hi ? "" : `<line x1="0" x2="${W - PR}" y1="${Y(val)}" y2="${Y(val)}" stroke="${c}" stroke-dasharray="${dash}"/>
      <text x="${W - PR + 4}" y="${Y(val) + 4 + dy}" font-size="10" fill="${c}" font-weight="700">${t}</text>`;
    const sp = d.since && d.since.price, cp = d.chips && d.chips.avg_cost, near = sp != null && cp != null && Math.abs(Y(sp) - Y(cp)) < 12;   // 太近就上下错开
    // 入选竖线：标签放在 K 线区底部、竖线内侧，不再和右上角价格刻度重叠
    const si = sinceIndex(I, S);
    let mark = "";
    if (si >= st && si <= en) {
      const x = X(si), right = x > W - PR - 40;
      mark = `<line x1="${x}" x2="${x}" y1="${top}" y2="${mT + mH}" stroke="var(--accent)" stroke-dasharray="3 3" opacity=".7"/>
        <text x="${right ? x - 4 : x + 4}" y="${kH - 4}" font-size="10" fill="var(--accent)" font-weight="700" text-anchor="${right ? "end" : "start"}">入选</text>`;
    }
    const lb = i => bars[Math.min(i, bars.length - 1)][0];
    const lab = (t, y) => `<text x="6" y="${y}" font-size="10.5" fill="var(--ink2)">${t}</text>`;
    const lastI = idx[idx.length - 1];
    const xEnd = I.period === "min" && S.slots ? (S.market === "us" ? "16:00" : "15:00") : lb(en);
    el.innerHTML = `<svg width="${W}" height="${H}" style="display:block">${grid}${brk}${body}
      ${hl(sp, "var(--accent)", "信号", "4 3", near ? (sp >= cp ? -5 : 5) : 0)}${hl(cp, "var(--gold)", "成本", "1 3", near ? (cp > sp ? -5 : 5) : 0)}${mark}
      <line x1="0" x2="${W}" y1="${vT - 6}" y2="${vT - 6}" stroke="var(--line)"/>${lab("成交量 " + vol(bars[lastI][5]), vT + 6)}${vols}
      <line x1="0" x2="${W}" y1="${mT - 6}" y2="${mT - 6}" stroke="var(--line)"/>
      ${hist}<path d="${path(md.dif, MY)}" fill="none" stroke="var(--ink)" stroke-width="1.1"/><path d="${path(md.dea, MY)}" fill="none" stroke="#F5C451" stroke-width="1.1"/>
      <text x="6" y="${mT + 6}" font-size="10.5" fill="var(--ink2)" id="sc-mtx">${macdTxt(md, lastI, UP, DN)}</text>
      <text x="4" y="${H - 3}" font-size="9.5" fill="var(--faint)">${lb(st)}</text><text x="${W - PR - 4}" y="${H - 3}" font-size="9.5" fill="var(--faint)" text-anchor="end">${xEnd}</text>
      <line class="cr" x1="0" x2="0" y1="${top}" y2="${mT + mH}" stroke="var(--ink2)" stroke-dasharray="2 2" visibility="hidden"/></svg>
      <div class="sc-legend">${legend(I, S, lastI)}</div><div class="sc-tip" hidden></div>`;
    const svg = el.querySelector("svg"), tip = el.querySelector(".sc-tip"), cr = el.querySelector(".cr"), lg = el.querySelector(".sc-legend"), mtx = el.querySelector("#sc-mtx");
    const at = e => { const r = svg.getBoundingClientRect(); return Math.max(st, Math.min(Math.min(en, bars.length - 1), st + Math.floor((e.clientX - r.left - 4) / bw))); };
    let drag = null;
    svg.onmousedown = e => { drag = {x: e.clientX, e: v.e}; el.classList.add("drag"); e.preventDefault(); };
    const mv = e => { if (!drag) return; const k = Math.round((drag.x - e.clientX) / bw); const ne = Math.max(v.len - 1, Math.min(v.N - 1, drag.e + k));
      if (ne !== v.e) { v.e = ne; drawChart(I, S); } };
    const up = () => { if (drag) { drag = null; el.classList.remove("drag"); } removeEventListener("mousemove", mv); removeEventListener("mouseup", up); };
    svg.addEventListener("mousedown", () => { addEventListener("mousemove", mv); addEventListener("mouseup", up); });
    svg.onwheel = e => { e.preventDefault(); zoom(I, e.deltaY > 0 ? 1.18 : 0.85, at(e)); };
    svg.ondblclick = e => { e.stopPropagation(); zoom(I, 0); };
    svg.onmousemove = e => {
      if (drag) return;
      const i = at(e), b = bars[i], pc = i ? bars[i - 1][2] : (S.prev_close || b[1]), base = I.period === "min" && S.prev_close ? S.prev_close : pc, ch = (b[2] / base - 1) * 100;
      cr.setAttribute("x1", X(i)); cr.setAttribute("x2", X(i)); cr.setAttribute("visibility", "visible");
      tip.hidden = false; tip.style.left = Math.min(X(i) + 12, W - 160) + "px"; tip.style.top = "28px";
      tip.innerHTML = line ? `${b[0]}<br>价 <b style="color:${upc(ch)}">${fx(b[2])}</b> 均 ${fx(avg[i])}<br>涨跌 <span style="color:${upc(ch)}">${sx(ch)}%</span><br>量 ${vol(b[5])}`
        : `${b[0]}<br>开 ${fx(b[1])} 高 ${fx(b[3])}<br>低 ${fx(b[4])} 收 <b style="color:${upc(ch)}">${fx(b[2])}</b><br>涨跌 <span style="color:${upc(ch)}">${sx(ch)}%</span> 量 ${vol(b[5])}`;
      lg.innerHTML = legend(I, S, i); mtx.innerHTML = macdTxt(md, i, UP, DN);
    };
    svg.onmouseleave = () => { tip.hidden = true; cr.setAttribute("visibility", "hidden"); lg.innerHTML = legend(I, S, lastI); mtx.innerHTML = macdTxt(md, lastI, UP, DN); };
    drawChips(I, {Y, lo, hi, kH, top, UP});
  }

  const macdTxt = (md, i, UP, DN) => `MACD(12,26,9) <tspan fill="var(--ink)">DIF ${fx(md.dif[i], 3)}</tspan> <tspan fill="#F5C451">DEA ${fx(md.dea[i], 3)}</tspan> <tspan fill="${md.hist[i] >= 0 ? UP : DN}">MACD ${fx(md.hist[i], 3)}</tspan>`;
  function legend(I, S, i) {
    const name = {min: "分时", "5d": "5日分时", "10d": "10日 · 5分钟K", day: "日K（前复权）", week: "周K（前复权）", month: "月K（前复权）", year: "年K（前复权）"}[I.period];
    if (S.kind === "line") return `${name} <span style="color:var(--accent)">价 ${fx(S.bars[i][2])}</span><span style="color:#E8B931">均价 ${fx((S.avg || [])[i])}</span>`;
    return `${name} ` + Object.entries(S.ma || {}).map(([n, a]) => `<span style="color:${MA_C[n]}">MA${n} ${fx(a[i])}</span>`).join("");
  }
  function sinceIndex(I, S) {
    const s = I.d.since; if (!s || !s.date) return -1;
    const b = S.bars, per = I.period;
    if (per === "day") return b.findIndex(r => r[0] === s.date);
    if (per === "week" || per === "month") return b.findIndex(r => r[0] >= s.date);
    if (per === "year") return b.findIndex(r => r[0] === s.date.slice(0, 4));
    const md = s.date.slice(5), t = (s.time || "").slice(0, 5);
    if (per === "min") return I.d.today === s.date && t ? b.findIndex(r => r[0] >= t) : -1;
    return b.findIndex(r => r[0].slice(0, 5) === md && (!t || r[0].slice(6) >= t));
  }

  // 筹码峰：与 K 线共用价格纵轴，横条长度 = 该价位筹码占比；现价以下（获利盘）红，以上（套牢盘）蓝
  function drawChips(I, g) {
    const el = I.root.querySelector(".sc-chip"), c = I.d.chips;
    if (!el) return;
    const W = el.clientWidth, H = el.clientHeight;
    if (!c || !g) { el.innerHTML = `<div class="dim" style="font-size:11px;padding:4px">筹码峰</div>`; return; }
    const {Y, lo, hi, kH, UP} = g;
    const px = (I.d.quote && I.d.quote.price) || c.avg_cost;
    const mx = Math.max(...c.bins.map(b => b[1])) || 1, bh = Math.max(1, Math.abs(Y(c.lo) - Y(c.lo + c.step)) - 0.5);
    const bars = c.bins.filter(b => b[0] >= lo && b[0] <= hi).map(b => `<rect x="2" y="${Y(b[0]) - bh / 2}" width="${(W - 6) * b[1] / mx}" height="${bh}"
      fill="${b[0] <= px ? UP : "#60A5FA"}" opacity="${b[0] <= px ? .75 : .6}"/>`).join("");
    const close = c.avg_cost != null && Math.abs(Y(c.avg_cost) - Y(px)) < 14;      // 两线很近：价位高的标签在线上方，低的在线下方
    const hl = (v, col, t, other) => v == null || v < lo || v > hi ? "" : `<line x1="0" x2="${W}" y1="${Y(v)}" y2="${Y(v)}" stroke="${col}" stroke-width="1.2"/>
      <text x="${W - 3}" y="${Y(v) + (close && v < other ? 11 : -3)}" font-size="9.5" fill="${col}" text-anchor="end" font-weight="700">${t} ${v.toFixed(2)}</text>`;
    const off = I.root.querySelector(".sc-tb") ? I.root.querySelector(".sc-tb").offsetHeight : 0;   // K 线区有一行工具条，筹码峰整体下移对齐
    el.innerHTML = `<svg width="${W}" height="${H}" style="display:block"><text x="4" y="14" font-size="11" fill="var(--ink2)">筹码峰</text><g transform="translate(0,${off})">${bars}
      ${hl(c.avg_cost, "var(--gold)", "成本", px)}${hl(px, "var(--ink)", "现价", c.avg_cost)}
      <text x="4" y="${kH + 14}" font-size="10" fill="var(--ink2)">获利 <tspan fill="${UP}">${c.profit.toFixed(1)}%</tspan></text>
      <text x="4" y="${kH + 28}" font-size="9.5" fill="var(--faint)">按换手衰减估算</text></g></svg>`;
  }

  window.addEventListener("resize", () => { if (pop && pop.d) drawAll(pop); });
  return {open, close, mount};
})();

window.StockCard = StockCard;
