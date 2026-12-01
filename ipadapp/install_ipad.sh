#!/bin/zsh
# AI 盯盘助手 · 原生 iPad / iPhone App：编译、签名、安装
#   zsh ipadapp/install_ipad.sh          装到用数据线连着电脑的 iPad / iPhone（都连着时会让你选）（免费 Apple 账户签名 7 天有效，到期重跑本命令即可续签）
#   zsh ipadapp/install_ipad.sh sim      装到 iPad 模拟器里看效果（不用签名、不用 iPad）
# 可选环境变量：DEV=设备名或 iPhone/iPad（只装这一台）  TEAM=开发团队ID（自动找不到时用）  BID=Bundle ID（默认 io.github.aidingpan.ipad，被占用时换一个）
set -e
cd "$(dirname "$0")"
XC=/Applications/Xcode.app/Contents/Developer
if [[ ! -d $XC ]]; then
  echo "✗ 没有找到 Xcode：请先在 App Store 安装 Xcode（免费），装好后再运行本命令。"
  open "macappstore://apps.apple.com/app/id497799835" 2>/dev/null || true
  exit 1
fi
export DEVELOPER_DIR=$XC                   # 不改系统默认的开发工具路径，只对本脚本生效
BID=${BID:-io.github.aidingpan.ipad}
OUT=$PWD/build

# 1) 第一次使用 Xcode：同意许可、安装组件（需要输入一次电脑开机密码）
if ! xcodebuild -checkFirstLaunchStatus >/dev/null 2>&1; then
  echo "› 第一次使用 Xcode，需要同意许可并安装组件，下面会要求输入电脑开机密码："
  sudo xcodebuild -license accept
  sudo xcodebuild -runFirstLaunch
fi
# 2) iOS 平台（模拟器 / 真机编译都要，约 8 GB，只下载一次）
if ! xcrun simctl list runtimes 2>/dev/null | grep -q "iOS"; then
  echo "› 下载 iOS 平台（约 8 GB，只需一次）…"
  xcodebuild -downloadPlatform iOS
fi

