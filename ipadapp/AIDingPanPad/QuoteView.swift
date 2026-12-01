import SwiftUI
import Charts

struct QuoteView: View {
    @EnvironmentObject var s: PadStore
    @State private var input = ""
    @State private var market = "A股"
    @State private var q: Quote?
    @State private var mdate = ""
    @State private var mins: [MinutePoint] = []
    @State private var bars: [KBar] = []
    @State private var err: String?
    @State private var busy = false
    @Environment(\.horizontalSizeClass) private var hsc
    private var narrow: Bool { hsc == .compact }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    TextField(narrow ? "代码，如 600519" : "代码，如 600519 / 0700 / AAPL", text: $input)
                        .textFieldStyle(.roundedBorder).font(narrow ? .body : .title3).onSubmit(go)
                        #if os(iOS)
                        .textInputAutocapitalization(.characters).autocorrectionDisabled()
                        #endif
                    Picker("市场", selection: $market) { ForEach(["A股", "港股", "纳斯达克", "纽交所"], id: \.self) { Text($0) } }.pickerStyle(.menu)
                    Button("查看", action: go).buttonStyle(.borderedProminent).controlSize(narrow ? .regular : .large)
                }
                if let err { Text(err).foregroundStyle(PadTheme.bad) }
                if let q { header(q); stats(q) }
                else if busy { ProgressView("正在取实时行情…").frame(maxWidth: .infinity, minHeight: 200) }
                if !mins.isEmpty { card("分时走势 \(mdate)") { minuteChart } }
                if bars.count >= 20 { card("日K线 · 前复权 · 近 \(bars.count) 日 · MA5/10/20") { kChart } }
                else if q != nil && !busy { Text("这只股票暂时取不到日K（美股日K请在电脑端查看）").font(.caption).foregroundStyle(.secondary) }
            }
            .padding()
        }
        .navigationTitle("行情")
        .task(id: s.quoteCode + s.quoteMarket) {
            input = s.quoteCode; market = s.quoteMarket
            await load()
            while !Task.isCancelled {   // 交易时段每 15 秒刷新
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                if QuoteService.tradingNow() { await load(quiet: true) }
            }
        }
        .refreshable { await load() }
    }

    private func go() {
        let c = input.trimmingCharacters(in: .whitespaces).uppercased()
        guard !c.isEmpty else { return }
        s.showQuote(c, market)
    }

    private func load(quiet: Bool = false) async {
        guard let sym = QuoteService.symbol(s.quoteCode, s.quoteMarket) else { err = "不支持这个代码"; return }
        if !quiet { busy = true; err = nil }
        defer { busy = false }
        do {
            async let a = QuoteService.quote(sym)
            async let b = QuoteService.minute(sym)
            async let c = QuoteService.kline(sym)
            let (qq, mm, kk) = try await (a, b, c)
            guard let qq else { err = "没有取到 \(s.quoteCode) 的行情，请检查代码和市场"; q = nil; return }
            q = qq; mdate = mm.0; mins = mm.1; bars = kk; err = nil
        } catch {
            if !quiet { err = "实时行情暂时取不到：\(error.localizedDescription)" }
        }
    }

    // MARK: 头部与数据格

    @ViewBuilder private func header(_ q: Quote) -> some View {
        if narrow {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(q.name).font(.title2.bold())
                    Text("\(q.code) · \(s.quoteMarket)").font(.caption).foregroundStyle(.secondary)
                    if let u = q.limitUp, let p = q.price, p >= u { Tag(text: "涨停", color: PadTheme.up) }
                    if let d = q.limitDown, let p = q.price, p <= d { Tag(text: "跌停", color: PadTheme.down) }
                    Spacer()
                    Text(q.time).font(.caption2).foregroundStyle(.secondary)
                }
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(fmt(q.price)).font(.system(size: 30, weight: .bold).monospacedDigit()).foregroundStyle(PadTheme.updown(q.chg))
                    Text("\(signedText(q.chgAmt))  \(pctText(q.chg))").font(.headline.monospacedDigit()).foregroundStyle(PadTheme.updown(q.chg))
                }
            }
        } else { wideHeader(q) }
    }

    private func wideHeader(_ q: Quote) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(q.name).font(.title.bold())
            Text("\(q.code) · \(s.quoteMarket)").foregroundStyle(.secondary)
            if let u = q.limitUp, let p = q.price, p >= u { Tag(text: "涨停", color: PadTheme.up) }
            if let d = q.limitDown, let p = q.price, p <= d { Tag(text: "跌停", color: PadTheme.down) }
            Text(fmt(q.price)).font(.system(size: 34, weight: .bold).monospacedDigit()).foregroundStyle(PadTheme.updown(q.chg))
            Text("\(signedText(q.chgAmt))  \(pctText(q.chg))").font(.title3.monospacedDigit()).foregroundStyle(PadTheme.updown(q.chg))
            Spacer()
            Text(q.time).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func stats(_ q: Quote) -> some View {
        let items: [(String, String)] = [
            ("今开", fmt(q.open)), ("昨收", fmt(q.prevClose)), ("最高", fmt(q.high)), ("最低", fmt(q.low)),
            ("涨停价", fmt(q.limitUp)), ("跌停价", fmt(q.limitDown)), ("换手率", q.turnover.map { String(format: "%.2f%%", $0) } ?? "—"),
            ("量比", fmt(q.volRatio)), ("振幅", q.amplitude.map { String(format: "%.2f%%", $0) } ?? "—"),
            ("成交量", q.volume.map { String(format: "%.2f 万手", $0 / 1e4) } ?? "—"),
            ("成交额", q.isA ? (q.amount.map { String(format: "%.2f 亿", $0) } ?? "—") : fmt(q.amount)),
            ("市盈率", fmt(q.pe)), ("市净率", fmt(q.pb)), ("总市值", q.mcap.map { String(format: "%.0f 亿", $0) } ?? "—"),
            ("流通市值", q.floatMcap.map { String(format: "%.0f 亿", $0) } ?? "—")]
        let layout = narrow ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
        return layout {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: narrow ? 3 : 5), spacing: 8) {
                ForEach(items, id: \.0) { k, v in
                    VStack(alignment: .leading, spacing: 2) { Text(k).font(.caption).foregroundStyle(.secondary); Text(v).font(.callout.monospacedDigit()) }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(8)
                        .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                }
            }
            if q.isA {
                VStack(spacing: 3) {
                    ForEach((0..<5).reversed(), id: \.self) { i in book("卖\(i + 1)", q.asks[safe: i]) }
                    Divider()
                    ForEach(0..<5, id: \.self) { i in book("买\(i + 1)", q.bids[safe: i]) }
                }
                .font(.callout.monospacedDigit()).frame(width: narrow ? nil : 200).frame(maxWidth: narrow ? .infinity : nil).padding(10)
                .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
            }
        }
    }

    private func book(_ k: String, _ v: (Double, Double)?) -> some View {
        HStack { Text(k).foregroundStyle(.secondary); Spacer(); Text(fmt(v?.0)); Text(String(format: "%.0f", v?.1 ?? 0)).frame(width: 60, alignment: .trailing).foregroundStyle(.secondary) }
    }

    private func card<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) { Text(title).font(.headline); c() }
            .padding(12).background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: 分时

    private var minuteChart: some View {
        let ps = mins.map(\.price) + mins.compactMap(\.avg) + [q?.prevClose].compactMap { $0 }
        let lo = ps.min() ?? 0, hi = ps.max() ?? 1, pad = max((hi - lo) * 0.08, 0.01)
        let n = max(240, mins.count - 1)          // A 股 241 个点；科创板盘后、港股点数更多
        let aAxis = q?.isA == true
        return VStack(spacing: 4) {
            Chart {
                ForEach(mins) { m in
                    LineMark(x: .value("时间", m.id), y: .value("价格", m.price), series: .value("线", "价格")).foregroundStyle(PadTheme.blue)
                    if let a = m.avg { LineMark(x: .value("时间", m.id), y: .value("均价", a), series: .value("线", "均价")).foregroundStyle(PadTheme.gold) }
                }
                if let pc = q?.prevClose { RuleMark(y: .value("昨收", pc)).lineStyle(StrokeStyle(lineWidth: 0.8, dash: [4])).foregroundStyle(.secondary) }
            }
            .chartYScale(domain: (lo - pad)...(hi + pad))
            .chartXScale(domain: 0...n)
            .chartXAxis { AxisMarks(values: stride(from: 0, through: n, by: aAxis ? 60 : max(n / 4, 1)).map { $0 }) { v in
                AxisGridLine()
                AxisValueLabel {
                    let i = v.as(Int.self) ?? 0
                    Text(aAxis && i <= 240 ? ["09:30", "10:30", "11:30/13:00", "14:00", "15:00"][min(i / 60, 4)] : (mins[safe: i]?.time ?? ""))
                } } }
            .frame(height: 240)
            Chart(mins) { m in
                BarMark(x: .value("时间", m.id), y: .value("量", m.vol)).foregroundStyle(Color.secondary.opacity(0.6))
            }
            .chartXScale(domain: 0...n).chartXAxis(.hidden).chartYAxis(.hidden).frame(height: 60)
        }
    }

    // MARK: 日K

    private func ma(_ n: Int) -> [(Int, Double)] {
        guard bars.count >= n else { return [] }
        return (n - 1..<bars.count).map { i in (i, bars[(i - n + 1)...i].map(\.close).reduce(0, +) / Double(n)) }
    }

    private var kChart: some View {
        let lo = bars.map(\.low).min() ?? 0, hi = bars.map(\.high).max() ?? 1, pad = (hi - lo) * 0.05
        return VStack(spacing: 4) {
            Chart {
                ForEach(bars) { b in
                    let c = b.close >= b.open ? PadTheme.up : PadTheme.down
                    RuleMark(x: .value("日", b.id), yStart: .value("低", b.low), yEnd: .value("高", b.high)).foregroundStyle(c).lineStyle(StrokeStyle(lineWidth: 1))
                    RectangleMark(x: .value("日", b.id), yStart: .value("开", min(b.open, b.close)), yEnd: .value("收", max(b.open, b.close) + 0.0001), width: .ratio(0.7))
                        .foregroundStyle(c)
                }
                ForEach([(5, Color.white.opacity(0.8)), (10, PadTheme.gold), (20, Color(hex: "#A178F0"))], id: \.0) { n, col in
                    ForEach(ma(n), id: \.0) { i, v in
                        LineMark(x: .value("日", i), y: .value("MA", v), series: .value("均线", "MA\(n)")).foregroundStyle(col).lineStyle(StrokeStyle(lineWidth: 1))
                    }
                }
            }
            .chartYScale(domain: (lo - pad)...(hi + pad))
            .chartXAxis { AxisMarks(values: stride(from: 0, to: bars.count, by: max(bars.count / 6, 1)).map { $0 }) { v in
                AxisGridLine(); AxisValueLabel { Text(String((bars[safe: v.as(Int.self) ?? 0]?.date ?? "").dropFirst(5))) } } }
            .frame(height: 300)
            Chart(bars) { b in
                BarMark(x: .value("日", b.id), y: .value("量", b.vol)).foregroundStyle(b.close >= b.open ? PadTheme.up.opacity(0.7) : PadTheme.down.opacity(0.7))
            }
            .chartXAxis(.hidden).chartYAxis(.hidden).frame(height: 70)
        }
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
