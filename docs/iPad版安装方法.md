# AI 盯盘助手 · iPad / iPhone / 安卓手机安装方法

- **iPad、iPhone**：装同一个原生 App（第一节），离家可用。iPhone 上是底部标签栏的手机布局。
- **安卓手机、折叠屏（如三星 Galaxy Z Fold6）**：用网页版 + Tailscale（第三节），离家可用。

iPad 版有两种，按需要选：

| | 原生 iPad App（推荐，离家可用） | 局域网网页版 |
|---|---|---|
| 在哪能用 | iPad 能上网就行，**不用和电脑在同一个 Wi-Fi** | 只能在和电脑同一个 Wi-Fi 下 |
| 数据从哪来 | 电脑每分钟把选股、复盘、收藏同步到 **iCloud 云盘**，iPad 从 iCloud 读；实时行情 iPad 直接取 | 直接连电脑 |
| 安装 | 需要 Xcode + 免费 Apple 账户签名，**每 7 天续签一次**（运行一条命令） | Safari“添加到主屏幕” |

两种都只能查看，不能修改数据。选股、复盘都由电脑计算：电脑关机或睡眠时不会更新，iPad 上看到的是电脑最后一次同步的结果（看左下角的“数据日期”和“电脑同步于”）。

---

## 一、原生 iPad App

### 1. 电脑端（一次）

1. 电脑上打开 AI 盯盘助手 App，点右上角 **手机访问**，打开 **同步到 iCloud 云盘**（已经替你打开了）。
   iCloud 云盘里会出现 **AI盯盘** 文件夹，里面有 scan.json、review.json、favorites.json、meta.json。
2. 从 App Store 安装 **Xcode**（免费，约 10 GB；已经替你打开了 App Store 里的 Xcode 页面，点“获取”即可）。
3. 打开一次 Xcode：**设置（⌘,）→ Accounts → 左下角 + → Apple ID**，登录你的 Apple 账户（免费账户就行，不用付费开发者）。
4. 在 Xcode 里打开 `~/stock_platform/ipadapp/AIDingPanPad.xcodeproj`：左侧点最上面的 **AIDingPanPad** → 中间 **Signing & Capabilities** → **Team** 选“你的名字 (Personal Team)”。只需选一次，之后脚本会自动读取。

### 2. 第一次装到 iPad / iPhone（约 10 分钟，大部分是下载）

iPhone 和 iPad 步骤完全一样，下面写的“iPad”换成“iPhone”即可。两台都用数据线连着时，脚本会列出来让你选（直接回车＝两台都装）；也可以指定一台：`DEV=iPhone zsh ~/stock_platform/ipadapp/install_ipad.sh`。

1. 用数据线把 iPad 连到电脑，iPad 上点 **信任这台电脑**。
2. iPad 打开 **设置 → 隐私与安全性 → 开发者模式**，打开后 iPad 会重启，重启后再确认一次。
   （看不到“开发者模式”这一项的话，先做下面第 3 步，装过一次后就会出现。）
3. 在电脑“终端”里运行：

   ```bash
   zsh ~/stock_platform/ipadapp/install_ipad.sh
   ```

   第一次会要求输入**电脑开机密码**（Xcode 同意许可、安装组件），并自动下载 iOS 平台（约 8 GB）。
4. 装好后，第一次打开前要信任开发者：iPad **设置 → 通用 → VPN与设备管理 → 你的 Apple 账户 → 信任**。
5. 打开 iPad 上的 **AI盯盘**，点“选择‘AI盯盘’文件夹”→ **浏览 → iCloud 云盘 → AI盯盘** → 打开。只需选一次。
   （iPad 的 iCloud 云盘要打开，并且和电脑登录同一个 Apple 账户。）

### 3. 每 7 天续签一次

免费 Apple 账户签的 App 7 天后会打不开。到期前把 iPad 连到电脑（数据线，或同一 Wi-Fi 下已配对过也可以），重新运行同一条命令即可，App 里的设置不会丢：

```bash
zsh ~/stock_platform/ipadapp/install_ipad.sh
```

