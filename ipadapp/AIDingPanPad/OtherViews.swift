import SwiftUI
import UniformTypeIdentifiers

// MARK: - 多条件强势股

struct StrongView: View {
    @EnvironmentObject var s: PadStore
    @AppStorage("s_fund") private var fund = "all"
    @AppStorage("s_flow") private var flow = "all"
    @AppStorage("s_policy") private var policy = "all"

    private var rows: [Strong] {
        (s.scan?.strong ?? []).filter { Cond.fundOK(fund, $0.fund, pe: nil) && Cond.flowOK(flow, $0.flow) && Cond.policyOK(policy, $0.policy) }
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            Button("四个条件同时满足") { fund = "good"; flow = "in"; policy = "strong" }.buttonStyle(.borderedProminent).tint(PadTheme.gold)
                            Button("清除筛选") { fund = "all"; flow = "all"; policy = "all" }.buttonStyle(.bordered)
                            CondPickers(fund: $fund, flow: $flow, policy: $policy).pickerStyle(.menu)
                        }
                    }
                    if let r = s.scan?.regime {
                        Text(r.above_ma20 ? "当前大盘在 20 日线上（回测里强势股有超额的环境）" : "当前大盘在 20 日线下（回测里此时强势股没有超额，谨慎）")
                            .font(.callout.weight(.semibold)).foregroundStyle(r.above_ma20 ? PadTheme.good : PadTheme.gold)
                    }
                    Text("全市场处于右侧上升通道的股票，再叠加业绩、主力资金、政策方向筛选。回测（2025–2026，之后 20 个交易日相对全市场等权指数）：上升通道 + 业绩良及以上，大盘在 20 日线上时平均超额约 +1.3%，大盘在 20 日线下时没有超额；2026 年下半年出现过集体回撤（约 −10%）。主力资金暂时无法回测；政策清单无法严格回测，板块走强部分不稳定。四个条件都只用于筛选，不参与评分。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }
            Section {
                ForEach(rows) { x in
                    Button { s.showQuote(x.code) } label: { StrongRow(x: x) }.buttonStyle(.plain)
                }
            } header: {
                Text("多条件强势股 · \(rows.count) 只" + (s.scan?.flow_time.map { " · 资金 \($0)" } ?? "") + (s.scan?.policy_time.map { " · 政策板块 \($0)" } ?? ""))
            }
        }
        .navigationTitle("多条件强势股")
        .overlay { if rows.isEmpty { Text(s.scan == nil ? "还没有数据" : "当前条件下没有股票").foregroundStyle(.secondary) } }
    }
}

struct StrongRow: View {
    let x: Strong
    @Environment(\.horizontalSizeClass) private var hsc
    var body: some View {
        if hsc == .compact { compact } else { regular }
    }

    /// iPhone：名称、标签一行；现价、今日、20 日放右侧
    private var compact: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) { Text(x.name).font(.body.weight(.semibold)).lineLimit(1); Text(x.code).font(.caption2.monospaced()).foregroundStyle(.secondary) }
                CondTags(fund: x.fund, trend: x.trend, flow: x.flow, policy: x.policy)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 2) {
                HStack(spacing: 6) { Text(fmt(x.close)); Text(pctText(x.pct)).foregroundStyle(PadTheme.updown(x.pct)) }.font(.subheadline.monospacedDigit())
                Text("20日 " + pctText(x.trend.r20, 1)).font(.caption.monospacedDigit()).foregroundStyle(PadTheme.updown(x.trend.r20))
            }
            .fixedSize()
        }
        .padding(.vertical, 3).contentShape(Rectangle())
    }

    private var regular: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) { Text(x.name).font(.body.weight(.semibold)); Text(x.code).font(.caption.monospaced()).foregroundStyle(.secondary) }
                CondTags(fund: x.fund, trend: x.trend, flow: x.flow, policy: x.policy)
                if let p = x.policy {
                    Text((p.strong_themes.isEmpty ? p.themes : p.strong_themes).prefix(3).joined(separator: "、")).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Grid(alignment: .trailing, horizontalSpacing: 14, verticalSpacing: 2) {
                GridRow {
                    Text("现价").foregroundStyle(.secondary); Text("今日").foregroundStyle(.secondary)
                    Text("20日").foregroundStyle(.secondary); Text("5日主力").foregroundStyle(.secondary)
                }.font(.caption2)
                GridRow {
                    Text(fmt(x.close)); Text(pctText(x.pct)).foregroundStyle(PadTheme.updown(x.pct))
                    Text(pctText(x.trend.r20, 1)).foregroundStyle(PadTheme.updown(x.trend.r20))
                    Text(x.flow?.d5.map { String(format: "%+.2f亿", $0) } ?? "—").foregroundStyle(PadTheme.updown(x.flow?.d5))
                }.font(.subheadline.monospacedDigit())
            }
        }
        .padding(.vertical, 3).contentShape(Rectangle())
    }
}

// MARK: - 每日复盘

