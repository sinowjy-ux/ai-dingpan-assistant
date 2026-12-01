import Foundation

/// 实时行情：iPad 直接取腾讯行情（https），不经过电脑。解析规则与电脑端 live.py 一致。
struct Quote {
    var name = "", code = "", sym = ""
    var price: Double?, prevClose: Double?, open: Double?, high: Double?, low: Double?
    var chg: Double?, chgAmt: Double?, volume: Double?, amount: Double?, turnover: Double?
    var pe: Double?, pb: Double?, mcap: Double?, floatMcap: Double?, amplitude: Double?, volRatio: Double?
    var limitUp: Double?, limitDown: Double?, time = ""
    var bids: [(Double, Double)] = [], asks: [(Double, Double)] = []
    var isA: Bool { ["sh", "sz", "bj"].contains(String(sym.prefix(2))) }
}

struct MinutePoint: Identifiable { let id: Int; let time: String; let price: Double; let avg: Double?; let vol: Double }
struct KBar: Identifiable { let id: Int; let date: String; let open: Double, close: Double, high: Double, low: Double, vol: Double }

enum QuoteService {
    static func symbol(_ code: String, _ market: String) -> String? {
        let raw = code.trimmingCharacters(in: .whitespaces).uppercased()
        let c = raw.components(separatedBy: ".").first ?? raw
        if raw.hasPrefix("^") || raw.isEmpty { return nil }
        if raw.hasSuffix(".SS") { return "sh" + c }
        if raw.hasSuffix(".SZ") { return "sz" + c }
        if raw.hasSuffix(".HK") || market == "港股" {
            let n = String(c.drop(while: { $0 == "0" }))
            return "hk" + String(repeating: "0", count: max(0, 5 - n.count)) + n
        }
        if market == "A股" {
            if c.hasPrefix("4") || c.hasPrefix("8") || c.hasPrefix("92") { return "bj" + c }
            return (c.hasPrefix("6") || c.hasPrefix("5") ? "sh" : "sz") + c
        }
        return "us" + raw.replacingOccurrences(of: "-", with: ".")
    }

    private static let gbk = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))

    private static func get(_ url: String) async throws -> Data {
        guard let u = URL(string: url) else { throw URLError(.badURL) }
        var req = URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        let (d, _) = try await URLSession.shared.data(for: req)
        return d
    }

    private static func f(_ s: String?) -> Double? { s.flatMap { Double($0) } }

    static func quote(_ sym: String) async throws -> Quote? {
        let d = try await get("https://qt.gtimg.cn/q=" + sym)
        let t = String(data: d, encoding: gbk) ?? String(decoding: d, as: UTF8.self)
        let parts = t.components(separatedBy: "\"")
        guard parts.count > 1 else { return nil }
        let x = parts[1].components(separatedBy: "~")
        guard x.count > 50, let px = f(x[3]), px > 0 else { return nil }
        var q = Quote()
        q.sym = sym; q.name = x[1]; q.code = x[2]; q.price = px
        q.prevClose = f(x[4]); q.open = f(x[5]); q.high = f(x[33]); q.low = f(x[34]); q.chgAmt = f(x[31]); q.chg = f(x[32])
        let a = q.isA
        let vol = f(x[6]) ?? 0, amt = f(x[37]) ?? 0
        // A 股成交量：主板 / 创业板是“手”，科创板是“股”——按成交额判断，统一成“手”
        if a, vol > 0, amt > 0, abs(amt * 1e4 / (vol * 100 * px) - 1) >= 0.5 { q.volume = vol / 100 } else { q.volume = vol }
        q.amount = a ? amt / 1e4 : amt
        q.turnover = f(x[38]); q.pe = f(x[39]); q.amplitude = f(x[43]); q.floatMcap = f(x[44]); q.mcap = f(x[45]); q.pb = f(x[46])
        if a { q.limitUp = f(x[47]); q.limitDown = f(x[48]); q.volRatio = f(x[49]) }
        q.bids = (0..<5).map { (f(x[9 + 2 * $0]) ?? 0, f(x[10 + 2 * $0]) ?? 0) }
        q.asks = (0..<5).map { (f(x[19 + 2 * $0]) ?? 0, f(x[20 + 2 * $0]) ?? 0) }
        let ts = x[30]
        if ts.count >= 14, ts.prefix(8).allSatisfy(\.isNumber) {
            let c = Array(ts)
            q.time = "\(String(c[0..<4]))-\(String(c[4..<6]))-\(String(c[6..<8])) \(String(c[8..<10])):\(String(c[10..<12])):\(String(c[12..<14]))"
        } else { q.time = ts }
        return q
    }

    static func minute(_ sym: String) async throws -> (String, [MinutePoint]) {
        let d = try await get("https://web.ifzq.gtimg.cn/appstock/app/minute/query?code=" + sym)
        guard let j = try JSONSerialization.jsonObject(with: d) as? [String: Any],
              let data = (j["data"] as? [String: Any])?[sym] as? [String: Any],
              let inner = data["data"] as? [String: Any], let rows = inner["data"] as? [String] else { return ("", []) }
        let date = inner["date"] as? String ?? ""
        let a = ["sh", "sz", "bj"].contains(String(sym.prefix(2)))
        var out: [MinutePoint] = [], prev = 0.0
        for (i, r) in rows.enumerated() {
            let p = r.split(separator: " ").map(String.init)
            guard p.count >= 3, let price = Double(p[1]) else { continue }
            let cv = Double(p[2]) ?? 0
            var avg: Double? = nil
            if a, p.count > 3, let camt = Double(p[3]), cv > 0 {
                avg = camt / (cv * 100)
                if let v = avg, abs(v / price - 1) > 0.5 { avg = camt / cv }   // 科创板单位是“股”
            }
            let t = p[0].count >= 4 ? String(p[0].prefix(2)) + ":" + String(p[0].dropFirst(2).prefix(2)) : p[0]
            out.append(MinutePoint(id: i, time: t, price: price, avg: avg, vol: max(cv - prev, 0)))
            prev = cv
        }
        return (date, out)
    }

    static func kline(_ sym: String, days: Int = 120) async throws -> [KBar] {
        let d = try await get("https://web.ifzq.gtimg.cn/appstock/app/fqkline/get?param=\(sym),day,,,\(days),qfq")
        guard let j = try JSONSerialization.jsonObject(with: d) as? [String: Any],
              let data = (j["data"] as? [String: Any])?[sym] as? [String: Any] else { return [] }
        let arr = (data["qfqday"] as? [[Any]]) ?? (data["day"] as? [[Any]]) ?? []
        func num(_ v: Any) -> Double { (v as? String).flatMap(Double.init) ?? (v as? Double) ?? 0 }
        return arr.enumerated().compactMap { i, r in
            guard r.count >= 6, let date = r[0] as? String else { return nil }
            return KBar(id: i, date: date, open: num(r[1]), close: num(r[2]), high: num(r[3]), low: num(r[4]), vol: num(r[5]))
        }
    }

    /// A 股交易时段（北京时间 9:15–11:30、13:00–15:00，工作日）——这个时段才自动刷新
    static func tradingNow() -> Bool {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let c = cal.dateComponents([.weekday, .hour, .minute], from: Date())
        guard let w = c.weekday, (2...6).contains(w), let h = c.hour, let m = c.minute else { return false }
        let t = h * 100 + m
        return (915...1130).contains(t) || (1300...1500).contains(t)
    }
}
