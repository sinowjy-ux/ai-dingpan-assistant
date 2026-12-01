import AppKit
import SwiftUI

// MARK: - 个股信息窗口（与网页版 static/stockcard.js 同一布局）
// 独立窗口：可拖动、拖边缩放、放大/缩小/全屏。
// 上半部：K 线区（分时 / 5日 / 10日 / 日K / 周K / 月K / 年K，滚轮或捏合缩放、拖动平移，成交量和 MACD 同步）｜ 筹码峰 ｜ 行情 + 筹码分布 + 五档；
// 入选以来涨跌；下半部：近 7 个交易日表。

struct CardItem: Identifiable, Equatable {
    var id: String { "\(market)|\(code)|\(date)|\(time)|\(price ?? 0)" }
    let code: String, market: String, name: String, date: String
    let price: Double?
    let time: String
    let label: String
}

/// 个股窗口：每次双击复用同一个窗口（换成新的股票），大小和位置自动记住
@MainActor
enum CardWindow {
    static var win: NSWindow?
    static func show(_ item: CardItem) {
        let view = StockCardSheet(item: item)
        if let w = win {
            w.contentViewController = NSHostingController(rootView: view)
            w.title = "\(item.name) \(item.code)"
            w.makeKeyAndOrderFront(nil)
            return
        }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1320, height: 880),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        w.contentViewController = NSHostingController(rootView: view)
        w.title = "\(item.name) \(item.code)"
        w.minSize = NSSize(width: 900, height: 600)
        w.isReleasedWhenClosed = false
        w.collectionBehavior = [.fullScreenPrimary]
        w.setContentSize(NSSize(width: 1320, height: 880))
        w.center()
        w.setFrameAutosaveName("AIDP.StockCardWindow")
        win = w
        w.makeKeyAndOrderFront(nil)
    }
    static func scale(_ f: CGFloat) {
        guard let w = win, !w.styleMask.contains(.fullScreen), let sc = w.screen?.visibleFrame else { return }
        var r = w.frame
        let nw = max(w.minSize.width, min(sc.width, r.width * f)), nh = max(w.minSize.height, min(sc.height, r.height * f))
        r.origin.x = max(sc.minX, min(sc.maxX - nw, r.midX - nw / 2)); r.origin.y = max(sc.minY, min(sc.maxY - nh, r.midY - nh / 2))
        r.size = NSSize(width: nw, height: nh)
        w.setFrame(r, display: true, animate: true)
    }
    static func toggleFull() { win?.toggleFullScreen(nil) }
    static func close() { win?.close() }
}

private let MA_COLORS: [(String, Color)] = [("5", Theme.ink), ("10", Color(hex: "#F5C451")), ("20", Color(hex: "#F472B6")),
                                             ("30", Color(hex: "#3CC48A")), ("60", Color(hex: "#60A5FA"))]
private let PERIODS: [(String, String)] = [("min", "分时"), ("5d", "5日"), ("10d", "10日"), ("day", "日K"), ("week", "周K"), ("month", "月K"), ("year", "年K")]

private func fx(_ v: Double?, _ d: Int = 2) -> String { v.map { String(format: "%.\(d)f", $0) } ?? "—" }
private func sx(_ v: Double?, _ d: Int = 2) -> String { v.map { ($0 > 0 ? "+" : "") + String(format: "%.\(d)f", $0) } ?? "—" }
private func volText(_ v: Double?) -> String {
    guard let v else { return "—" }
    return v >= 1e8 ? String(format: "%.2f亿", v / 1e8) : (v >= 1e4 ? String(format: "%.2f万", v / 1e4) : String(Int(v)))
}

/// K 线区可见窗口：e = 最右一根的下标，len = 可见根数，N = 总槽位（分时按整天 242 槽）
struct KView: Equatable { var N: Int; var e: Int; var len: Int }

/// 共用价格坐标：K 线和筹码峰对齐（toolbar 之下）
struct PriceScale {
    let lo: Double, hi: Double, top: CGFloat, bottom: CGFloat
    func y(_ v: Double) -> CGFloat { top + (bottom - top) * CGFloat(1 - (v - lo) / (hi - lo)) }
}

private let TOOLBAR_H: CGFloat = 32

