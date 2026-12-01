import Foundation
import SwiftUI

/// 数据来源：iCloud 云盘里的“AI盯盘”文件夹（电脑 App 每分钟同步）。第一次由用户在“文件”里选一次，之后用书签记住。
@MainActor
final class PadStore: ObservableObject {
    enum Section: String, CaseIterable, Identifiable {
        case pick = "主力选股", strong = "多条件强势股", quote = "行情", review = "每日复盘", fav = "收藏", setup = "数据来源"
        var id: String { rawValue }
        var icon: String {
            switch self {
            case .pick: return "magnifyingglass"
            case .strong: return "star.fill"
            case .quote: return "chart.xyaxis.line"
            case .review: return "newspaper"
            case .fav: return "star"
            case .setup: return "icloud"
            }
        }
    }

    @Published var section: Section? = .pick
    @Published var scan: ScanResult?
    @Published var review: Review?
    @Published var favs: [Fav] = []
    @Published var meta: Meta?
    @Published var folderName: String?
    @Published var loading = false
    @Published var error: String?
    @Published var lastLoad: Date?
    /// 行情页要显示的股票（从选股、强势股、收藏点过来）
    @Published var quoteCode = UserDefaults.standard.string(forKey: "quoteCode") ?? "600519"
    @Published var quoteMarket = UserDefaults.standard.string(forKey: "quoteMarket") ?? "A股"

    private let bookmarkKey = "icloudFolderBookmark"
    var hasFolder: Bool { debugDir != nil || UserDefaults.standard.data(forKey: bookmarkKey) != nil }
    /// 仅调试版：模拟器里用环境变量 PAD_DATA_DIR 直接指定数据文件夹（正式版不含这段）
    private var debugDir: URL? {
        #if DEBUG
        if let p = ProcessInfo.processInfo.environment["PAD_DATA_DIR"], !p.isEmpty { return URL(fileURLWithPath: p, isDirectory: true) }
        #endif
        return nil
    }

    func showQuote(_ code: String, _ market: String = "A股") {
        quoteCode = code; quoteMarket = market
        UserDefaults.standard.set(code, forKey: "quoteCode"); UserDefaults.standard.set(market, forKey: "quoteMarket")
        section = .quote
    }

    /// 用户在“文件”里选好文件夹后调用
    func setFolder(_ url: URL) {
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        do {
            #if os(iOS)
            let data = try url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
            #else
            let data = try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
            #endif
            UserDefaults.standard.set(data, forKey: bookmarkKey)
            error = nil
            Task { await load() }
        } catch {
            self.error = "记不住这个文件夹：\(error.localizedDescription)"
        }
    }

    private func folderURL() -> URL? {
        if let d = debugDir { return d }
        guard let data = UserDefaults.standard.data(forKey: bookmarkKey) else { return nil }
        var stale = false
        #if os(iOS)
        let url = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
        #else
        let url = try? URL(resolvingBookmarkData: data, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale)
        #endif
        if let url, stale { setFolder(url) }
        return url
    }

    func load() async {
        guard let dir = folderURL() else { error = nil; return }
        loading = true; defer { loading = false }
        folderName = dir.lastPathComponent
        let result = await Task.detached(priority: .userInitiated) { () -> (ScanResult?, Review?, [Fav]?, Meta?, String?) in
            let ok = dir.startAccessingSecurityScopedResource()
            defer { if ok { dir.stopAccessingSecurityScopedResource() } }
            var errs: [String] = []
            func read<T: Decodable>(_ name: String, _ t: T.Type) -> T? {
                let u = dir.appendingPathComponent(name)
                try? FileManager.default.startDownloadingUbiquitousItem(at: u)   // iCloud 上还没下载到本机的先下载
                var out: T?
                var cerr: NSError?
                NSFileCoordinator().coordinate(readingItemAt: u, options: [], error: &cerr) { url in
                    do { out = try JSONDecoder().decode(T.self, from: Data(contentsOf: url)) }
                    catch { errs.append("\(name)：\(error.localizedDescription)") }
                }
                if let cerr { errs.append("\(name)：\(cerr.localizedDescription)") }
                return out
            }
            let s = read("scan.json", ScanResult.self)
            let r = read("review.json", Review.self)
            let f = read("favorites.json", FavList.self)?.favorites
            let m = read("meta.json", Meta.self)
            return (s, r, f, m, errs.isEmpty ? nil : errs.joined(separator: "\n"))
        }.value
        if let s = result.0 { scan = s }
        if let r = result.1 { review = r }
        if let f = result.2 {
            var seen = Set<String>()
            favs = f.filter { seen.insert($0.key).inserted }
        }
        if let m = result.3 { meta = m }
        error = result.0 == nil ? (result.4 ?? "没有读到 scan.json，请确认选的是 iCloud 云盘里的“AI盯盘”文件夹") : nil
        lastLoad = Date()
    }
}