struct ReviewView: View {
    @EnvironmentObject var s: PadStore
    var body: some View {
        ScrollView {
            if let r = s.review {
                VStack(alignment: .leading, spacing: 12) {
                    Text("\(r.date ?? "") · \(r.kind ?? "")复盘 · 生成于 \(String((r.created ?? "").dropFirst(5).prefix(11)))").font(.caption).foregroundStyle(.secondary)
                    let idx = r.data?.indices ?? []
                    if !idx.isEmpty {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                            ForEach(idx.prefix(6), id: \.self) { x in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(x.name).font(.caption).foregroundStyle(.secondary)
                                    ViewThatFits(in: .horizontal) {   // 宽屏一行；iPhone 上价格、涨跌幅分两行
                                        HStack { Text(fmt(x.price)).font(.title3.monospacedDigit()); Text(pctText(x.chg)).foregroundStyle(PadTheme.updown(x.chg)) }
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(fmt(x.price)).font(.headline.monospacedDigit())
                                            Text(pctText(x.chg)).font(.subheadline.monospacedDigit()).foregroundStyle(PadTheme.updown(x.chg))
                                        }
                                    }
                                    .lineLimit(1).minimumScaleFactor(0.8)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading).padding(10)
                                .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                            }
                        }
                    }
                    ForEach(Array((r.summary ?? "").split(separator: "\n").enumerated()), id: \.offset) { _, line in
                        let l = String(line)
                        if l.hasPrefix("【"), let end = l.firstIndex(of: "】") {
                            Text(String(l[l.index(after: l.startIndex)..<end])).font(.headline).foregroundStyle(PadTheme.blue).padding(.top, 4)
                            Text(String(l[l.index(after: end)...])).font(.body)
                        } else { Text(l).font(.body) }
                    }
                    if let o = r.data?.outlook, !o.isEmpty {
                        Text("明日要点").font(.headline).foregroundStyle(PadTheme.blue).padding(.top, 4)
                        ForEach(o, id: \.self) { Text("· " + $0) }
                    }
                }
                .padding().frame(maxWidth: 900, alignment: .leading)
            } else {
                Text("还没有复盘。复盘由电脑上的 App 在收盘后自动生成。").foregroundStyle(.secondary).padding(40)
            }
        }
        .navigationTitle("每日复盘")
    }
}

// MARK: - 收藏（实时价直接取腾讯行情）

struct FavView: View {
    @EnvironmentObject var s: PadStore
    @State private var prices: [String: Quote] = [:]
    var body: some View {
        List {
            Section {
                ForEach(s.favs) { f in
                    Button { s.showQuote(f.code, f.quoteMarket) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(f.name ?? f.code).font(.body.weight(.semibold))
                                Text("\(f.code) · \(["stock": "研判", "monitor": "盯盘", "screener": "选股"][f.source] ?? "") · \(f.date ?? "")")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            let q = prices[f.key]
                            VStack(alignment: .trailing) {
                                Text(fmt(q?.price)).monospacedDigit()
                                Text(pctText(q?.chg)).font(.caption.monospacedDigit()).foregroundStyle(PadTheme.updown(q?.chg))
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } footer: { Text("收藏在电脑上的 App 里添加或删除，这里只能查看。") }
        }
        .navigationTitle("收藏")
        .overlay { if s.favs.isEmpty { Text("还没有收藏").foregroundStyle(.secondary) } }
        .task(id: s.favs.map(\.key).joined()) {
            for f in s.favs {
                if let sym = QuoteService.symbol(f.code, f.quoteMarket), let q = try? await QuoteService.quote(sym) { prices[f.key] = q }
            }
        }
    }
}

// MARK: - 数据来源（第一次使用时选 iCloud 云盘里的“AI盯盘”文件夹）

struct SetupView: View {
    @EnvironmentObject var s: PadStore
    @State private var picking = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Label("数据来源：iCloud 云盘", systemImage: "icloud").font(.title2.bold())
                Text("选股结果、复盘和收藏由电脑上的 AI 盯盘助手计算，每分钟同步到 iCloud 云盘的“AI盯盘”文件夹。iPad / iPhone 只要能上网（不需要和电脑在同一个 Wi-Fi），就能读到电脑最近一次同步的结果；实时行情由 iPad / iPhone 直接获取。")
                VStack(alignment: .leading, spacing: 6) {
                    Text("第一次使用：").font(.headline)
                    Text("1. 电脑 App 右上角“手机访问”里，打开“同步到 iCloud 云盘”。")
                    Text("2. iPad / iPhone 的“设置 → 你的 Apple 账户 → iCloud → iCloud 云盘”保持打开，并和电脑用同一个 Apple 账户。")
                    Text("3. 点下面的按钮，在“浏览 → iCloud 云盘”里选中“AI盯盘”文件夹，点“打开”。只需要选一次。")
                }
                .font(.callout)
                Button { picking = true } label: { Label(s.hasFolder ? "重新选择文件夹" : "选择“AI盯盘”文件夹", systemImage: "folder") }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                if let n = s.folderName { Text("当前文件夹：\(n)").foregroundStyle(.secondary) }
                if let e = s.meta?.exported { Text("电脑最近一次同步：\(e)（北京时间）").foregroundStyle(.secondary) }
                if let e = s.error { Text(e).foregroundStyle(PadTheme.bad) }
                Text("电脑关机或睡眠时不会更新，这里看到的是最后一次同步的结果（看“数据日期”和“电脑同步于”）。").font(.caption).foregroundStyle(.secondary)
            }
            .padding(24).frame(maxWidth: 760, alignment: .leading)
        }
        .navigationTitle("数据来源")
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { r in
            if case .success(let url) = r { s.setFolder(url) }
        }
    }
}