脚本最后会提示这次签名大约用到哪天。

### 4. App 里有什么

| 页面 | 内容 |
|---|---|
| 主力选股 | 8 种形态信号；业绩 / 上升通道 / 主力资金 / 政策方向筛选；横屏左列表右详情，竖屏点开弹出详情 |
| 多条件强势股 | 全市场上升通道股票，一键“四个条件同时满足” |
| 行情 | 输入代码看实时行情、五档、分时、日 K（A 股 / 港股 / 美股），交易时段每 15 秒刷新；iPad 直接取腾讯行情 |
| 每日复盘 | 电脑在收盘后自动生成的复盘 |
| 收藏 | 电脑上收藏的股票，附实时价 |

从后台切回 App 时会自动重新读取 iCloud；也可以点右上角刷新。

### 5. 常见问题

- **运行脚本提示“没有找到 Xcode”**：先在 App Store 装好 Xcode。
- **提示“没有找到开发团队”**：在 Xcode → 设置 → Accounts 登录 Apple 账户后再运行。
- **提示 Bundle ID 不可用**（被别人用过）：换一个名字再运行，例如 `BID=io.github.aidingpan.ipad2 zsh ~/stock_platform/ipadapp/install_ipad.sh`，以后续签也用同一个名字。
- **App 打不开 / 闪退**：多半是 7 天签名到期了，连上电脑重跑脚本。
- **数据日期不是今天**：电脑没开或睡眠了；电脑 App 开着时每分钟同步一次。
- **读不到数据**：确认电脑“手机访问”里的“同步到 iCloud 云盘”是开的；iPad 上在“数据来源”页重新选一次 AI盯盘 文件夹。

---

## 二、局域网网页版（不装 Xcode 时的替代）

1. 电脑 App 右上角 **手机访问** → 打开开关。
2. iPad 用相机扫弹窗里的二维码（会自动进入 iPad 版），或在 Safari 输入弹窗里的“iPad 版”地址。
3. Safari 点 **分享 → 添加到主屏幕**。地址末尾的 `?t=访问码` 不要删。

只在和电脑同一个 Wi-Fi 下可用；电脑换了局域网地址时要重新添加。

---

## 三、安卓手机 / 三星 Fold6：网页版 + Tailscale（离家可用）

安卓用不了苹果的 App，改用网页版。Tailscale 是免费的私人网络工具：电脑和手机登录同一个账号后，手机在任何网络下（手机流量、别处的 Wi-Fi）都能连到家里的电脑，而且只有你账号里的设备能访问，不对公网开放。

1. **电脑**：打开 Tailscale（已经装好，菜单栏里的图标），点 **Log in** 用你的账号登录（可以用 Google / Microsoft / Apple 账号），确认状态是 Connected。
2. **手机**：在 Google Play / Galaxy Store 安装 **Tailscale**，登录**同一个账号**，打开连接开关。
3. 电脑 AI 盯盘助手 App 右上角 **手机访问** → 打开开关，下面“离家使用”里会出现 **外网地址** 和二维码（地址以 `http://100.` 开头）。
4. 手机用相机扫这个二维码，或在 Chrome 里输入外网地址打开。
5. Chrome 右上角 ⋮ → **添加到主屏幕**，以后点图标就能打开。地址末尾的 `?t=访问码` 不要删。

说明：
- 这种方式是直接连电脑，所以**电脑要开着、App 要开着、不能睡眠**；电脑关了手机就打不开（这点和 iPad / iPhone App 不同，它们能看到 iCloud 里最后一次的结果）。
- 只能查看，不能修改数据。行情、复盘、选股、收藏都有；Fold6 展开后屏幕较宽，也可以把地址里的 `m.html` 换成 `pad.html` 用 iPad 版布局。
- 手机上 Tailscale 的连接开关要开着才能访问；不用时关掉也不影响其它上网。
- 苹果设备也可以用这个方式（不想每 7 天续签时），iPhone / iPad 装 App Store 里的 Tailscale 即可。
