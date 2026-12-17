#!/bin/zsh
# 在 Mac 上打发布包：zsh macapp/package_release.sh          （加 install：同时装进“应用程序”并打开，不打开 GitHub 网页）
#
# 产出（放在桌面“AI盯盘助手_v版本号_发布包”文件夹里）：
#   GitHub上传/            —— 里面 7 个文件全部拖进 GitHub“新建发行版”网页（脚本最后会自动打开这个网页，说明已填好）
#   百度网盘上传/AI盯盘助手_v版本号/ —— 整个文件夹拖进百度网盘“AI盯盘助手”目录
#
# 运行环境（Python + numpy）沿用 v1.0.0-beta.2 安装包里自带的那一份，会先下载上一版 dmg 并核对校验值。
# Windows 安装包和演示视频不在这里生成：先把它们下载到“下载”文件夹，脚本会自动放进两个上传文件夹。
set -e
cd "$(dirname "$0")/.."
ROOT=$PWD
VER=$(sed -nE 's/.*"version": *"([^"]+)".*/\1/p' VERSION.json)
BUILD=$(sed -nE 's/.*"build": *"([^"]+)".*/\1/p' VERSION.json)
PREV=v1.0.0-beta.2
PREV_DMG_SHA=325387cebb77a9c994a26e99d15fefc28822eea416510b496da17dff3bd97f86
PREV_URL=https://github.com/sinowjy-ux/ai-dingpan-assistant/releases/download/$PREV/AIDingPan_${PREV}_mac.dmg

OUT="$HOME/Desktop/AI盯盘助手_v${VER}_发布包"
GH="$OUT/GitHub上传"
BD="$OUT/百度网盘上传/AI盯盘助手_v${VER}"
WORK=$(mktemp -d)
APP="$WORK/stage/AI盯盘助手.app"
trap 'hdiutil detach "$WORK/mnt" -force -quiet 2>/dev/null; rm -rf "$WORK"' EXIT
rm -rf "$OUT"; mkdir -p "$GH" "$BD/Mac版" "$BD/Windows版" "$APP/Contents/MacOS" "$APP/Contents/Resources" "$WORK/icon.iconset"
echo "› 版本 $VER（build $BUILD）"

