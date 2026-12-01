import SwiftUI
import CoreImage.CIFilterBuiltins

// MARK: - 手机访问（beta.2）：开关局域网手机网页版，显示地址和二维码。手机只读，带访问码。

@MainActor
final class MobileModel: ObservableObject {
    @Published var info: JV = .null
    @Published var busy = false
    @Published var error: String?
    @Published var show = false
    @Published var copied = false
    @Published var copiedPad = false
    @Published var copiedTS = false
    let api = Backend.shared

    var on: Bool { info["on"].bool }
    var url: String { info["url"].str }
    var padURL: String { info["pad_url"].str }

    @Published var icloud: JV = .null
    func load() async {
        do { info = try await api.get("/api/mobile", JV.self, timeout: 10); error = nil }
        catch { self.error = error.localizedDescription }
        icloud = (try? await api.get("/api/icloud", JV.self, timeout: 10)) ?? .null
    }
    func setICloud(_ v: Bool) async {
        busy = true; defer { busy = false }
        do { icloud = try await api.post("/api/icloud", ["on": v ? 1 : 0], timeout: 120); error = nil }
        catch { self.error = error.localizedDescription }
    }

    func set(_ v: Bool) async {
        busy = true; defer { busy = false }
        do { info = try await api.post("/api/mobile", ["on": v ? 1 : 0], timeout: 10); error = nil }
        catch { self.error = error.localizedDescription }
    }
}

func qrImage(_ text: String, scale: CGFloat = 8) -> NSImage? {
    let f = CIFilter.qrCodeGenerator()
    f.message = Data(text.utf8)
    f.correctionLevel = "M"
    guard let out = f.outputImage?.transformed(by: CGAffineTransform(scaleX: scale, y: scale)) else { return nil }
    let rep = NSCIImageRep(ciImage: out)
    let img = NSImage(size: rep.size)
    img.addRepresentation(rep)
    return img
}

struct MobileButton: View {
    @StateObject private var m = MobileModel()
    var body: some View {
        Button { m.copied = false; m.copiedPad = false; m.copiedTS = false; m.show = true; Task { await m.load() } } label: {
            Label("手机访问", systemImage: "iphone").labelStyle(.titleAndIcon).font(.system(size: 12))
        }
        .help("在同一 Wi-Fi 下用手机、iPad 浏览器查看行情、复盘、选股和收藏")
        .popover(isPresented: $m.show, arrowEdge: .bottom) { MobileSheet().environmentObject(m) }
    }
}