struct StockCardSheet: View {
    let item: CardItem
    @State var d: JV = .null
    @State var err: String?
    @State var hover: Int?
    @AppStorage("sc_period") var period = "day"
    @State var series: [String: JV] = [:]
    @State var serr: [String: String] = [:]
    @State var views: [String: KView] = [:]

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if !d["since"].isNull { since }
            if d.isNull {
                Spacer(); Text(err ?? "加载行情…").foregroundColor(Theme.dim); Spacer()
            } else {
                GeometryReader { g in
                    let S = series[period] ?? .null, v = views[period]
                    let chartH = g.size.height - TOOLBAR_H
                    let ps = scale(S, v, chartH)
                    HStack(spacing: 0) {
                        VStack(spacing: 0) {
                            toolbar
                            Divider()
                            if let ps, let v {
                                KChart(d: d, S: S, period: period, view: v, ps: ps, hover: $hover,
                                       onView: { views[period] = $0 })
                            } else {
                                Spacer(); Text(serr[period] ?? "加载\(PERIODS.first { $0.0 == period }?.1 ?? "")…").foregroundColor(Theme.dim).frame(maxWidth: .infinity); Spacer()
                            }
                        }
                        .frame(maxWidth: .infinity)
                        Divider()
                        ChipPeak(d: d, ps: ps).frame(width: 110)
                        Divider()
                        ScrollView { QuotePanel(d: d).padding(.horizontal, 12).padding(.vertical, 8) }.frame(width: 290)
                    }
                }
                Divider()
                DaysTable(d: d, entry: item.date).frame(height: 236)
            }
        }
        .frame(minWidth: 900, minHeight: 600)
        .background(Theme.panel)
        .task(id: item.id) {
            await load()
            while !Task.isCancelled {        // 盘中 15 秒刷新一次
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                if d["live"].bool {
                    await load()
                    if period == "min" || period == "day" { series[period] = nil; await loadSeries(period) }
                }
            }
        }
        .task(id: period) {
            await loadSeries(period)
            for p in ["min", "5d", "week", "month", "day"] where series[p] == nil { await loadSeries(p) }   // 预取常用周期，切换时立刻显示
        }
        .onReceive(NotificationCenter.default.publisher(for: .init("AIDP.cardZoom"))) { n in   // 录屏脚本驱动缩放
            if let f = n.object as? Double { f == 0 ? resetView() : zoom(f) }
        }
    }

    func load() async {
        var c = URLComponents(); c.path = "/api/db/stock"
        c.queryItems = [.init(name: "code", value: item.code), .init(name: "market", value: item.market), .init(name: "date", value: item.date),
                        .init(name: "price", value: item.price.map { String($0) } ?? ""), .init(name: "time", value: item.time)]
        do { d = try await Backend.shared.get(c.string ?? "", JV.self, timeout: 30); err = nil }
        catch { err = "取行情失败：" + error.localizedDescription }
    }

    func loadSeries(_ p: String) async {
        if series[p] != nil { return }
        var c = URLComponents(); c.path = "/api/db/stock_series"
        c.queryItems = [.init(name: "code", value: item.code), .init(name: "market", value: item.market), .init(name: "period", value: p)]
        do {
            let S = try await Backend.shared.get(c.string ?? "", JV.self, timeout: 30)
            series[p] = S; serr[p] = nil
            let N = max(S["slots"].int, S["bars"].arr.count)
            if let old = views[p], old.N == N { return }
            let def = S["kind"].str == "line" ? N : min(N, p == "10d" ? 240 : 120)
            views[p] = KView(N: N, e: N - 1, len: def)
        } catch {
            if Task.isCancelled { return }     // 切周期时取消的预取，不算失败
            serr[p] = "取\(PERIODS.first { $0.0 == p }?.1 ?? "")失败：" + error.localizedDescription
        }
    }

    /// 当前可见范围的价格坐标（筹码峰也用它）
    func scale(_ S: JV, _ v: KView?, _ h: CGFloat) -> PriceScale? {
        guard let v, !S.isNull else { return nil }
        let bars = S["bars"].arr, avg = S["avg"].arr, line = S["kind"].str == "line"
        let st = max(0, v.e - v.len + 1), en = min(v.e, bars.count - 1)
        guard st <= en else { return nil }
        var lo = Double.infinity, hi = -Double.infinity
        for i in st...en {
            if let l = bars[i][4].num { lo = min(lo, l) }; if let hh = bars[i][3].num { hi = max(hi, hh) }
            if line, i < avg.count, let a = avg[i].num { lo = min(lo, a); hi = max(hi, a) }
        }
        if line, period == "min", let pc = S["prev_close"].num {   // 分时以昨收为中轴
            let m = max(hi - pc, pc - lo); lo = pc - m; hi = pc + m
        }
        if !lo.isFinite { lo = 0; hi = 1 }
        let pad = max((hi - lo) * 0.06, 0.01); lo -= pad; hi += pad
        return PriceScale(lo: lo, hi: hi, top: 24, bottom: h * 0.58)
    }

    var toolbar: some View {
        HStack(spacing: 8) {
            Picker("", selection: $period) { ForEach(PERIODS, id: \.0) { Text($0.1).tag($0.0) } }
                .pickerStyle(.segmented).labelsHidden().frame(width: 360)
            HStack(spacing: 4) {
                Button { zoom(0.7) } label: { Image(systemName: "plus.magnifyingglass") }.help("放大 K 线（也可滚轮 / 捏合）")
                Button { zoom(1.4) } label: { Image(systemName: "minus.magnifyingglass") }.help("缩小 K 线")
                Button("复位") { resetView() }.help("回到默认范围（也可双击图）")
            }
            .controlSize(.small)
            Spacer()
            Text("滚轮/捏合缩放 · 拖动平移").font(.system(size: 10.5)).foregroundColor(Theme.faint)
        }
        .padding(.horizontal, 8).frame(height: TOOLBAR_H)
    }

    func resetView() {
        guard let S = series[period] else { return }
        let N = max(S["slots"].int, S["bars"].arr.count)
        views[period] = KView(N: N, e: N - 1, len: S["kind"].str == "line" ? N : min(N, period == "10d" ? 240 : 120))
    }

    func zoom(_ f: Double, anchor: Int? = nil) {
        guard var v = views[period] else { return }
        let minLen = series[period]?["kind"].str == "line" ? 30 : 15
        let a = anchor ?? v.e, s0 = v.e - v.len + 1
        let len = max(minLen, min(v.N, Int((Double(v.len) * f).rounded())))
        let ratio = Double(a - s0) / Double(max(1, v.len - 1))
        var s = Int((Double(a) - ratio * Double(len - 1)).rounded()); s = max(0, min(v.N - len, s))
        v.len = len; v.e = s + len - 1; views[period] = v
    }

    var header: some View {
        let q = d["quote"]
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(d["name"].isNull ? item.name : d["name"].str).font(.system(size: 19, weight: .bold))
            Text(item.code).font(monoF(13)).foregroundColor(Theme.dim)
            if !q.isNull {
                Text(fx(q["price"].num)).font(monoF(22, .bold)).foregroundColor(Theme.up(q["chg"].num ?? 0))
                Text("\(sx(q["chg_amt"].num))  \(sx(q["chg"].num))%").font(monoF(13, .semibold)).foregroundColor(Theme.up(q["chg"].num ?? 0))
                if q["at_limit"].str == "up" { tag("涨停", Theme.red) } else if q["at_limit"].str == "down" { tag("跌停", Theme.green) }
                Text("\(d["live"].bool ? "盘中实时 · 15 秒刷新" : "收盘") · \(String(q["time"].str.dropFirst(5).prefix(11)))")
                    .font(.system(size: 11.5)).foregroundColor(Theme.dim)
            }
            Text(item.label).font(.system(size: 11.5)).foregroundColor(Theme.dim).lineLimit(1)
            Spacer()
            HStack(spacing: 4) {
                Button { CardWindow.scale(0.88) } label: { Image(systemName: "minus") }.help("缩小窗口")
                Button { CardWindow.scale(1.12) } label: { Image(systemName: "plus") }.help("放大窗口")
                Button { CardWindow.toggleFull() } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }.help("全屏 / 还原")
                Button { CardWindow.close() } label: { Image(systemName: "xmark") }.help("关闭 (Esc)").keyboardShortcut(.cancelAction)
            }
            .controlSize(.small)
        }
        .padding(.horizontal, 16).padding(.vertical, 9)
    }

    func tag(_ t: String, _ c: Color) -> some View {
        Text(t).font(.system(size: 10, weight: .bold)).foregroundColor(.white).padding(.horizontal, 5).background(RoundedRectangle(cornerRadius: 4).fill(c))
    }

    var since: some View {
        let s = d["since"], c = Theme.up(s["chg"].num ?? 0)
        return HStack(spacing: 14) {
            Text("入选 \(s["date"].str)\(s["time"].str.isEmpty ? "" : " " + s["time"].str) · 信号价 \(fx(s["price"].num))").font(monoF(13))
            Text("→ 现价 \(fx(s["now"].num))").font(monoF(13))
            Text("\(sx(s["chg_amt"].num)) 元").font(monoF(22, .heavy)).foregroundColor(c)
            Text("\(sx(s["chg"].num))%").font(monoF(22, .heavy)).foregroundColor(c)
            Text(s["days"].int > 0 ? "持有 \(s["days"].int) 个交易日" : "入选当天").font(.system(size: 11)).foregroundColor(Theme.dim)
                .padding(.horizontal, 8).overlay(Capsule().stroke(Theme.line))
            if let m = s["max_chg"].num {
                Text("此后最高 \(fx(s["high"].num))（\(sx(m))%）").font(.system(size: 11)).foregroundColor(Theme.dim)
                    .padding(.horizontal, 8).overlay(Capsule().stroke(Theme.line))
            }
            if d["live"].bool { tag("实时", Theme.red) }
            Spacer()
        }
        .padding(.horizontal, 16).padding(.vertical, 7).background(c.opacity(0.09))
    }
}