echo "› 编译 SwiftUI（Apple 芯片 + Intel）"
for arch in arm64 x86_64; do
  swiftc -O -parse-as-library -swift-version 5 -target $arch-apple-macos14.0 \
    macapp/Sources/*.swift -o "$WORK/AIDingPan_$arch"
done
lipo -create "$WORK/AIDingPan_arm64" "$WORK/AIDingPan_x86_64" -output "$APP/Contents/MacOS/AIDingPan"

echo "› 生成图标"
swiftc -O macapp/tools/make_icon.swift -o "$WORK/make_icon"
for s in 16 32 64 128 256 512 1024; do "$WORK/make_icon" $s "$WORK/icon_$s.png"; done
I="$WORK/icon.iconset"
cp "$WORK/icon_16.png" "$I/icon_16x16.png";      cp "$WORK/icon_32.png" "$I/icon_16x16@2x.png"
cp "$WORK/icon_32.png" "$I/icon_32x32.png";      cp "$WORK/icon_64.png" "$I/icon_32x32@2x.png"
cp "$WORK/icon_128.png" "$I/icon_128x128.png";   cp "$WORK/icon_256.png" "$I/icon_128x128@2x.png"
cp "$WORK/icon_256.png" "$I/icon_256x256.png";   cp "$WORK/icon_512.png" "$I/icon_256x256@2x.png"
cp "$WORK/icon_512.png" "$I/icon_512x512.png";   cp "$WORK/icon_1024.png" "$I/icon_512x512@2x.png"
iconutil -c icns "$I" -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>AI盯盘助手</string>
  <key>CFBundleDisplayName</key><string>AI 盯盘助手</string>
  <key>CFBundleIdentifier</key><string>io.github.aidingpan.assistant</string>
  <key>CFBundleExecutable</key><string>AIDingPan</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0.0</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>LSApplicationCategoryType</key><string>public.app-category.finance</string>
  <key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
</dict></plist>
PLIST

echo "› 运行环境：下载 $PREV 安装包，取出自带的 Python"
curl -fL --progress-bar -o "$WORK/prev.dmg" "$PREV_URL"
[[ "$(shasum -a 256 "$WORK/prev.dmg" | cut -d' ' -f1)" == "$PREV_DMG_SHA" ]] || { echo "上一版安装包校验值不对，停止"; exit 1; }
MNT="$WORK/mnt"; mkdir -p "$MNT"
hdiutil attach -nobrowse -readonly -mountpoint "$MNT" "$WORK/prev.dmg" >/dev/null
ditto "$MNT/AI盯盘助手.app/Contents/Resources/python-arm64"  "$APP/Contents/Resources/python-arm64"
ditto "$MNT/AI盯盘助手.app/Contents/Resources/python-x86_64" "$APP/Contents/Resources/python-x86_64"
hdiutil detach "$MNT" -quiet

echo "› 程序代码"
A="$APP/Contents/Resources/app"
git -c core.quotepath=off ls-files | grep -vE '^(docs/|macapp/|ipadapp/|README|\.gitignore|\.github/|LICENSE$)' | grep -v '\.gitkeep$' |
while IFS= read -r f; do mkdir -p "$A/$(dirname "$f")"; cp "$f" "$A/$f"; done
cp LICENSE "$A/LICENSE.txt"
mkdir -p "$A/data" "$A/screener/cache/klines" "$A/monitor/cache"
# 页面引用的脚本和样式加“版本 + 打包时间”参数：升级后浏览器一定重新下载，不会用缓存里的旧文件
TAG="$VER.$(date +%Y%m%d%H%M%S)"
for h in "$A"/static/*.html; do
  perl -pi -e 's#((?:href|src)="/(?:common\.css|theme\.css|common\.js|vendor/echarts\.min\.js))"#$1?v='"$TAG"'"#g' "$h"
done

xattr -cr "$APP" 2>/dev/null || true
codesign --force --deep -s - "$APP"

echo "› 生成 dmg"
S="$WORK/stage"
ln -s /Applications "$S/应用程序"
cp docs/说明书.html docs/更新日志.md docs/反馈模板.txt docs/首次打开必读-mac.txt "$S/"
cp LICENSE "$S/LICENSE.txt"
DMG="$GH/AIDingPan_v${VER}_mac.dmg"
hdiutil create -volname "AI盯盘助手 v$VER" -srcfolder "$S" -fs APFS -format UDZO -ov "$DMG" >/dev/null

echo "› 自检：挂载新 dmg，启动后台引擎"
hdiutil attach -nobrowse -readonly -mountpoint "$MNT" "$DMG" >/dev/null
T="$WORK/selftest"; ditto "$MNT/AI盯盘助手.app/Contents/Resources/app" "$T"
PY="$MNT/AI盯盘助手.app/Contents/Resources/python-$(uname -m)/bin/python3"
(cd "$T" && PORT=8791 NO_SCHEDULER=1 PYTHONNOUSERSITE=1 "$PY" -u server.py >"$WORK/selftest.log" 2>&1 &)
ok=0; for i in {1..40}; do sleep 0.5; curl -fs http://127.0.0.1:8791/api/db/summary >/dev/null && { ok=1; break; }; done
curl -fs -X POST http://127.0.0.1:8791/api/shutdown >/dev/null 2>&1 || true
sleep 1; hdiutil detach "$MNT" -quiet || hdiutil detach "$MNT" -force -quiet
[[ $ok == 1 ]] && echo "  ✓ 后台引擎能正常启动" || { echo "  ✗ 后台引擎没起来，日志："; tail -20 "$WORK/selftest.log"; exit 1; }

echo "› 找 Windows 安装包和演示视频（在“下载”文件夹里）"
DL="$HOME/Downloads"
WZIP=( "$DL"/AIDingPan_v${VER}_Windows*.zip(N.om) ); WZIP=${WZIP[1]}          # 取最新下载的一个
VID=( "$DL"/(AI盯盘助手_v${VER}_发布视频|AIDingPan_v${VER}_Demo)*.mp4(N.om) ); VID=${VID[1]}
[[ -n "$WZIP" ]] && echo "  ✓ $WZIP" || echo "  ! 没找到 AIDingPan_v${VER}_Windows.zip，需要手动放进两个上传文件夹"
[[ -n "$VID" ]] && echo "  ✓ $VID" || echo "  ! 没找到演示视频，需要手动放进两个上传文件夹"

echo "› 整理 GitHub 上传文件夹"
cp docs/首次打开必读-mac.txt "$GH/AIDingPan_ReadMeFirst_mac.txt"
cp docs/首次打开必读-Windows.txt "$GH/AIDingPan_ReadMeFirst_Windows.txt"
cp docs/说明书.html "$GH/AIDingPan_v${VER}_Manual.html"
[[ -n "$WZIP" ]] && cp "$WZIP" "$GH/AIDingPan_v${VER}_Windows.zip"
[[ -n "$VID" ]] && cp "$VID" "$GH/AIDingPan_v${VER}_Demo.mp4"
{
  echo "$(shasum -a 256 "$DMG" | cut -d' ' -f1)  AIDingPan_v${VER}_mac.dmg"
  [[ -n "$WZIP" ]] && echo "$(shasum -a 256 "$WZIP" | cut -d' ' -f1)  AIDingPan_v${VER}_Windows.zip"
} > "$GH/SHA256SUMS.txt"
# 发行版说明：docs/发布说明/v版本号.md 去掉第一行标题
NOTES="$OUT/发行版说明（已自动填进网页，备用）.md"
sed '1{/^# /d;}' "docs/发布说明/v${VER}.md" | sed '1{/^$/d;}' > "$NOTES"

echo "› 整理百度网盘文件夹"
cp "$DMG" "$BD/Mac版/AI盯盘助手_v${VER}_mac.dmg"
cp docs/说明书.html docs/首次打开必读-mac.txt "$BD/Mac版/"
cp docs/说明书.html docs/首次打开必读-Windows.txt "$BD/Windows版/"
cp docs/更新日志.md docs/反馈模板.txt "$BD/"
[[ -n "$WZIP" ]] && cp "$WZIP" "$BD/Windows版/AI盯盘助手_v${VER}_Windows.zip"
[[ -n "$VID" ]] && cp "$VID" "$BD/演示视频_v${VER}.mp4"
{ cat "$GH/SHA256SUMS.txt"
  echo "# 网盘里的文件名是 AI盯盘助手_v${VER}_mac.dmg / AI盯盘助手_v${VER}_Windows.zip，和上面是同一个文件"
} > "$BD/SHA256SUMS.txt"

echo
echo "完成：$OUT"
cat "$GH/SHA256SUMS.txt"

# zsh macapp/package_release.sh install：顺便装进“应用程序”并打开（数据在 ~/Library/Application Support/AI盯盘助手，保留不动）
if [[ "$1" == "install" ]]; then
  echo "› 安装到“应用程序”"
  osascript -e 'quit app "AI盯盘助手"' 2>/dev/null || true
  sleep 1
  rm -rf "/Applications/AI盯盘助手.app"
  ditto "$S/AI盯盘助手.app" "/Applications/AI盯盘助手.app"
  open "/Applications/AI盯盘助手.app"
  echo "  ✓ 已安装并打开 /Applications/AI盯盘助手.app"
  open "$OUT"
  exit 0
fi

# 打开 GitHub“新建发行版”网页（版本号、标题、预发布已填好），发行版说明复制到剪贴板
enc() { perl -pe 's/([^A-Za-z0-9\-._~])/sprintf("%%%02X", ord($1))/seg'; }
BRANCH=$(git rev-parse --abbrev-ref HEAD)
TITLE="AI 盯盘助手 v${VER}（公测第 3 版）"
URL="https://github.com/sinowjy-ux/ai-dingpan-assistant/releases/new?tag=v${VER}&target=$(printf %s "$BRANCH" | enc)&title=$(printf %s "$TITLE" | enc)&prerelease=1"
pbcopy < "$NOTES"
echo
echo "下一步："
echo "  1. 浏览器会打开 GitHub“新建发行版”网页，版本号、标题、预发布已填好"
echo "  2. 在大的说明框里按 ⌘V 粘贴（发行版说明已复制到剪贴板）"
echo "  3. 把“GitHub上传”文件夹里的 7 个文件全部拖到网页下方的附件区，等进度条走完"
echo "  4. 点 Publish release"
echo "  5. 把“百度网盘上传”里的整个文件夹上传到百度网盘，分享链接发给 Claude"
open "$OUT"
open "$URL"
