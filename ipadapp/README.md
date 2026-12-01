# AI 盯盘助手 · 原生 iPad App

SwiftUI，iPadOS 17+，只读。安装和续签方法见 `release/docs/iPad版安装方法.md`。

- 数据：电脑端 `server.py` 的 iCloud 同步（`icloud_loop`，App“手机访问”里开关）每分钟把 `/api/screener`、`/api/review`、`/api/db/favorites` 写到 iCloud 云盘“AI盯盘”文件夹；iPad 用 `.fileImporter` 选一次文件夹，存书签，之后用 `NSFileCoordinator` 读取。
- 行情：`QuoteService.swift` 直接取腾讯 `qt.gtimg.cn` / `web.ifzq.gtimg.cn`（https），解析规则与 `live.py` 一致。
- 工程：`AIDingPanPad.xcodeproj` 用文件夹同步（objectVersion 77），`AIDingPanPad/` 里的文件自动纳入编译，不用改工程文件。
- 编译安装：`zsh install_ipad.sh`（真机，免费账户 7 天续签）/ `zsh install_ipad.sh sim`（模拟器）。
- 图标：`tools/make_ios_icon.swift`（与 Mac 版同一图案，铺满、无透明）。
