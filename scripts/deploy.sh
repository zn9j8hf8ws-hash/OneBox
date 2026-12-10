#!/bin/bash
# 编译 → 签名（主程序 + Finder 扩展）→ 安装到 /Applications → 注册扩展 → 启动
#
# 为什么必须签名：Finder 扩展只有在被 pluginkit 正常注册后才会出现在右键菜单里，
# 而 pluginkit 不接受 adhoc 签名的扩展；辅助功能授权同样依赖稳定签名。
set -euo pipefail

cd "$(dirname "$0")/.."

IDENTITY="${CODE_SIGN_IDENTITY:-Apple Development}"
BUILD_DIR="build/ReleaseData"
PRODUCT="$BUILD_DIR/Build/Products/Release/OneBox.app"
TARGET="/Applications/OneBox.app"
APPEX="$TARGET/Contents/PlugIns/FinderSyncExt.appex"

echo "==> 生成工程"
/opt/homebrew/bin/xcodegen generate --quiet

echo "==> 编译 Release"
xcodebuild -project OneBox.xcodeproj -scheme OneBox -configuration Release \
  -derivedDataPath "$BUILD_DIR" build >/dev/null

echo "==> 停止正在运行的 OneBox"
pkill -f "$TARGET/Contents/MacOS/OneBox" 2>/dev/null || true
sleep 1

echo "==> 安装到 /Applications"
rm -rf "$TARGET"
ditto "$PRODUCT" "$TARGET"
xattr -cr "$TARGET"

echo "==> 签名（扩展在前，主程序在后）"
codesign --force --sign "$IDENTITY" \
  --identifier com.liu.onebox.FinderSyncExt \
  --entitlements FinderSyncExt/FinderSyncExt.entitlements \
  "$APPEX"
codesign --force --sign "$IDENTITY" --identifier com.liu.onebox "$TARGET"
codesign --verify --deep --strict "$TARGET"

echo "==> 注册 Finder 扩展"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$TARGET"
pluginkit -a "$APPEX" || true
# 先 ignore 再 use：强制 Finder 卸载旧扩展进程并加载新二进制，
# 否则旧进程会带着旧代码继续跑，或被杀掉后不再被拉起（右键菜单整个消失）。
pluginkit -e ignore -i com.liu.onebox.FinderSyncExt || true
sleep 1
pluginkit -e use -i com.liu.onebox.FinderSyncExt || true

echo "==> 启动"
open -a "$TARGET"

echo "==> 完成，扩展状态："
pluginkit -m -i com.liu.onebox.FinderSyncExt || echo "（未注册，请在系统设置里开启访达扩展）"
if pgrep -f "FinderSyncExt.appex/Contents/MacOS" > /dev/null; then
  echo "扩展进程：已加载"
else
  echo "扩展进程：未加载（打开一次访达窗口即可拉起）"
fi