struct KChart: View {
    let d: JV, S: JV, period: String, view: KView, ps: PriceScale
    @Binding var hover: Int?
    let onView: (KView) -> Void
    @State private var dragStart: (x: CGFloat, e: Int)?
    @State private var pinchLen: Int?
    @State private var ref = KRef()

    var body: some View {
        GeometryReader { g in
            let bars = S["bars"].arr, line = S["kind"].str == "line", avg = S["avg"].arr
            let W = g.size.width, H = g.size.height, PR: CGFloat = 56
            let st = max(0, view.e - view.len + 1), en = min(view.e, bars.count - 1)
            let bw = (W - PR - 6) / CGFloat(view.len), X = { (i: Int) in 4 + bw * (CGFloat(i - st) + 0.5) }
            let vT = ps.bottom + 18, vH = H * 0.15, mT = vT + vH + 18, mH = H - mT - 16
            let idx = min(max(hover ?? en, st), en)
            let _ = ref.update(view: view, st: st, en: en, bw: bw, apply: { zoomTo($0, anchor: $1) })
            let md = S["macd"], hist = md["hist"].arr.map { $0.num }, dif = md["dif"].arr.map { $0.num }, dea = md["dea"].arr.map { $0.num }
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in
                    guard st <= en else { return }
                    let rng = st...en
                    let mxV = rng.compactMap { bars[$0][5].num }.max() ?? 1
                    let mm = max(1e-6, rng.map { i in [hist[safe: i], dif[safe: i], dea[safe: i]].compactMap { $0 ?? nil }.map(abs).max() ?? 0 }.max() ?? 1)
                    let MY = { (v: Double) in mT + mH / 2 - CGFloat(v / mm) * mH / 2 }
                    let VY = { (v: Double) in vT + vH * CGFloat(1 - v / max(mxV, 1)) }
                    let pc = S["prev_close"].num
                    for gI in 0...4 {   // 价格网格（分时另标涨跌幅）
                        let v = ps.lo + (ps.hi - ps.lo) * Double(gI) / 4, y = ps.y(v)
                        var p = Path(); p.move(to: .init(x: 0, y: y)); p.addLine(to: .init(x: W - PR, y: y))
                        ctx.stroke(p, with: .color(Theme.grid), style: .init(lineWidth: 1, dash: [2, 4]))
                        ctx.draw(Text(String(format: "%.2f", v)).font(.system(size: 10)).foregroundColor(Theme.dim), at: .init(x: W - PR + 4, y: y), anchor: .leading)
                        if period == "min", let pc, pc > 0 {
                            let r = (v / pc - 1) * 100
                            ctx.draw(Text(sx(r, 1) + "%").font(.system(size: 9)).foregroundColor(Theme.up(r)), at: .init(x: W - PR + 4, y: y + 11), anchor: .leading)
                        }
                    }
                    func poly(_ arr: [Double?], _ f: (Double) -> CGFloat) -> Path {
                        var p = Path(); var started = false
                        for i in rng where i < arr.count { guard let v = arr[i] else { continue }
                            let pt = CGPoint(x: X(i), y: f(v)); if started { p.addLine(to: pt) } else { p.move(to: pt); started = true } }
                        return p
                    }
                    for b in S["breaks"].arr.compactMap({ $0.num.map { Int($0) } }) where b > st && b <= en {   // 多日分隔
                        var p = Path(); p.move(to: .init(x: X(b) - bw / 2, y: ps.top)); p.addLine(to: .init(x: X(b) - bw / 2, y: mT + mH))
                        ctx.stroke(p, with: .color(Theme.line), lineWidth: 1)
                    }
                    if line {
                        let pr = poly(bars.map { $0[2].num }, ps.y)
                        var area = pr; area.addLine(to: .init(x: X(en), y: ps.bottom)); area.addLine(to: .init(x: X(st), y: ps.bottom)); area.closeSubpath()
                        ctx.fill(area, with: .color(Theme.blue.opacity(0.08)))
                        ctx.stroke(pr, with: .color(Theme.blue), lineWidth: 1.4)
                        ctx.stroke(poly(avg.map { $0.num }, ps.y), with: .color(Color(hex: "#E8B931")), lineWidth: 1.1)
                        if let pc, pc >= ps.lo, pc <= ps.hi {
                            var p = Path(); p.move(to: .init(x: 0, y: ps.y(pc))); p.addLine(to: .init(x: W - PR, y: ps.y(pc)))
                            ctx.stroke(p, with: .color(Theme.dim.opacity(0.7)), style: .init(lineWidth: 1, dash: [3, 3]))
                        }
                    } else {
                        for (n2, c) in MA_COLORS where !S["ma"][n2].isNull { ctx.stroke(poly(S["ma"][n2].arr.map { $0.num }, ps.y), with: .color(c), lineWidth: 1.1) }
                    }
                    for i in rng {
                        let r = bars[i], x = X(i), w = max(1, bw * 0.7)
                        guard let o = r[1].num, let c = r[2].num, let h = r[3].num, let l = r[4].num else { continue }
                        let up = line ? (i == 0 || c >= (bars[i - 1][2].num ?? c)) : c >= o, col = up ? Theme.red : Theme.green
                        if !line {
                            var wick = Path(); wick.move(to: .init(x: x, y: ps.y(h))); wick.addLine(to: .init(x: x, y: ps.y(l)))
                            ctx.stroke(wick, with: .color(col), lineWidth: 1)
                            let body = CGRect(x: x - w / 2, y: ps.y(max(o, c)), width: w, height: max(1, abs(ps.y(o) - ps.y(c))))
                            if up { ctx.fill(Path(body), with: .color(Theme.panel)); ctx.stroke(Path(body), with: .color(col), lineWidth: 1) }
                            else { ctx.fill(Path(body), with: .color(col)) }
                        }
                        let vy = VY(r[5].num ?? 0)
                        ctx.fill(Path(CGRect(x: x - w / 2, y: vy, width: w, height: vT + vH - vy)), with: .color(col.opacity(0.75)))
                        if let hv = hist[safe: i] ?? nil {
                            var hp = Path(); hp.move(to: .init(x: x, y: MY(0))); hp.addLine(to: .init(x: x, y: MY(hv)))
                            ctx.stroke(hp, with: .color(hv >= 0 ? Theme.red : Theme.green), lineWidth: max(1, bw * 0.4))
                        }
                    }
                    ctx.stroke(poly(dif, MY), with: .color(Theme.ink), lineWidth: 1.1)
                    ctx.stroke(poly(dea, MY), with: .color(Color(hex: "#F5C451")), lineWidth: 1.1)
                    func hline(_ v: Double?, _ c: Color, _ t: String, dy: CGFloat = 0) {
                        guard let v, v >= ps.lo, v <= ps.hi else { return }
                        var p = Path(); p.move(to: .init(x: 0, y: ps.y(v))); p.addLine(to: .init(x: W - PR, y: ps.y(v)))
                        ctx.stroke(p, with: .color(c), style: .init(lineWidth: 1, dash: [4, 3]))
                        ctx.draw(Text(t).font(.system(size: 10, weight: .bold)).foregroundColor(c), at: .init(x: W - PR + 4, y: ps.y(v) + dy), anchor: .leading)
                    }
                    // 信号价和成本很接近时，两个标签上下错开，不重叠
                    let sp = d["since"]["price"].num, cp = d["chips"]["avg_cost"].num
                    let near = sp != nil && cp != nil && abs(ps.y(sp!) - ps.y(cp!)) < 12
                    hline(sp, Theme.blue, "信号", dy: near ? (sp! >= cp! ? -5 : 5) : 0)
                    hline(cp, Theme.gold, "成本", dy: near ? (cp! > sp! ? -5 : 5) : 0)
                    // 入选竖线：标签放在 K 线区底部、竖线内侧，不和右上角价格刻度重叠
                    if let si = sinceIndex(bars), si >= st, si <= en {
                        let x = X(si), right = x > W - PR - 40
                        var p = Path(); p.move(to: .init(x: x, y: ps.top)); p.addLine(to: .init(x: x, y: mT + mH))
                        ctx.stroke(p, with: .color(Theme.blue.opacity(0.7)), style: .init(lineWidth: 1, dash: [3, 3]))
                        ctx.draw(Text("入选").font(.system(size: 10, weight: .bold)).foregroundColor(Theme.blue),
                                 at: .init(x: right ? x - 4 : x + 4, y: ps.bottom - 8), anchor: right ? .trailing : .leading)
                    }
                    for y in [vT - 6, mT - 6] { var p = Path(); p.move(to: .init(x: 0, y: y)); p.addLine(to: .init(x: W, y: y)); ctx.stroke(p, with: .color(Theme.line), lineWidth: 1) }
                    if hover != nil {
                        var p = Path(); p.move(to: .init(x: X(idx), y: ps.top)); p.addLine(to: .init(x: X(idx), y: mT + mH))
                        ctx.stroke(p, with: .color(Theme.dim), style: .init(lineWidth: 1, dash: [2, 2]))
                    }
                    ctx.draw(Text("成交量 \(volText(bars[idx][5].num))").font(.system(size: 10.5)).foregroundColor(Theme.dim), at: .init(x: 6, y: vT + 6), anchor: .leading)
                    ctx.draw(Text("MACD(12,26,9)  DIF \(fx(dif[safe: idx] ?? nil, 3))  DEA \(fx(dea[safe: idx] ?? nil, 3))  MACD \(fx(hist[safe: idx] ?? nil, 3))")
                        .font(.system(size: 10.5)).foregroundColor(Theme.dim), at: .init(x: 6, y: mT + 6), anchor: .leading)
                    ctx.draw(Text(bars[st][0].str).font(.system(size: 9.5)).foregroundColor(Theme.faint), at: .init(x: 4, y: H - 6), anchor: .leading)
                    let endLabel = period == "min" && S["slots"].int > 0 ? (S["market"].str == "us" ? "16:00" : "15:00") : bars[en][0].str
                    ctx.draw(Text(endLabel).font(.system(size: 9.5)).foregroundColor(Theme.faint), at: .init(x: W - PR - 4, y: H - 6), anchor: .trailing)
                }
                legend(bars, avg, idx, line).font(monoF(10.5)).padding(.leading, 8).padding(.top, 4)
            }
            .contentShape(Rectangle())
            .onContinuousHover { ph in
                switch ph {
                case .active(let p): ref.hovering = true; ref.lastX = p.x
                    if dragStart == nil { hover = max(st, min(en, st + Int((p.x - 4) / bw))) }
                case .ended: ref.hovering = false; hover = nil
                }
            }
            .gesture(DragGesture(minimumDistance: 3)
                .onChanged { gv in
                    if dragStart == nil { dragStart = (gv.startLocation.x, view.e) }
                    guard let ds = dragStart else { return }
                    let k = Int(((ds.x - gv.location.x) / bw).rounded())
                    let ne = max(view.len - 1, min(view.N - 1, ds.e + k))
                    if ne != view.e { var v = view; v.e = ne; onView(v) }
                }
                .onEnded { _ in dragStart = nil })
            .simultaneousGesture(MagnifyGesture()
                .onChanged { m in
                    if pinchLen == nil { pinchLen = view.len }
                    zoomTo(Int(Double(pinchLen ?? view.len) / Double(m.magnification)), anchor: hover ?? en)
                }
                .onEnded { _ in pinchLen = nil })
            .onTapGesture(count: 2) { zoomTo(-1, anchor: en) }
            .onAppear {     // 鼠标滚轮缩放：SwiftUI 没有滚轮事件，用本地事件监听，鼠标在图上时才处理（状态从 ref 取最新值）
                let r = ref
                r.monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { e in
                    guard r.hovering, let v = r.view, abs(e.scrollingDeltaY) > abs(e.scrollingDeltaX), e.scrollingDeltaY != 0 else { return e }
                    let a = max(r.st, min(r.en, r.st + Int((r.lastX - 4) / r.bw)))
                    r.apply?(Int(Double(v.len) * (e.scrollingDeltaY > 0 ? 0.88 : 1.14)), a)
                    return nil
                }
            }
            .onDisappear { if let m = ref.monitor { NSEvent.removeMonitor(m) }; ref.monitor = nil }
        }
    }

    func zoomTo(_ len0: Int, anchor: Int) {
        var v = view
        let minLen = S["kind"].str == "line" ? 30 : 15
        let len = len0 < 0 ? (S["kind"].str == "line" ? v.N : min(v.N, period == "10d" ? 240 : 120)) : max(minLen, min(v.N, len0))
        if len0 < 0 { v.e = v.N - 1; v.len = len; onView(v); return }
        let s0 = v.e - v.len + 1, ratio = Double(anchor - s0) / Double(max(1, v.len - 1))
        var s = Int((Double(anchor) - ratio * Double(len - 1)).rounded()); s = max(0, min(v.N - len, s))
        v.len = len; v.e = s + len - 1
        if v != view { onView(v) }
    }

    func sinceIndex(_ bars: [JV]) -> Int? {
        let s = d["since"]; guard !s.isNull else { return nil }
        let date = s["date"].str, t = String(s["time"].str.prefix(5)), md = String(date.dropFirst(5))
        switch period {
        case "day": return bars.firstIndex { $0[0].str == date }
        case "week", "month": return bars.firstIndex { $0[0].str >= date }
        case "year": return bars.firstIndex { $0[0].str == String(date.prefix(4)) }
        case "min": return d["today"].str == date && !t.isEmpty ? bars.firstIndex { $0[0].str >= t } : nil
        default: return bars.firstIndex { $0[0].str.hasPrefix(md) && (t.isEmpty || String($0[0].str.dropFirst(6)) >= t) }
        }
    }

    @ViewBuilder func legend(_ bars: [JV], _ avg: [JV], _ i: Int, _ line: Bool) -> some View {
        let name = ["min": "分时", "5d": "5日分时", "10d": "10日 · 5分钟K", "day": "日K（前复权）", "week": "周K（前复权）", "month": "月K（前复权）", "year": "年K（前复权）"][period] ?? ""
        HStack(spacing: 8) {
            Text(name).foregroundColor(Theme.dim)
            if line {
                Text("价 \(fx(bars[i][2].num))").foregroundColor(Theme.blue)
                Text("均价 \(fx(i < avg.count ? avg[i].num : nil))").foregroundColor(Color(hex: "#E8B931"))
            } else {
                ForEach(MA_COLORS.filter { !S["ma"][$0.0].isNull }, id: \.0) { n2, c in Text("MA\(n2) \(fx(S["ma"][n2][i].num))").foregroundColor(c) }
            }
            if hover != nil {
                let b = bars[i], base = (period == "min" ? S["prev_close"].num : nil) ?? (i > 0 ? bars[i - 1][2].num : b[1].num) ?? 0
                let ch = base > 0 ? ((b[2].num ?? 0) / base - 1) * 100 : 0
                Text(line ? "\(b[0].str) 价\(fx(b[2].num)) 量\(volText(b[5].num))"
                          : "\(b[0].str) 开\(fx(b[1].num)) 高\(fx(b[3].num)) 低\(fx(b[4].num)) 收\(fx(b[2].num))").foregroundColor(Theme.ink)
                Text("\(sx(ch))%").foregroundColor(Theme.up(ch))
            }
        }
    }
}