struct MobileSheet: View {
    @EnvironmentObject var m: MobileModel
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Toggle("", isOn: Binding(get: { m.on }, set: { v in Task { await m.set(v) } }))
                    .toggleStyle(.switch).labelsHidden().disabled(m.busy)
                Text("手机访问").font(.system(size: 16, weight: .semibold))
                Text(m.on ? "已开启" : "已关闭").font(.system(size: 12)).foregroundColor(m.on ? Theme.green : Theme.faint)
                Spacer()
            }
            Text("手机和这台电脑连同一个 Wi-Fi，用手机相机扫下面的二维码，或在手机浏览器输入地址。手机上只能查看，不能修改数据；电脑睡眠或 App 退出后手机就打不开了。")
                .font(.system(size: 12)).foregroundColor(Theme.dim).fixedSize(horizontal: false, vertical: true)
            if m.on, !m.url.isEmpty {
                HStack(alignment: .top, spacing: 14) {
                    if let img = qrImage(m.url) {
                        Image(nsImage: img).interpolation(.none).resizable().frame(width: 150, height: 150)
                            .padding(8).background(Color.white).clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("地址").font(.system(size: 11)).foregroundColor(Theme.dim)
                        Text(m.url).font(monoF(12)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        Button(m.copied ? "已复制" : "复制地址") {
                            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(m.url, forType: .string); m.copied = true
                        }
                        Text("访问码 \(m.info["token"].str) 已包含在地址里。iPhone、iPad 上可在 Safari 点“分享 → 添加到主屏幕”，当作 App 使用。iPad 扫同一个二维码会自动打开 iPad 版。")
                            .font(.system(size: 11)).foregroundColor(Theme.dim).fixedSize(horizontal: false, vertical: true)
                        if !m.info["lan"].bool {
                            Text("没有检测到局域网地址，请确认电脑已连上 Wi-Fi。").font(.system(size: 11)).foregroundColor(Theme.red)
                        }
                    }
                }
                if !m.padURL.isEmpty {
                    HStack(spacing: 8) {
                        Text("iPad 版").font(.system(size: 11, weight: .semibold)).foregroundColor(Theme.dim)
                        Text(m.padURL).font(monoF(11)).textSelection(.enabled).lineLimit(1).truncationMode(.middle)
                        Button(m.copiedPad ? "已复制" : "复制") {
                            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(m.padURL, forType: .string); m.copiedPad = true
                        }
                    }
                }
                Divider()
                Text("离家使用（安卓手机、折叠屏也可以）").font(.system(size: 13, weight: .semibold))
                if case let ts = m.info["ts_url"].str, !ts.isEmpty {
                    HStack(alignment: .top, spacing: 14) {
                        if let img = qrImage(ts, scale: 6) {
                            Image(nsImage: img).interpolation(.none).resizable().frame(width: 110, height: 110)
                                .padding(6).background(Color.white).clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            Text("外网地址（Tailscale）").font(.system(size: 11)).foregroundColor(Theme.dim)
                            Text(ts).font(monoF(11)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                            Button(m.copiedTS ? "已复制" : "复制外网地址") {
                                NSPasteboard.general.clearContents(); NSPasteboard.general.setString(ts, forType: .string); m.copiedTS = true
                            }
                            Text("手机装 Tailscale 并登录和电脑同一个账号，打开 Tailscale 的连接开关后，用手机流量或任何 Wi-Fi 都能打开这个地址。只有你自己账号里的设备能访问，不对公网开放。")
                                .font(.system(size: 11)).foregroundColor(Theme.dim).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                } else {
                    Text("想在外面用手机流量访问：电脑和手机都装免费的 Tailscale，登录同一个账号并打开连接，这里会出现外网地址和二维码。")
                        .font(.system(size: 11)).foregroundColor(Theme.dim).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text("已关闭。打开右上角开关后会显示二维码。").font(.system(size: 12)).foregroundColor(Theme.faint)
            }
            Divider()
            HStack(spacing: 10) {
                Toggle("", isOn: Binding(get: { m.icloud["on"].bool }, set: { v in Task { await m.setICloud(v) } }))
                    .toggleStyle(.switch).labelsHidden().disabled(m.busy || !m.icloud["available"].bool)
                Text("同步到 iCloud 云盘").font(.system(size: 14, weight: .semibold))
                Text(m.icloud["on"].bool ? "已开启" : "已关闭").font(.system(size: 12)).foregroundColor(m.icloud["on"].bool ? Theme.green : Theme.faint)
                Spacer()
            }
            Text(m.icloud["available"].bool
                 ? "给 iPad App 离家使用：每分钟把选股结果、复盘、收藏写到 iCloud 云盘的“AI盯盘”文件夹，iPad App 从那里读取（实时行情由 iPad 直接获取）。电脑需要开着才会更新。"
                 : "这台电脑没有打开 iCloud 云盘，无法同步。")
                .font(.system(size: 11)).foregroundColor(Theme.dim).fixedSize(horizontal: false, vertical: true)
            if m.icloud["on"].bool, !m.icloud["last"].str.isEmpty {
                Text("最近同步 \(m.icloud["last"].str)").font(.system(size: 11)).foregroundColor(Theme.dim)
            }
            if !m.icloud["error"].str.isEmpty { Text(m.icloud["error"].str).font(.system(size: 11)).foregroundColor(Theme.red) }
            if let e = m.error { Text(e).font(.system(size: 11)).foregroundColor(Theme.red) }
        }
        .padding(16).frame(width: 460)
    }
}
