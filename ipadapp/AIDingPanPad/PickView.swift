import SwiftUI

struct PickView: View {
    @EnvironmentObject var s: PadStore
    @AppStorage("p_methods") private var methodsRaw = METHOD_ORDER.joined(separator: ",")
    @AppStorage("p_days") private var days = 0
    @AppStorage("p_fund") private var fund = "all"
    @AppStorage("p_flow") private var flow = "all"
    @AppStorage("p_policy") private var policy = "all"
    @AppStorage("p_trend") private var trendOnly = false
    @AppStorage("p_stop") private var hideStop = true
    @AppStorage("p_valid") private var validOnly = false
    @State private var selected: Sig?
    @State private var sheet: Sig?

    private var methods: Set<String> { Set(methodsRaw.split(separator: ",").map(String.init)) }
    private func toggle(_ m: String) {
        var x = methods
        if x.contains(m) { x.remove(m) } else { x.insert(m) }
        methodsRaw = METHOD_ORDER.filter { x.contains($0) }.joined(separator: ",")
    }
    private var rows: [Sig] {
        (s.scan?.signals ?? []).filter {
            methods.contains($0.method) && $0.days_ago <= days
                && Cond.fundOK(fund, $0.fund, pe: $0.pe) && Cond.flowOK(flow, $0.flow) && Cond.policyOK(policy, $0.policy)
                && (!trendOnly || $0.trend?.ok == true) && !(hideStop && $0.below_stop == true) && (!validOnly || $0.validated == true)
        }
    }
    private func count(_ m: String) -> Int { (s.scan?.signals ?? []).filter { $0.method == m && $0.days_ago <= days }.count }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > 900
            VStack(alignment: .leading, spacing: 10) {
                header
                filters
                if wide {
                    HStack(alignment: .top, spacing: 12) {
                        list(wide: true)
                        ScrollView { SigDetail(sig: selected ?? rows.first).padding() }
                            .frame(width: 380).background(.background.secondary, in: RoundedRectangle(cornerRadius: 14))
                    }
                } else {
                    list(wide: false)
                }
            }
            .padding(.horizontal).padding(.top, 6)
        }
        .navigationTitle("主力选股")
        .sheet(item: $sheet) { sig in NavigationStack { ScrollView { SigDetail(sig: sig).padding() }.toolbar { Button("关闭") { sheet = nil } } } }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let sc = s.scan {
                Text("\(sc.data_date ?? "") · 全市场 \(sc.stocks ?? 0) 只 · 扫描于 \(String((sc.generated ?? "").dropFirst(5).prefix(11)))")
                    .font(.caption).foregroundStyle(.secondary)
                if let r = sc.regime {
                    Text(r.above_ma20 ? "大盘（沪深300）在 20 日线上：筹码峰突破、箱体突破、假跌破回升为回测有效组合"
                                      : "大盘（沪深300）在 20 日线下：回测显示各方法此时普遍没有超额，谨慎")
                        .font(.callout.weight(.semibold)).foregroundStyle(r.above_ma20 ? PadTheme.good : PadTheme.gold)
                }
            }
            if let e = s.error { Text(e).font(.caption).foregroundStyle(PadTheme.bad) }
        }
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(METHOD_ORDER, id: \.self) { m in
                        let on = methods.contains(m), c = METHOD_COLORS[m] ?? .blue
                        Button { toggle(m) } label: {
                            HStack(spacing: 4) { Text(m); Text("\(count(m))").monospacedDigit() }
                                .font(.subheadline.weight(.semibold)).padding(.horizontal, 12).padding(.vertical, 7)
                                .foregroundStyle(on ? Color.primary : Color.secondary)
                                .background(Capsule().fill(on ? c.opacity(0.22) : .clear))
                                .overlay(Capsule().stroke(on ? c : Color.secondary.opacity(0.4)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    Picker("日期", selection: $days) { Text("仅最新交易日").tag(0); Text("近 3 个交易日").tag(2) }
                    CondPickers(fund: $fund, flow: $flow, policy: $policy)
                    Toggle("只看上升通道", isOn: $trendOnly).fixedSize()
                    Toggle("剔除跌破止损", isOn: $hideStop).fixedSize()
                    Toggle("只看回测有效", isOn: $validOnly).fixedSize()
                }
                .pickerStyle(.menu)
            }
        }
    }

    private func list(wide: Bool) -> some View {
        List {
            Section {
                ForEach(rows) { sig in
                    Button {
                        if wide { selected = sig } else { sheet = sig }
                    } label: { SigRow(sig: sig, on: wide && (selected ?? rows.first)?.id == sig.id) }
                    .buttonStyle(.plain)
                }
            } header: { Text("选股结果 · \(rows.count) 条") }
        }
        .listStyle(.plain)
        .overlay { if rows.isEmpty { Text(s.scan == nil ? "还没有数据" : "当前筛选下没有信号").foregroundStyle(.secondary) } }
    }
}

struct SigRow: View {
    let sig: Sig, on: Bool
    @Environment(\.horizontalSizeClass) private var hsc
    var body: some View {
        if hsc == .compact { compact } else { regular }
    }

