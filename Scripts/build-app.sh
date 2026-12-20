#!/bin/bash
# 构建 EmbyWall 并打包为 EmbyWall.app
#   ./Scripts/build-app.sh            仅打包到 build/EmbyWall.app
#   ./Scripts/build-app.sh --install  同时安装到 /Applications
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$(pwd)"

# --- 选择 SDK ---
# 较新的 macOS SDK 把 SwiftUI 的 @State 等属性包装器改成了宏，需要 SwiftUIMacros
# 插件；只安装 Command Line Tools（没有完整 Xcode）时该插件缺失，会编译失败。
# 因此在纯 CLT 环境下回退到 26.x SDK。可用 EMBYWALL_SDK 覆盖。
if [[ -n "${EMBYWALL_SDK:-}" ]]; then
  export SDKROOT="$EMBYWALL_SDK"
elif ! xcode-select -p 2>/dev/null | grep -q "Xcode.app"; then
  for sdk in /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk \
             /Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk; do
    if [[ -d "$sdk" ]]; then export SDKROOT="$sdk"; break; fi
  done
fi
echo "SDKROOT = ${SDKROOT:-<default>}"

swift build -c release

APP="$ROOT/build/EmbyWall.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$ROOT/.build/release/EmbyWall" "$APP/Contents/MacOS/EmbyWall"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
if [[ -f "$ROOT/Resources/AppIcon.icns" ]]; then
  cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi
codesign --force --deep --sign - "$APP"
echo "已打包：$APP"

if [[ "${1:-}" == "--install" ]]; then
  rm -rf /Applications/EmbyWall.app
  cp -R "$APP" /Applications/EmbyWall.app
  codesign --force --deep --sign - /Applications/EmbyWall.app
  echo "已安装：/Applications/EmbyWall.app"
fi
