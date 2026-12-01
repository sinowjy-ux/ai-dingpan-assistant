/* 个股实时信息面板（beta.2）：报价与盘口、分时、日K、个股资金流、分单资金、大盘走势、大盘资金流向。
   研判页（Mac / Windows）和手机网页版共用。用法：LivePanel.mount(容器, 代码, 市场)；数据来自 /api/live。 */
(function(){
  const esc = s => String(s ?? "").replace(/[&<>"']/g, c => ({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
  const num = (x, d=2) => x == null || isNaN(x) ? "—" : Number(x).toLocaleString("en-US", {minimumFractionDigits:d, maximumFractionDigits:d});
  const css = n => getComputedStyle(document.documentElement).getPropertyValue(n).trim();
  const sgn = (x, d=2, unit="") => x == null || isNaN(x) ? "—" : `<span class="${x>=0?'lv-up':'lv-dn'}">${x>0?'+':''}${num(x,d)}${unit}</span>`;
  const yi = x => x == null ? "—" : sgn(x, Math.abs(x) >= 10 ? 1 : 2, " 亿");
  const big = (x, d=2) => x == null ? "—" : (Math.abs(x) >= 1e4 ? num(x/1e4, d) + " 万" : num(x, 0));

  const STYLE = `
.lv{--lv-gap:12px}
.lv .lv-head{display:flex;flex-wrap:wrap;align-items:flex-end;gap:10px 22px;margin-bottom:12px}
.lv .lv-name{font-size:18px;font-weight:700}.lv .lv-name small{font-size:12px;color:var(--ink2);font-weight:400;margin-left:6px}
.lv .lv-px{font-size:32px;font-weight:700;font-family:var(--f-num,ui-monospace,monospace);line-height:1}
.lv .lv-chg{font-family:var(--f-num,ui-monospace,monospace);font-size:15px}
.lv .lv-time{font-size:12px;color:var(--ink2);margin-left:auto;display:flex;gap:8px;align-items:center}
.lv .lv-time button{font:inherit;font-size:12px;border:1px solid var(--line);background:var(--panel);color:var(--ink);border-radius:5px;padding:2px 8px;cursor:pointer}
.lv .lv-tag{font-size:11px;padding:1px 6px;border-radius:4px;background:var(--up);color:#fff;margin-left:6px}
.lv .lv-tag.dn{background:var(--down)}
.lv .lv-top{display:grid;grid-template-columns:minmax(0,1fr) 230px;gap:var(--lv-gap)}
.lv .lv-kv{display:grid;grid-template-columns:repeat(6,minmax(0,1fr));gap:1px;background:var(--line);border:1px solid var(--line);border-radius:8px;overflow:hidden}
.lv .lv-kv div{background:var(--panel);padding:7px 9px;min-width:0}
.lv .lv-kv b{display:block;font-size:11px;color:var(--ink2);font-weight:400;margin-bottom:2px}
.lv .lv-kv span{font-family:var(--f-num,ui-monospace,monospace);font-size:13.5px;white-space:nowrap}
.lv table.lv-book{width:100%;border-collapse:collapse;font-family:var(--f-num,ui-monospace,monospace);font-size:12.5px}
.lv table.lv-book td{padding:2px 6px}.lv table.lv-book td:last-child{text-align:right;color:var(--ink2)}
.lv table.lv-book tr.sep td{border-top:1px dashed var(--line);padding:0;height:4px}
.lv .lv-ch{width:100%;height:300px}.lv .lv-ch.s{height:240px}
.lv .lv-row{display:grid;grid-template-columns:minmax(0,1fr) minmax(0,1fr);gap:var(--lv-gap);margin-top:var(--lv-gap)}
.lv .lv-row3{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:var(--lv-gap);margin-top:var(--lv-gap)}
.lv .lv-box{border:1px solid var(--line);border-radius:8px;padding:10px 12px;min-width:0;background:var(--panel)}
.lv .lv-box h4{margin:0 0 6px;font-size:13px;font-weight:600}
.lv .lv-box h4 small{font-weight:400;color:var(--ink2);margin-left:6px}
.lv .lv-flow{display:grid;grid-template-columns:1fr 1fr;gap:6px;font-size:13px}
.lv .lv-flow div{display:flex;justify-content:space-between;gap:6px}.lv .lv-flow b{font-weight:400;color:var(--ink2)}
.lv .lv-idx{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:var(--lv-gap);margin-top:var(--lv-gap)}
.lv .lv-idx .lv-box{padding:8px 10px}.lv .lv-idx .nm{font-size:12px;color:var(--ink2)}
.lv .lv-idx .px{font-family:var(--f-num,ui-monospace,monospace);font-size:16px;font-weight:600}
.lv .lv-idx .sp{height:56px;margin-top:4px}
.lv ul.lv-ind{list-style:none;margin:0;padding:0;font-size:12.5px}.lv ul.lv-ind li{display:flex;justify-content:space-between;padding:2px 0}
.lv .lv-note{font-size:11.5px;color:var(--ink2);margin-top:8px;line-height:1.5}
.lv .lv-up{color:var(--up)}.lv .lv-dn{color:var(--down)}
@media (max-width:900px){.lv .lv-top,.lv .lv-row{grid-template-columns:1fr}.lv .lv-row3{grid-template-columns:1fr}.lv .lv-idx{grid-template-columns:1fr 1fr}.lv .lv-kv{grid-template-columns:repeat(3,minmax(0,1fr))}}
@media (max-width:520px){.lv .lv-px{font-size:28px}.lv .lv-ch{height:260px}.lv .lv-time{margin-left:0;width:100%}}`;
  if (!document.getElementById("lv-style")){ const st = document.createElement("style"); st.id = "lv-style"; st.textContent = STYLE; document.head.appendChild(st); }

  let el = null, cur = null, charts = [], timer = null, busy = false, lastData = null, opts = {};
  // 研判页用“个股卡”模式：上半部换成与统计页弹窗相同的 StockCard（多周期 K 线 + 筹码峰 + 行情/五档），资金及以下照旧
  const CARD_MK = {"A股": "cn", "纳斯达克": "us", "道琼斯": "us", "纽交所": "us", "美股": "us"};
  const cardMode = () => opts.card && window.StockCard && CARD_MK[cur.market];

  function tradingNow(){   // 北京时间工作日 9:15–15:05
    const bj = new Date(Date.now() + (new Date().getTimezoneOffset() + 480) * 60000);
    const d = bj.getDay(), m = bj.getHours() * 60 + bj.getMinutes();
    return d >= 1 && d <= 5 && m >= 555 && m <= 905;
  }
  function axis(){ return {axisLine:{lineStyle:{color:css("--line")}}, axisLabel:{color:css("--ink2"), fontSize:10.5}, splitLine:{lineStyle:{color:css("--soft") || css("--line")}}}; }
  function mk(id){ const n = el.querySelector("#" + id); if (!n || !window.echarts) return null; const c = echarts.init(n); charts.push(c); return c; }
  function ma(arr, n){ return arr.map((_, i) => i < n - 1 ? null : +(arr.slice(i - n + 1, i + 1).reduce((a, b) => a + b, 0) / n).toFixed(3)); }

  function render(d){
    charts.forEach(c => c.dispose()); charts = [];
    const q = d.quote, up = css("--up"), dn = css("--down"), ink2 = css("--ink2"), acc = css("--accent") || "#2f7fd6";
    const isA = !!d.flow;
    const lim = q.at_limit === "up" ? `<span class="lv-tag">涨停</span>` : q.at_limit === "down" ? `<span class="lv-tag dn">跌停</span>` : "";
    const kv = [["今开", num(q.open)], ["昨收", num(q.prev_close)], ["最高", num(q.high)], ["最低", num(q.low)],
      ["涨停价", num(q.limit_up)], ["跌停价", num(q.limit_down)], ["换手率", q.turnover_rate == null ? "—" : num(q.turnover_rate) + "%"],
      ["量比", num(q.vol_ratio)], ["振幅", q.amplitude == null ? "—" : num(q.amplitude) + "%"], ["成交量", big(q.volume) + (isA ? " 手" : "")],
      ["成交额", isA ? num(q.amount) + " 亿" : big(q.amount)], ["均价", num(q.avg_price)],
      ["市盈率", num(q.pe)], ["市净率", num(q.pb)], ["总市值", q.mcap == null ? "—" : num(q.mcap, 0) + " 亿"],
      ["流通市值", q.float_mcap == null ? "—" : num(q.float_mcap, 0) + " 亿"], ["外盘", big(q.outer)], ["内盘", big(q.inner)]];
    const book = q.asks.slice().reverse().map((a, i) => `<tr><td>卖${5 - i}</td><td>${num(a[0])}</td><td>${big(a[1])}</td></tr>`).join("") +
      `<tr class="sep"><td colspan="3"></td></tr>` + q.bids.map((b, i) => `<tr><td>买${i + 1}</td><td>${num(b[0])}</td><td>${big(b[1])}</td></tr>`).join("");
    const f = d.flow || {}, t = f.today, o = f.orders, mf = d.market_flow;
    const head = `
      <div class="lv-head"><div class="lv-name">${esc(q.name)}<small>${esc(q.code)} · ${esc(d.market)}</small>${lim}</div>
        <div class="lv-px ${q.chg >= 0 ? 'lv-up' : 'lv-dn'}">${num(q.price)}</div>
        <div class="lv-chg">${sgn(q.chg_amt)} &nbsp; ${sgn(q.chg, 2, "%")}</div>
        <div class="lv-time">行情时间 ${esc(q.time)} · ${tradingNow() ? "交易中，15 秒自动刷新" : "非交易时段"}<button type="button" data-lv="refresh">刷新</button></div></div>
      <div class="lv-top"><div class="lv-kv">${kv.map(([k, v]) => `<div><b>${k}</b><span>${v}</span></div>`).join("")}</div>
        <div class="lv-box"><h4>五档盘口</h4><table class="lv-book">${book}</table></div></div>
      <div class="lv-row"><div class="lv-box"><h4>分时走势<small>${esc(String(d.minute.date || "").replace(/^(\d{4})(\d{2})(\d{2})$/, "$1-$2-$3"))}</small></h4><div class="lv-ch" id="lv-min"></div></div>
        <div class="lv-box"><h4>日K线<small>前复权 · 近 ${d.kline.length} 日 · MA5/10/20</small></h4><div class="lv-ch" id="lv-k"></div></div></div>`;
    const rest = `
      ${isA ? `<div class="lv-row3">
        <div class="lv-box"><h4>今日资金流向<small>主力 = 超大单 + 大单</small></h4>
          ${t ? `<div class="lv-flow"><div><b>主力净流入</b>${yi(t.mainNetIn)}</div><div><b>散户净流入</b>${yi(t.retailNetIn)}</div>
            <div><b>主力流入</b><span>${num(t.mainIn)} 亿</span></div><div><b>主力流出</b><span>${num(t.mainOut)} 亿</span></div></div>` : `<div class="lv-note">暂无今日资金数据</div>`}
          <div class="lv-ch s" id="lv-ord" style="height:170px;margin-top:6px"></div>
          <div class="lv-note">分单资金：按单笔成交额划分的超大单 / 大单 / 中单 / 小单净流入。A 股没有“暗盘”交易，通常说的“暗盘资金”指大单、超大单这类机构资金，就看这里。</div></div>
        <div class="lv-box"><h4>资金分时走势<small>累计净流入（亿）</small></h4><div class="lv-ch s" id="lv-ftr"></div></div>
        <div class="lv-box"><h4>近期主力净流入<small>近 30 个交易日（亿）</small></h4><div class="lv-ch s" id="lv-fhist"></div></div></div>` : ""}
      <div class="lv-idx">${d.indices.map((x, i) => `<div class="lv-box"><div class="nm">${esc(x.name)}</div>
        <div class="px ${x.chg >= 0 ? 'lv-up' : 'lv-dn'}">${num(x.price)} <span style="font-size:12px">${sgn(x.chg, 2, "%")}</span></div>
        <div class="sp" id="lv-ix${i}"></div></div>`).join("")}</div>
      ${mf ? `<div class="lv-row"><div class="lv-box"><h4>大盘资金流向<small>申万一级行业主力资金合计</small></h4>
          <div class="lv-flow"><div><b>今日主力净流入</b>${yi(mf.main)}</div><div><b>近 5 日</b>${yi(mf.main5)}</div></div>
          <div class="lv-ch s" id="lv-mf" style="height:200px"></div></div>
        <div class="lv-box"><h4>行业资金<small>流入 / 流出前五（亿）</small></h4><div class="lv-row" style="margin-top:0">
          <ul class="lv-ind">${mf.top_in.map(x => `<li><span>${esc(x.name)} ${sgn(x.zdf, 2, "%")}</span>${yi(x.flow)}</li>`).join("")}</ul>
          <ul class="lv-ind">${mf.top_out.map(x => `<li><span>${esc(x.name)} ${sgn(x.zdf, 2, "%")}</span>${yi(x.flow)}</li>`).join("")}</ul></div></div></div>` : ""}
      <div class="lv-note">数据：腾讯行情与资金流（实时，可能有几秒延迟）。仅供学习研究，不构成投资建议。</div>`;
    if (cardMode()) {      // 个股卡只在换股时挂一次（保留用户选的周期和缩放），下面的资金等每次刷新重画
      let host = el.querySelector(".lv-cardslot"), restEl = el.querySelector(".lv-restslot");
      if (!host || !restEl) { el.innerHTML = `<div class="lv"><div class="lv-cardslot"></div><div class="lv-restslot"></div></div>`;
        host = el.querySelector(".lv-cardslot"); restEl = el.querySelector(".lv-restslot"); }
      const key = cur.code + "|" + cur.market;
      if (host.dataset.key !== key) { host.dataset.key = key; StockCard.mount(host, {code: cur.code, market: CARD_MK[cur.market], name: q.name}); }
      restEl.innerHTML = rest;
    } else el.innerHTML = `<div class="lv">${head}${rest}</div>`;
    const rb = el.querySelector('[data-lv="refresh"]'); if (rb) rb.onclick = () => load(true);

    // 分时：价格 + 均价 + 成交量，纵轴以昨收为中心
    const mr = d.minute.rows, pc = q.prev_close || (mr[0] && mr[0][1]);
    const span = Math.max(...mr.map(r => Math.abs(r[1] - pc)), pc * 0.01) * 1.08;
    const cm = mk("lv-min");
    if (cm) cm.setOption({animation:false, grid:[{left:58,right:52,top:10,height:"62%"},{left:58,right:52,top:"78%",bottom:22}],
      tooltip:{trigger:"axis", formatter:ps => { const r = mr[ps[0].dataIndex]; return `${r[0]}<br>价格 ${num(r[1])}（${(r[1] / pc * 100 - 100).toFixed(2)}%）<br>均价 ${num(r[2])}<br>成交 ${big(r[3])}`; }},
      axisPointer:{link:[{xAxisIndex:"all"}]},
      xAxis:[{type:"category",data:mr.map(r => r[0]),...axis(),axisLabel:{show:false}},{type:"category",gridIndex:1,data:mr.map(r => r[0]),...axis(),axisLabel:{color:ink2,fontSize:10.5,interval:59}}],
      yAxis:[{min:+(pc - span).toFixed(2), max:+(pc + span).toFixed(2), ...axis(), axisLabel:{color:ink2,fontSize:10.5,formatter:v => num(v)}},
             {gridIndex:1,...axis(),axisLabel:{show:false},splitLine:{show:false}}],
      series:[{name:"价格",type:"line",data:mr.map(r => r[1]),showSymbol:false,lineStyle:{width:1.4,color:acc},
          areaStyle:{color:acc,opacity:.08}, markLine:{silent:true,symbol:"none",data:[{yAxis:pc}],lineStyle:{color:ink2,type:"dashed"},label:{formatter:"昨收",color:ink2,fontSize:10}}},
        {name:"均价",type:"line",data:mr.map(r => r[2]),showSymbol:false,lineStyle:{width:1,color:"#e0a32e"}},
        {name:"成交量",type:"bar",xAxisIndex:1,yAxisIndex:1,data:mr.map((r, i) => ({value:r[3], itemStyle:{color:(i && r[1] < mr[i - 1][1]) ? dn : up}}))}]});

    // 日K + 均线 + 成交量
    const K = d.kline, cl = K.map(r => r[2]);
    const ck = mk("lv-k");
    if (ck) ck.setOption({animation:false, grid:[{left:58,right:16,top:10,height:"62%"},{left:58,right:16,top:"78%",bottom:22}],
      tooltip:{trigger:"axis",axisPointer:{type:"cross"}}, axisPointer:{link:[{xAxisIndex:"all"}]},
      xAxis:[{type:"category",data:K.map(r => r[0]),...axis(),axisLabel:{show:false}},{type:"category",gridIndex:1,data:K.map(r => r[0].slice(5)),...axis()}],
      yAxis:[{scale:true,...axis()},{gridIndex:1,...axis(),axisLabel:{show:false},splitLine:{show:false}}],
      dataZoom:[{type:"inside",xAxisIndex:[0,1],start:K.length > 60 ? 40 : 0}],
      series:[{name:"K线",type:"candlestick",data:K.map(r => [r[1], r[2], r[4], r[3]]),itemStyle:{color:up,color0:dn,borderColor:up,borderColor0:dn}},
        ...[[5,"#e0a32e"],[10,"#8a6dc9"],[20,acc]].map(([n, c]) => ({name:"MA" + n,type:"line",data:ma(cl, n),showSymbol:false,lineStyle:{width:1,color:c}})),
        {name:"成交量",type:"bar",xAxisIndex:1,yAxisIndex:1,data:K.map(r => ({value:r[5], itemStyle:{color:r[2] >= r[1] ? up : dn}}))}]});

    if (isA){
      const bar = (id, labels, vals, h) => { const c = mk(id); if (c) c.setOption({animation:false, grid:{left:46,right:10,top:8,bottom:22},
        tooltip:{trigger:"axis",valueFormatter:v => num(v) + " 亿"}, xAxis:{type:"category",data:labels,...axis()}, yAxis:{...axis()},
        series:[{type:"bar",data:vals.map(v => ({value:v, itemStyle:{color:v >= 0 ? up : dn}})),barMaxWidth:28}]}); };
      if (o) bar("lv-ord", ["超大单","大单","中单","小单"], [o.super, o.big, o.normal, o.small]);
      const tr = f.trend || [], cf = mk("lv-ftr");
      if (cf) cf.setOption({animation:false, grid:{left:46,right:10,top:28,bottom:22}, legend:{top:0,textStyle:{color:ink2,fontSize:10.5},itemWidth:12},
        tooltip:{trigger:"axis",valueFormatter:v => num(v) + " 亿"}, xAxis:{type:"category",data:tr.map(r => r[0]),...axis(),axisLabel:{color:ink2,fontSize:10.5,interval:59}},
        yAxis:{...axis()}, series:[["主力",1,up],["散户",2,dn],["超大单",3,"#e0a32e"],["大单",4,"#8a6dc9"]].map(([n, i, c]) =>
          ({name:n,type:"line",data:tr.map(r => r[i]),showSymbol:false,lineStyle:{width:n === "主力" || n === "散户" ? 1.6 : 1,color:c},itemStyle:{color:c}}))});
      const h = f.history || [];
      bar("lv-fhist", h.map(r => r[0].slice(5)), h.map(r => r[1]));
    }
    d.indices.forEach((x, i) => { const c = mk("lv-ix" + i); if (!c || !x.minute.length) return;
      const col = x.chg >= 0 ? up : dn;
      c.setOption({animation:false, grid:{left:0,right:0,top:2,bottom:2}, xAxis:{type:"category",show:false,data:x.minute.map(r => r[0])},
        yAxis:{show:false,scale:true}, tooltip:{trigger:"axis",formatter:ps => `${ps[0].name} ${num(ps[0].value)}`},
        series:[{type:"line",data:x.minute.map(r => r[1]),showSymbol:false,lineStyle:{width:1.2,color:col},areaStyle:{color:col,opacity:.08},
          markLine:x.prev_close ? {silent:true,symbol:"none",data:[{yAxis:x.prev_close}],lineStyle:{color:ink2,type:"dashed",width:.8},label:{show:false}} : undefined}]}); });
    if (mf){ const all = [...mf.top_in, ...mf.top_out.slice().reverse()];
      const c = mk("lv-mf"); if (c) c.setOption({animation:false, grid:{left:76,right:14,top:6,bottom:20}, tooltip:{trigger:"axis",valueFormatter:v => num(v) + " 亿"},
        xAxis:{type:"value",...axis()}, yAxis:{type:"category",data:all.map(x => x.name),inverse:true,...axis()},
        series:[{type:"bar",data:all.map(x => ({value:x.flow, itemStyle:{color:x.flow >= 0 ? up : dn}})),barMaxWidth:14}]}); }
  }

  async function load(force){
    // busy 记的是“正在取哪只”：同一只不重复取；换了股票照样去取，旧请求回来时丢掉（不然换股后会一直停在“正在取”）
    if (!el || !cur) return;
    const key = cur.code + "|" + cur.market;
    if (busy === key) return;
    busy = key;
    try{
      const r = await fetch(`/api/live?code=${encodeURIComponent(cur.code)}&market=${encodeURIComponent(cur.market)}${force ? "&_=" + Date.now() : ""}`);
      const d = await r.json();
      if (key !== cur.code + "|" + cur.market) return;
      if (!r.ok) throw new Error(d.error || "实时行情暂时取不到");
      lastData = d; render(d);
    }catch(e){ if (!lastData && key === cur.code + "|" + cur.market) el.innerHTML = `<div class="lv"><div class="lv-note">实时行情：${esc(e.message)}</div></div>`; }
    finally{ if (busy === key) busy = false; }
  }

  window.LivePanel = {
    mount(container, code, market, o){
      el = container; opts = o || {}; const same = cur && cur.code === code && cur.market === market;
      cur = {code, market}; if (!same){ lastData = null; el.innerHTML = `<div class="lv"><div class="lv-note">正在取实时行情…</div></div>`; }
      load(); clearInterval(timer);
      timer = setInterval(() => { if (!document.hidden && tradingNow()) load(); }, 15000);
    },
    rerender(){ if (lastData) render(lastData); },
    resize(){ charts.forEach(c => c.resize()); }
  };
  window.addEventListener("resize", () => charts.forEach(c => c.resize()));
})();