/// KChart 的可变状态盒子：滚轮监听闭包里读到的永远是最新的可见范围
final class KRef {
    var view: KView?, st = 0, en = 0, bw: CGFloat = 1, hovering = false, lastX: CGFloat = 0
    var apply: ((Int, Int) -> Void)?
    var monitor: Any?
    func update(view: KView, st: Int, en: Int, bw: CGFloat, apply: @escaping (Int, Int) -> Void) {
        self.view = view; self.st = st; self.en = en; self.bw = max(bw, 0.001); self.apply = apply
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { i >= 0 && i < count ? self[i] : nil }
}

// 筹码峰：现价以下（获利盘）红，以上（套牢盘）蓝；与 K 线共用价格轴（K 线上方有一行工具条，整体下移对齐）
struct ChipPeak: View {
    let d: JV
    let ps: PriceScale?
    var body: some View {
        GeometryReader { g in
            let W = g.size.width, c = d["chips"]
            let px = d["quote"]["price"].num ?? c["avg_cost"].num ?? 0
            Canvas { ctx, _ in
                ctx.draw(Text("筹码峰").font(.system(size: 11)).foregroundColor(Theme.dim), at: .init(x: 4, y: 10), anchor: .leading)
                guard !c.isNull, let ps else { return }
                ctx.translateBy(x: 0, y: TOOLBAR_H + 1)
                let bins = c["bins"].arr, mx = bins.compactMap { $0[1].num }.max() ?? 1
                let step = c["step"].num ?? 0.01, lo = c["lo"].num ?? 0
                let bh = max(1, abs(ps.y(lo) - ps.y(lo + step)) - 0.5)
                for b in bins {
                    guard let p = b[0].num, let v = b[1].num, p >= ps.lo, p <= ps.hi else { continue }
                    let r = CGRect(x: 2, y: ps.y(p) - bh / 2, width: (W - 6) * CGFloat(v / mx), height: bh)
                    ctx.fill(Path(r), with: .color(p <= px ? Theme.red.opacity(0.75) : Neon.blue.opacity(0.6)))
                }
                let cost = c["avg_cost"].num
                let close = cost.map { abs(ps.y($0) - ps.y(px)) < 14 } ?? false
                for (v, col, t) in [(cost, Theme.gold, "成本"), (Optional(px), Theme.ink, "现价")] {
                    guard let v, v >= ps.lo, v <= ps.hi else { continue }
                    var p = Path(); p.move(to: .init(x: 0, y: ps.y(v))); p.addLine(to: .init(x: W, y: ps.y(v)))
                    ctx.stroke(p, with: .color(col), lineWidth: 1.2)
                    // 两条线很近时：价位高的标签放线上方、低的放线下方
                    let other = t == "成本" ? px : (cost ?? px)
                    let below = close && v < other
                    ctx.draw(Text("\(t) \(fx(v))").font(.system(size: 9.5, weight: .bold)).foregroundColor(col), at: .init(x: W - 3, y: ps.y(v) + (below ? 7 : -7)), anchor: .trailing)
                }
                ctx.draw(Text("获利 \(fx(c["profit"].num, 1))%").font(.system(size: 10)).foregroundColor(Theme.red), at: .init(x: 4, y: ps.bottom + 12), anchor: .leading)
                ctx.draw(Text("按换手衰减估算").font(.system(size: 9.5)).foregroundColor(Theme.faint), at: .init(x: 4, y: ps.bottom + 26), anchor: .leading)
            }
        }
    }
}

/// 行情 + 筹码分布 + 五档。四列：名称 | 数值（右对齐）| 留白后名称 | 数值（右对齐、贴右边），各表右边缘对齐
struct QuotePanel: View {
    let d: JV
    var body: some View {
        let q = d["quote"], cn = d["market"].str == "cn", pc = q["prev_close"].num ?? 0, c = d["chips"]
        VStack(alignment: .leading, spacing: 4) {
            row("最新", colored(q["price"].num, pc), "开盘", colored(q["open"].num, pc))
            row("涨跌", Text(sx(q["chg_amt"].num)).foregroundColor(Theme.up(q["chg_amt"].num ?? 0)), "最高", colored(q["high"].num, pc))
            row("涨幅", Text(sx(q["chg"].num) + "%").foregroundColor(Theme.up(q["chg"].num ?? 0)), "最低", colored(q["low"].num, pc))
            row("昨收", Text(fx(q["prev_close"].num)), "均价", Text(fx(q["avg_price"].num)))
            row("振幅", Text(q["amplitude"].num.map { fx($0) + "%" } ?? "—"), "量比", Text(fx(q["vol_ratio"].num)))
            row("总手", Text(volText(q["volume"].num)), "换手", Text(q["turnover_rate"].num.map { fx($0) + "%" } ?? "—"))
            row("金额", Text(cn ? (q["amount"].num.map { fx($0) + "亿" } ?? "—") : volText(q["amount"].num)), "市盈", Text(fx(q["pe"].num)))
            if cn { row("外盘", Text(volText(q["outer"].num)), "内盘", Text(volText(q["inner"].num))) }
            row("总市值", Text(q["mcap"].num.map { fx($0) + "亿" } ?? "—"), "流通值", Text(q["float_mcap"].num.map { fx($0) + "亿" } ?? "—"))
            if cn { row("涨停", Text(fx(q["limit_up"].num)).foregroundColor(Theme.red), "跌停", Text(fx(q["limit_down"].num)).foregroundColor(Theme.green)) }
            row("市净", Text(fx(q["pb"].num)), "", Text(""))
            if !c.isNull {
                Divider().padding(.vertical, 3)
                HStack { Text("筹码分布").font(.system(size: 12, weight: .bold)); Text("近 \(c["days"].int) 日估算").font(.system(size: 10.5)).foregroundColor(Theme.dim) }
                row("平均成本", Text(fx(c["avg_cost"].num)).foregroundColor(Theme.gold), "获利比例",
                    Text(fx(c["profit"].num, 1) + "%").foregroundColor((c["profit"].num ?? 0) >= 50 ? Theme.red : Theme.green))
                row("筹码峰", Text(fx(c["peak"].num)), "90%集中", Text(c["conc90"].num.map { fx($0, 1) + "%" } ?? "—"))
                ForEach([("90%成本", "r90"), ("70%成本", "r70")], id: \.0) { t, k in
                    HStack { Text(t).foregroundColor(Theme.dim); Spacer(); Text("\(fx(c[k][0].num)) – \(fx(c[k][1].num))").font(monoF(12)) }
                }
            }
            if q["asks"].arr.contains(where: { $0[0].num != nil && $0[0].num != 0 }) {
                Divider().padding(.vertical, 3)
                Text("五档盘口").font(.system(size: 12, weight: .bold))
                ForEach(Array(q["asks"].arr.enumerated().reversed()), id: \.0) { i, x in book("卖\(i + 1)", x, pc) }
                Divider()
                ForEach(Array(q["bids"].arr.enumerated()), id: \.0) { i, x in book("买\(i + 1)", x, pc) }
            }
        }
        .font(.system(size: 12.5))
    }
    func colored(_ v: Double?, _ ref: Double) -> Text { Text(fx(v)).foregroundColor(v.map { Theme.up($0 - ref) } ?? Theme.dim) }
    func row(_ a: String, _ b: Text, _ c: String, _ e: Text) -> some View {
        HStack(spacing: 0) {
            Text(a).foregroundColor(Theme.dim).frame(width: 54, alignment: .leading)
            b.font(monoF(12)).lineLimit(1).frame(maxWidth: .infinity, alignment: .trailing)
            Text(c).foregroundColor(Theme.dim).frame(width: 58, alignment: .leading).padding(.leading, 20)
            e.font(monoF(12)).lineLimit(1).frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
    func book(_ t: String, _ x: JV, _ pc: Double) -> some View {
        row(t, colored(x[0].num, pc), "", Text(x[1].num.map { String(Int($0)) } ?? "—"))
    }
}

struct DaysTable: View {
    let d: JV, entry: String
    var body: some View {
        let ds = d["days"].arr
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text("近 \(ds.count) 个交易日").font(.system(size: 13, weight: .bold))
                Text("历史为收盘数据（不复权）；\(d["live"].bool ? "今天这一行是实时行情" : "今天已收盘")").font(.system(size: 11)).foregroundColor(Theme.dim)
            }
            HStack(spacing: 0) {
                Text("日期").frame(width: 200, alignment: .leading)
                ForEach(["开盘", "最高", "最低", "收盘 / 现价", "涨跌金额", "涨跌幅", "成交量"], id: \.self) { Text($0).frame(maxWidth: .infinity, alignment: .trailing) }
            }
            .font(.system(size: 11.5)).foregroundColor(Theme.dim)
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(ds, id: \.self) { r in
                        let ch = r["chg"].num ?? 0
                        HStack(spacing: 0) {
                            HStack(spacing: 5) {
                                Text(r["date"].str).font(monoF(12.5))
                                Text(weekday(r["date"].str)).font(.system(size: 10.5)).foregroundColor(Theme.dim)
                                if r["live"].bool { Text("实时").font(.system(size: 10, weight: .bold)).foregroundColor(.white).padding(.horizontal, 5).background(RoundedRectangle(cornerRadius: 4).fill(Theme.red)) }
                                if r["date"].str == entry { Text("入选日").font(.system(size: 10.5)).foregroundColor(Theme.dim) }
                            }
                            .frame(width: 200, alignment: .leading)
                            Group {
                                Text(fx(r["open"].num)); Text(fx(r["high"].num)); Text(fx(r["low"].num))
                                Text(fx(r["close"].num)).fontWeight(.bold).foregroundColor(Theme.up(ch))
                                Text(sx(r["chg_amt"].num)).foregroundColor(Theme.up(r["chg_amt"].num ?? 0))
                                Text(sx(r["chg"].num) + "%").fontWeight(.semibold).foregroundColor(Theme.up(ch))
                                Text(volText(r["volume"].num)).foregroundColor(Theme.dim)
                            }
                            .font(monoF(12.5)).frame(maxWidth: .infinity, alignment: .trailing)
                        }
                        .padding(.vertical, 4).padding(.horizontal, 4)
                        .background(RoundedRectangle(cornerRadius: 4).fill(r["date"].str == entry ? Theme.blue.opacity(0.08) : Color.clear))
                    }
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
    }
}
