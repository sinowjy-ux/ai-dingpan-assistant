import Foundation
import SwiftUI

// MARK: - 电脑端同步到 iCloud 云盘“AI盯盘”文件夹的数据（字段与 screener/scan.py、/api/review、/api/db/favorites 一致）

struct ScanResult: Codable {
    let generated: String?
    let data_date: String?
    let quote_time: String?
    let stocks: Int?
    let signals: [Sig]
    let strong: [Strong]?
    let regime: Regime?
    let flow_time: String?
    let policy_time: String?
}

struct Regime: Codable { let date: String?; let above_ma20: Bool }

struct Sig: Codable, Identifiable, Hashable {
    let method: String
    let code: String
    let name: String
    let date: String
    let close: Double?
    let pct: Double?
    let score: Double
    let stop: Double?
    let entry_rule: String?
    let detail: [String]?
    let flags: [String]?
    let days_ago: Int
    let last_close: Double?
    let chg_since: Double?
    let below_stop: Bool?
    let validated: Bool?
    let validation_note: String?
    let targets: [Double]?
    let fund: Fund?
    let trend: Trend?
    let flow: Flow?
    let policy: Policy?
    let pe: Double?
    var id: String { code + method + date }
}

struct Fund: Codable, Hashable { let grade: String; let period: String?; let industry: String?; let np_yoy: Double?; let why: [String] }
struct Trend: Codable, Hashable { let ok: Bool; let why: [String]; let r20: Double?; let r60: Double?; let to_high: Double? }
struct Flow: Codable, Hashable { let grade: String; let today: Double?; let d5: Double?; let why: [String] }
struct Policy: Codable, Hashable { let grade: String; let themes: [String]; let strong_themes: [String]; let why: [String] }

struct Strong: Codable, Identifiable, Hashable {
    let code: String
    let name: String
    let close: Double?
    let pct: Double?
    let trend: Trend
    let fund: Fund?
    let flow: Flow?
    let policy: Policy?
    let methods: [String]?
    var id: String { code }
}

struct Review: Codable {
    let date: String?
    let kind: String?
    let created: String?
    let summary: String?
    let data: ReviewData?
}
struct ReviewData: Codable { let indices: [ReviewIndex]?; let outlook: [String]? }
struct ReviewIndex: Codable, Hashable { let name: String; let price: Double?; let chg: Double? }

struct FavList: Codable { let favorites: [Fav] }
struct Fav: Codable, Identifiable, Hashable {
    let id: Int?
    let source: String
    let market: String
    let code: String
    let name: String?
    let date: String?
    let method: String?
    var key: String { market + code }
    /// 收藏里的市场：研判收藏存的是“A股/港股/纳斯达克…”，选股和盯盘存的是 cn / us
    var quoteMarket: String {
        if source == "stock" { return market }
        return market == "us" ? "纳斯达克" : "A股"
    }
}

struct Meta: Codable { let exported: String?; let version: String? }

// MARK: - 颜色（与电脑版一致）

extension Color {
    init(hex: String) {
        var v: UInt64 = 0
        Scanner(string: hex.replacingOccurrences(of: "#", with: "")).scanHexInt64(&v)
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}

enum PadTheme {
    static let up = Color(hex: "#F0605A")     // A 股习惯：红涨绿跌
    static let down = Color(hex: "#3CC48A")
    static let good = Color(hex: "#3CC48A")
    static let bad = Color(hex: "#F0605A")
    static let gold = Color(hex: "#E8B931")
    static let blue = Color(hex: "#5B8DEF")
    static func updown(_ x: Double?) -> Color { (x ?? 0) >= 0 ? up : down }
}

let METHOD_ORDER = ["筹码峰突破", "箱体突破", "假跌破回升", "底部三K反转", "涨停换筹", "三波下跌反弹", "二次涨停", "看涨吞没"]
let METHOD_COLORS: [String: Color] = ["筹码峰突破": Color(hex: "#5B8DEF"), "箱体突破": Color(hex: "#3CC48A"), "假跌破回升": Color(hex: "#F08A3C"),
                                      "底部三K反转": Color(hex: "#E8B931"), "涨停换筹": Color(hex: "#A178F0"), "三波下跌反弹": Color(hex: "#4FC3D9"),
                                      "二次涨停": Color(hex: "#E8607A"), "看涨吞没": Color(hex: "#9AA5B1")]
let FUND_COLORS: [String: Color] = ["优": PadTheme.good, "良": PadTheme.blue, "中": .secondary, "差": PadTheme.bad]
let FLOW_COLORS: [String: Color] = ["流入强": PadTheme.good, "流入": PadTheme.blue, "流出": PadTheme.bad]
let POLICY_COLORS: [String: Color] = ["政策·走强": Color(hex: "#E0559B"), "政策": Color(hex: "#B07CD8")]

func fmt(_ x: Double?, _ d: Int = 2) -> String { x.map { String(format: "%.\(d)f", $0) } ?? "—" }
func pctText(_ x: Double?, _ d: Int = 2) -> String { x.map { String(format: "%+.\(d)f%%", $0) } ?? "—" }
func signedText(_ x: Double?, _ d: Int = 2) -> String { x.map { String(format: "%+.\(d)f", $0) } ?? "—" }
