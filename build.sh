#!/bin/bash
# Builds BarTodo.app, puts it in ~/Applications and opens it. Everything printed also goes to build.log.
set -euo pipefail
cd "$(dirname "$0")"
exec > >(tee build.log) 2>&1

if ! xcode-select -p >/dev/null 2>&1; then
    echo "还没有苹果的命令行工具。请在弹出的窗口里点「安装」，装完再运行一次这个脚本。"
    xcode-select --install || true
    exit 1
fi

sw_vers
swift --version

CACHE="$HOME/Library/Caches/BarTodo-build"
APP="${APP_DIR:-$HOME/Applications}/BarTodo.app"

echo "正在编译，第一次要几分钟…"
swift build -c release --scratch-path "$CACHE"
BIN="$(swift build -c release --scratch-path "$CACHE" --show-bin-path)/BarTodo"

pkill -x BarTodo || true
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/BarTodo"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
xattr -cr "$APP"
codesign --force --sign - "$APP"

echo "完成：$APP"
if [ -z "${CI:-}" ]; then open "$APP"; fi
