import SwiftUI

@main
struct AIDingPanPadApp: App {
    @StateObject private var store = PadStore()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .task { await store.load() }
                .onChange(of: phase) { _, p in if p == .active { Task { await store.load() } } }   // 切回前台自动刷新
        }
    }
}

struct RootView: View {
    @EnvironmentObject var s: PadStore
    @Environment(\.horizontalSizeClass) private var hsc
    var body: some View {
        if hsc == .compact { PhoneRoot() } else { padRoot }
    }

    private var padRoot: some View {
        NavigationSplitView {
            List(selection: $s.section) {
                Section {
                    ForEach([PadStore.Section.pick, .strong, .quote, .review, .fav]) { sec in
                        Label(sec.rawValue, systemImage: sec.icon).tag(sec)
                    }
                }
                Section {
                    Label(PadStore.Section.setup.rawValue, systemImage: PadStore.Section.setup.icon).tag(PadStore.Section.setup)
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        if let d = s.scan?.data_date { Text("数据日期 \(d)") }
                        if let e = s.meta?.exported { Text("电脑同步于 \(String(e.dropFirst(5).prefix(11)))") }
                        Text("个人学习研究工具，规则输出不构成投资建议")
                    }
                    .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("AI 盯盘助手")
        } detail: {
            NavigationStack {
                Group {
                    if !s.hasFolder && s.section != .quote {
                        SetupView()
                    } else {
                        switch s.section ?? .pick {
                        case .pick: PickView()
                        case .strong: StrongView()
                        case .quote: QuoteView()
                        case .review: ReviewView()
                        case .fav: FavView()
                        case .setup: SetupView()
                        }
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button { Task { await s.load() } } label: {
                            if s.loading { ProgressView() } else { Label("刷新", systemImage: "arrow.clockwise") }
                        }
                    }
                }
            }
        }
    }
}

/// iPhone（以及 iPad 分屏变窄时）：底部标签栏，“数据来源”放在左上角
struct PhoneRoot: View {
    @EnvironmentObject var s: PadStore
    @State private var showSetup = false
    private let tabs: [PadStore.Section] = [.pick, .strong, .quote, .review, .fav]
    private func short(_ t: PadStore.Section) -> String {
        switch t { case .pick: return "选股"; case .strong: return "强势股"; case .review: return "复盘"; default: return t.rawValue }
    }
    var body: some View {
        TabView(selection: Binding(get: { (s.section == .setup || s.section == nil) ? .pick : s.section! }, set: { s.section = $0 })) {
            ForEach(tabs) { t in
                NavigationStack {
                    Group {
                        if !s.hasFolder && t != .quote { SetupView() }
                        else {
                            switch t {
                            case .pick: PickView()
                            case .strong: StrongView()
                            case .quote: QuoteView()
                            case .review: ReviewView()
                            default: FavView()
                            }
                        }
                    }
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button { showSetup = true } label: { Label("数据来源", systemImage: "icloud") }
                        }
                        ToolbarItem(placement: .primaryAction) {
                            Button { Task { await s.load() } } label: {
                                if s.loading { ProgressView() } else { Label("刷新", systemImage: "arrow.clockwise") }
                            }
                        }
                    }
                }
                .tabItem { Label(short(t), systemImage: t.icon) }
                .tag(t)
            }
        }
        .sheet(isPresented: $showSetup) {
            NavigationStack {
                SetupView()
                .toolbar { Button("完成") { showSetup = false } }
            }
        }
    }
}

// MARK: - 通用小组件

struct Tag: View {
    let text: String, color: Color
    var body: some View {
        Text(text).font(.system(size: 11, weight: .bold)).foregroundStyle(color).lineLimit(1).fixedSize()
            .padding(.horizontal, 5).padding(.vertical, 1)
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(color))
    }
}

struct CondTags: View {
    let fund: Fund?, trend: Trend?, flow: Flow?, policy: Policy?
    var body: some View {
        HStack(spacing: 4) {
            if let f = fund { Tag(text: "业绩" + f.grade, color: FUND_COLORS[f.grade] ?? .secondary) }
            if trend?.ok == true { Tag(text: "通道", color: PadTheme.gold) }
            if let f = flow { Tag(text: f.grade, color: FLOW_COLORS[f.grade] ?? .secondary) }
            if let p = policy { Tag(text: p.grade == "政策·走强" ? "政策·走强" : "政策", color: POLICY_COLORS[p.grade] ?? .secondary) }
        }
    }
}

struct InfoBlock: View {
    let title: String, lines: [String], color: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(color)
            ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
                Text("· " + l).font(.callout).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 筛选条件（业绩 / 资金 / 政策），选股页和强势股页共用
enum Cond {
    static func fundOK(_ v: String, _ f: Fund?, pe: Double?) -> Bool {
        let g = f?.grade
        switch v {
        case "nobad": return g != "差" && !(g == nil && (pe ?? 0) < 0)
        case "good": return g == "优" || g == "良"
        case "best": return g == "优"
        default: return true
        }
    }
    static func flowOK(_ v: String, _ f: Flow?) -> Bool {
        switch v {
        case "in": return f?.grade == "流入" || f?.grade == "流入强"
        case "strong": return f?.grade == "流入强"
        default: return true
        }
    }
    static func policyOK(_ v: String, _ p: Policy?) -> Bool {
        switch v {
        case "in": return p != nil
        case "strong": return p?.grade == "政策·走强"
        default: return true
        }
    }
}

struct CondPickers: View {
    @Binding var fund: String
    @Binding var flow: String
    @Binding var policy: String
    var body: some View {
        Picker("业绩", selection: $fund) {
            Text("业绩不限").tag("all"); Text("剔除业绩差").tag("nobad"); Text("业绩良及以上").tag("good"); Text("只看业绩优").tag("best")
        }
        Picker("资金", selection: $flow) { Text("资金不限").tag("all"); Text("主力净流入").tag("in"); Text("主力流入强").tag("strong") }
        Picker("政策", selection: $policy) { Text("政策不限").tag("all"); Text("属于政策方向").tag("in"); Text("政策且板块走强").tag("strong") }
    }
}