    /// iPhone：左边名称 + 代码 + 标签，右边形态 + 分数 + 涨跌幅（价格放到详情里）
    private var compact: some View {
        HStack(alignment: .center, spacing: 6) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(sig.name).font(.body.weight(.semibold)).lineLimit(1).layoutPriority(1)
                    Text(sig.code).font(.caption2.monospaced()).foregroundStyle(.secondary).lineLimit(1)
                }
                CondTags(fund: sig.fund, trend: sig.trend, flow: sig.flow, policy: sig.policy)
            }
            Spacer(minLength: 2)
            VStack(alignment: .trailing, spacing: 3) {
                HStack(spacing: 2) {
                    Text(sig.method).font(.footnote.weight(.semibold)).foregroundStyle(METHOD_COLORS[sig.method] ?? .blue)
                    if sig.validated == true { Image(systemName: "checkmark").font(.caption2.bold()).foregroundStyle(PadTheme.good) }
                }
                HStack(spacing: 6) {
                    Text("\(Int(sig.score.rounded()))").bold().foregroundStyle(sig.score >= 80 ? PadTheme.gold : .primary)
                    Text(pctText(sig.pct)).foregroundStyle(PadTheme.updown(sig.pct))
                }
                .font(.footnote.monospacedDigit())
            }
            .fixedSize()
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
    }

    private var regular: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(sig.name).font(.body.weight(.semibold))
                    Text("\(sig.code) · \(String(sig.date.dropFirst(5)))").font(.caption.monospaced()).foregroundStyle(.secondary)
                }
                CondTags(fund: sig.fund, trend: sig.trend, flow: sig.flow, policy: sig.policy)
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 3) {
                HStack(spacing: 3) {
                    Text(sig.method).font(.subheadline.weight(.semibold)).foregroundStyle(METHOD_COLORS[sig.method] ?? .blue)
                    if sig.validated == true { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(PadTheme.good) }
                }
                HStack(spacing: 10) {
                    Text("\(Int(sig.score.rounded()))").font(.subheadline.bold()).foregroundStyle(sig.score >= 80 ? PadTheme.gold : .primary)
                    Text(fmt(sig.close)).monospacedDigit()
                    Text(pctText(sig.pct)).monospacedDigit().foregroundStyle(PadTheme.updown(sig.pct))
                }
                .font(.subheadline)
            }
        }
        .padding(.vertical, 4).padding(.horizontal, 6)
        .background(on ? Color.secondary.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
    }
}

struct SigDetail: View {
    @EnvironmentObject var s: PadStore
    let sig: Sig?
    var body: some View {
        if let sig {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text(sig.name).font(.title2.bold())
                    Text(sig.code).font(.callout.monospaced()).foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int(sig.score.rounded())) 分").font(.title3.bold()).foregroundStyle(sig.score >= 80 ? PadTheme.gold : .primary)
                }
                HStack {
                    Text(sig.method).font(.headline).foregroundStyle(METHOD_COLORS[sig.method] ?? .blue)
                    Text("信号日 \(sig.date)").foregroundStyle(.secondary)
                }
                if let n = sig.validation_note {
                    Text(n).font(.callout.weight(.semibold)).foregroundStyle(sig.validated == true ? PadTheme.good : PadTheme.gold)
                }
                Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                    GridRow {
                        stat("信号价", fmt(sig.close)); stat("最新价", fmt(sig.last_close))
                        stat("止损", fmt(sig.stop)); stat("至今", sig.days_ago > 0 ? pctText(sig.chg_since, 1) : "—")
                    }
                }
                if let e = sig.entry_rule { InfoBlock(title: "建仓规则", lines: [e], color: .primary) }
                InfoBlock(title: "形态依据", lines: sig.detail ?? [], color: .primary)
                if let t = sig.targets, !t.isEmpty { InfoBlock(title: "目标位", lines: [t.map { fmt($0) }.joined(separator: " / ")], color: PadTheme.good) }
                if let f = sig.fund {
                    InfoBlock(title: "业绩：\(f.grade)（\(f.period ?? "")\(f.industry.map { "，" + $0 } ?? "")）", lines: f.why, color: FUND_COLORS[f.grade] ?? .secondary)
                } else { InfoBlock(title: "业绩", lines: ["暂无财报数据"], color: .secondary) }
                if let t = sig.trend {
                    InfoBlock(title: t.ok ? "趋势：右侧上升通道（信号日）" : "趋势：不在上升通道（信号日）", lines: t.why, color: t.ok ? PadTheme.gold : .secondary)
                }
                if let f = sig.flow { InfoBlock(title: "主力资金：\(f.grade)（电脑扫描时）", lines: f.why, color: FLOW_COLORS[f.grade] ?? .secondary) }
                if let p = sig.policy {
                    InfoBlock(title: p.grade == "政策·走强" ? "政策方向：属于政策方向，板块走强" : "政策方向：属于政策方向，板块未走强", lines: p.why, color: POLICY_COLORS[p.grade] ?? .secondary)
                } else { InfoBlock(title: "政策方向", lines: ["不在政策方向清单的板块里"], color: .secondary) }
                if let f = sig.flags, !f.isEmpty { InfoBlock(title: "风险提示", lines: f, color: PadTheme.gold) }
                Button { s.showQuote(sig.code) } label: { Label("查看实时行情 \(sig.code)", systemImage: "chart.xyaxis.line") }
                    .buttonStyle(.borderedProminent)
            }
        } else {
            Text("点一行查看详情").foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 200)
        }
    }
    private func stat(_ k: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(k).font(.caption).foregroundStyle(.secondary)
            Text(v).font(.callout.monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(8)
        .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }
}