if [[ "$1" == "sim" ]]; then
  echo "› 编译（模拟器）…"
  xcodebuild -project AIDingPanPad.xcodeproj -scheme AIDingPanPad -configuration Debug \
    -destination 'generic/platform=iOS Simulator' -derivedDataPath "$OUT" \
    PRODUCT_BUNDLE_IDENTIFIER=$BID CODE_SIGNING_ALLOWED=NO build -quiet
  APP="$OUT/Build/Products/Debug-iphonesimulator/AIDingPanPad.app"
  DEV=$(xcrun simctl list devices available -j | python3 -c "
import json,sys
d=json.load(sys.stdin)['devices']
pads=[x for k,v in d.items() if 'iOS' in k for x in v if 'iPad' in x['name']]
boot=[x for x in pads if x['state']=='Booted']
print((boot or pads or [{'udid':''}])[0]['udid'])")
  [[ -z $DEV ]] && { echo "✗ 没有可用的 iPad 模拟器"; exit 1; }
  xcrun simctl boot "$DEV" 2>/dev/null || true
  open "$XC/Applications/Simulator.app" 2>/dev/null || true
  xcrun simctl install "$DEV" "$APP"
  xcrun simctl launch "$DEV" "$BID"
  echo "✓ 已在 iPad 模拟器里打开"
  exit 0
fi

# 3) 找到连着的 iPad / iPhone（都连着时让你选；也可以用 DEV=名字 直接指定，例如 DEV=iPhone）
DEVJSON=$(mktemp)
xcrun devicectl list devices --json-output "$DEVJSON" >/dev/null 2>&1 || true
LIST=$(python3 - "$DEVJSON" "${DEV:-}" <<'PY'
import json,sys
try: ds=json.load(open(sys.argv[1]))["result"]["devices"]
except Exception: ds=[]
want=sys.argv[2].lower()
for d in ds:
    hp=d.get("hardwareProperties",{}); dp=d.get("deviceProperties",{})
    if hp.get("reality")!="physical" or hp.get("deviceType") not in ("iPad","iPhone"): continue
    name=(dp.get("name") or hp.get("deviceType")).replace(" ","_")
    if want and want not in (name+" "+hp.get("deviceType","")+" "+(hp.get("marketingName") or "")).lower(): continue
    print(hp.get("udid",""), name, hp.get("deviceType"))
PY
)
rm -f "$DEVJSON"
if [[ -z $LIST ]]; then
  echo "✗ 没有找到 iPad / iPhone。请用数据线把设备连到电脑，设备上点“信任这台电脑”，然后再运行一次。"
  echo "  （第一次还要在设备“设置 → 隐私与安全性 → 开发者模式”里打开开发者模式，设备会重启。）"
  exit 1
fi
N=$(echo "$LIST" | wc -l | tr -d ' ')
if (( N > 1 )); then
  echo "› 连着 $N 台设备："
  i=1; echo "$LIST" | while read u n t; do echo "   $i) $n（$t）"; i=$((i+1)); done
  printf "  装到哪一台？输入序号（直接回车＝全部）："; read PICK
  [[ -n $PICK ]] && LIST=$(echo "$LIST" | sed -n "${PICK}p")
fi

# 4) 开发团队 ID：先在 Xcode → 设置 → Accounts 里登录你的 Apple 账户
if [[ -z $TEAM ]]; then
  TEAM=$(defaults read com.apple.dt.Xcode IDEProvisioningTeamByIdentifier 2>/dev/null | grep -m1 -oE 'teamID = "?[A-Z0-9]{10}' | grep -oE '[A-Z0-9]{10}$' || true)
fi
if [[ -z $TEAM ]]; then   # 在 Xcode 的 Signing & Capabilities 里选过团队后，会写进工程文件
  TEAM=$(grep -m1 -oE 'DEVELOPMENT_TEAM = [A-Z0-9]{10}' AIDingPanPad.xcodeproj/project.pbxproj | grep -oE '[A-Z0-9]{10}$' || true)
fi
if [[ -z $TEAM ]]; then
  TEAM=$(security find-certificate -a -c "Apple Development" -p 2>/dev/null | openssl x509 -noout -subject 2>/dev/null | grep -m1 -oE 'OU *= *[A-Z0-9]{10}' | grep -oE '[A-Z0-9]{10}$' || true)
fi
if [[ -z $TEAM ]]; then
  echo "✗ 没有找到开发团队。请先在 Xcode → 设置（⌘,）→ Accounts 登录 Apple 账户；"
  echo "  然后在刚打开的工程里：左侧点 AIDingPanPad → Signing & Capabilities → Team 选“你的名字 (Personal Team)”，再运行一次。"
  open AIDingPanPad.xcodeproj 2>/dev/null || true
  echo "  如果已经登录，可以手动指定：TEAM=你的团队ID zsh ipadapp/install_ipad.sh（团队 ID 在 Xcode → 设置 → Accounts 里能看到）"
  exit 1
fi
echo "› 开发团队：$TEAM"

# 5) 编译 + 签名 + 安装（Xcode 自动创建证书和描述文件，自动登记设备）
EXP=$(date -v+7d "+%Y-%m-%d")
echo "$LIST" | while read UDID DNAME DTYPE; do
  echo "› 编译并签名：$DNAME（$DTYPE）…（第一次约 1–3 分钟）"
  xcodebuild -project AIDingPanPad.xcodeproj -scheme AIDingPanPad -configuration Release \
    -destination "platform=iOS,id=$UDID" -derivedDataPath "$OUT" \
    -allowProvisioningUpdates -allowProvisioningDeviceRegistration \
    DEVELOPMENT_TEAM=$TEAM PRODUCT_BUNDLE_IDENTIFIER=$BID CODE_SIGN_STYLE=Automatic build -quiet < /dev/null
  APP="$OUT/Build/Products/Release-iphoneos/AIDingPanPad.app"
  echo "› 安装到 $DNAME…"
  xcrun devicectl device install app --device "$UDID" "$APP" < /dev/null
  xcrun devicectl device process launch --device "$UDID" "$BID" >/dev/null 2>&1 < /dev/null || \
    echo "  第一次装好后，设备上要先信任开发者：设置 → 通用 → VPN与设备管理 → 你的 Apple 账户 → 信任，然后再点 App 图标打开。"
  echo "✓ 已装到 $DNAME。免费账户签名 7 天有效（约到 $EXP），到期前再运行一次本命令即可续签，App 里的设置不会丢。"
done
