#!/bin/bash
# Builds "DeepSeek Harness.app" and packages it into a DMG.
#
# Steps:
#   1. Stage the bundled @deepseek-ai/dsh runtime (reuses the local npx cache
#      when present, otherwise installs from the npm registry).
#   2. Compile the Swift app shell (universal arm64 + x86_64).
#   3. Generate the app icon.
#   4. Assemble the .app bundle and ad-hoc codesign it.
#   5. Create the DMG.
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="DeepSeek Harness"
BUNDLE_ID="ai.deepseek.dsh-desktop"
VERSION="1.3.0"
PKG_VERSION="@deepseek-ai/dsh@0.1.0-rc.6"
MIN_MACOS="13.0"

ROOT="$(pwd)"
BUILD="$ROOT/build"
STAGE="$BUILD/Staging"
APP="$STAGE/$APP_NAME.app"
CONTENTS="$APP/Contents"
DMG_DIR="$BUILD/DMG"
DMG="$ROOT/DeepSeek-Harness-$VERSION.dmg"

rm -rf "$BUILD"
mkdir -p "$BUILD" "$STAGE"

echo "==> [1/6] 准备内置运行时 $PKG_VERSION"
RUNTIME_STAGE="$BUILD/runtime-stage"
mkdir -p "$RUNTIME_STAGE"
NPM_CACHE="$BUILD/.npm-cache"
NODE_MODULES="$RUNTIME_STAGE/node_modules"

NPNX_CACHE="/Users/$USER/.npm/_npx"
if [ -d "$NPNX_CACHE" ]; then
    # Reuse the newest existing npx install of @deepseek-ai/dsh (fast, offline).
    CANDIDATE=""
    for d in "$NPNX_CACHE"/*/node_modules/@deepseek-ai/dsh; do
        [ -f "$d/lib/bin.js" ] && CANDIDATE="$(dirname "$(dirname "$d")")"
    done
    if [ -n "$CANDIDATE" ] && [ -d "$CANDIDATE" ]; then
        echo "    从 npx 缓存复用: $CANDIDATE"
        cp -R "$CANDIDATE" "$NODE_MODULES"
    fi
fi

if [ ! -f "$NODE_MODULES/@deepseek-ai/dsh/lib/bin.js" ]; then
    echo "    npx 缓存不可用，从 npm registry 安装…"
    npm install --prefix "$RUNTIME_STAGE" --omit=dev --no-audit --no-fund \
        --cache "$NPM_CACHE" "$PKG_VERSION"
fi
# 最小自检：确保运行时可以打印帮助（用临时 DSH_HOME，避免触碰真实 ~/.dsh）。
SELFCHECK_HOME="$BUILD/selfcheck-home"
mkdir -p "$SELFCHECK_HOME"
DSH_HOME="$SELFCHECK_HOME" node "$NODE_MODULES/@deepseek-ai/dsh/lib/bin.js" web --help >/dev/null 2>&1 \
    || { echo "错误：内置运行时自检失败" >&2; exit 1; }
echo "    运行时自检通过 ($(du -sh "$NODE_MODULES" | cut -f1))"

# 精简运行时：只保留 macOS 运行所需文件（源码地图/类型声明/TS 源码/文档/测试/
# 非 macOS 平台二进制等都不参与运行）。设置 DSH_NO_PRUNE=1 可跳过。
if [ "${DSH_NO_PRUNE:-0}" != "1" ]; then
    echo "    精简运行时…"
    # 源码地图 + 类型声明 + TS 源码（Node 运行只加载编译后的 js/mjs/cjs）
    find "$NODE_MODULES" -type f \( -name "*.map" -o -name "*.ts" -o -name "*.mts" -o -name "*.cts" \
        -o -name "*.d.ts" -o -name "*.d.mts" -o -name "*.d.cts" \) -delete
    # 文档与变更日志（保留 LICENSE）
    find "$NODE_MODULES" -type f \( -name "*.md" -o -name "*.markdown" -o -name "CHANGELOG*" \
        -o -name "HISTORY*" -o -name "AUTHORS*" -o -name "CONTRIBUTING*" \) -delete
    # 测试与示例目录
    find "$NODE_MODULES" -type d \( -name "test" -o -name "tests" -o -name "__tests__" \
        -o -name "examples" -o -name "benchmark" -o -name "benchmarks" \
        -o -name "coverage" -o -name ".nyc_output" \) -prune -exec rm -rf {} +
    find "$NODE_MODULES" -type f \( -name "*.test.js" -o -name "*.test.mjs" \
        -o -name "*.spec.js" -o -name "*.spec.mjs" \) -delete
    # CI/编辑器元数据
    find "$NODE_MODULES" -type f \( -name ".travis.yml" -o -name "appveyor.yml" \
        -o -name ".npmignore" -o -name ".editorconfig" \) -delete
    find "$NODE_MODULES" -type d \( -name ".github" -o -name ".yarn" -o -name "docs" \
        -o -name ".vscode" \) -prune -exec rm -rf {} +
    # 非 macOS 平台二进制（node-pty 的 Windows 预编译等）
    find "$NODE_MODULES/node-pty/prebuilds" -mindepth 1 -maxdepth 1 -type d ! -name "darwin-*" -exec rm -rf {} + 2>/dev/null
    rm -rf "$NODE_MODULES/node-pty/third_party" 2>/dev/null
    # 精简后再自检一次
    DSH_HOME="$SELFCHECK_HOME" node "$NODE_MODULES/@deepseek-ai/dsh/lib/bin.js" web --help >/dev/null 2>&1 \
        || { echo "错误：精简后运行时自检失败（可用 DSH_NO_PRUNE=1 跳过精简）" >&2; exit 1; }
    echo "    精简后运行时 ($(du -sh "$NODE_MODULES" | cut -f1))"
fi

# 生成运行时清单（每个内置 npm 包的 name@version，供审计/开源透明性）。
MANIFEST="$BUILD/runtime-manifest.txt"
node -e '
const fs = require("fs"), path = require("path");
const root = process.argv[1];
const out = [];
for (const a of fs.readdirSync(root)) {
    const subs = a.startsWith("@")
        ? fs.readdirSync(path.join(root, a)).map(b => path.join(a, b))
        : [a];
    for (const s of subs) {
        const p = path.join(root, s, "package.json");
        if (fs.existsSync(p)) {
            try { const j = JSON.parse(fs.readFileSync(p, "utf8")); out.push(`${j.name}@${j.version}`); } catch {}
        }
    }
}
fs.writeFileSync(process.argv[2], out.sort().join("\n") + "\n");
console.log(`    运行时清单: ${out.length} 个包`);
' "$NODE_MODULES" "$MANIFEST"

echo "==> [2/6] 编译应用二进制 (universal)"
OBJ="$BUILD/obj"
mkdir -p "$OBJ" "$BUILD/mc" "$BUILD/tmp"
export TMPDIR="$BUILD/tmp"
SWIFTC_COMMON=(-O -module-cache-path "$BUILD/mc" -framework AppKit -framework WebKit)
for arch in arm64 x86_64; do
    swiftc "${SWIFTC_COMMON[@]}" -target "${arch}-apple-macos${MIN_MACOS}" \
        Sources/main.swift Sources/AppDelegate.swift Sources/OverlayView.swift \
        Sources/ServerController.swift Sources/NodeResolver.swift Sources/NodeInstaller.swift \
        -o "$OBJ/app-${arch}"
done
lipo -create "$OBJ/app-arm64" "$OBJ/app-x86_64" -output "$OBJ/DeepSeekHarness"
echo "    $(lipo -info "$OBJ/DeepSeekHarness")"

echo "==> [3/6] 生成应用图标"
# 优先使用自定义图标：assets/AppIcon.icns 或 APP_ICON 环境变量指定的 .icns；
# 否则回退到自动生成的 ">_" 图标。
CUSTOM_ICON="${APP_ICON:-$ROOT/assets/AppIcon.icns}"
if [ -f "$CUSTOM_ICON" ] && file "$CUSTOM_ICON" | grep -qi "icon"; then
    cp "$CUSTOM_ICON" "$BUILD/AppIcon.icns"
    echo "    使用自定义图标: $CUSTOM_ICON"
else
    if [ -n "${APP_ICON:-}" ]; then
        echo "    警告: 指定的图标不可用（$CUSTOM_ICON），回退自动生成" >&2
    fi
    swiftc -O -module-cache-path "$BUILD/mc" -framework AppKit Tools/make-icon.swift -o "$OBJ/make-icon"
    "$OBJ/make-icon" "$BUILD/icon-master.png" 1024
    ICONSET="$BUILD/AppIcon.iconset"
    mkdir -p "$ICONSET"
    for s in 16 32 128 256 512; do
        sips -z "$s" "$s" "$BUILD/icon-master.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
        d=$((s * 2))
        sips -z "$d" "$d" "$BUILD/icon-master.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
    done
    iconutil -c icns "$ICONSET" -o "$BUILD/AppIcon.icns"
fi
# DMG 背景图工具（装修版 DMG 使用）
swiftc -O -module-cache-path "$BUILD/mc" -framework AppKit Tools/make-dmg-background.swift -o "$OBJ/make-dmg-background"

echo "==> [4/6] 组装 .app 并签名"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"
cp "$OBJ/DeepSeekHarness" "$CONTENTS/MacOS/"
cp "$BUILD/AppIcon.icns" "$CONTENTS/Resources/"
mkdir -p "$CONTENTS/Resources/runtime"
cp -R "$NODE_MODULES" "$CONTENTS/Resources/runtime/node_modules"
cp "$MANIFEST" "$CONTENTS/Resources/runtime-manifest.txt"
cp Info.plist "$CONTENTS/Info.plist"
plutil -lint "$CONTENTS/Info.plist" >/dev/null

# hardened runtime：为后续 Developer ID 公证铺路（ad-hoc 下无副作用）
if codesign --force --deep --options runtime --sign - "$APP" 2>/dev/null; then
    codesign --verify --deep --strict "$APP" 2>/dev/null \
        && echo "    签名校验通过（hardened runtime）" || echo "    警告: 签名校验未通过（不影响本地运行）"
else
    echo "    警告: ad-hoc 签名失败（不影响本地运行）"
fi

echo "==> [5/6] 制作 DMG"
mkdir -p "$DMG_DIR"
cp -R "$APP" "$DMG_DIR/"
ln -sf /Applications "$DMG_DIR/Applications"
find "$DMG_DIR" -name ".DS_Store" -delete 2>/dev/null || true
rm -f "$DMG"

# 装修版 DMG：背景图 + 图标排版（dmgbuild，纯 Python 无需 Finder 权限）。
# 可用 DSH_PLAIN_DMG=1 强制走 hdiutil 回退。
make_styled_dmg() {
    [ "${DSH_PLAIN_DMG:-0}" = "1" ] && return 1
    command -v python3 >/dev/null || return 1
    VENV="$BUILD/venv"
    if [ ! -x "$VENV/bin/dmgbuild" ]; then
        echo "    准备 dmgbuild 环境（首次构建会安装 Python 依赖）…"
        python3 -m venv "$VENV" || return 1
        PIP_CACHE_DIR="$BUILD/pip-cache" TMPDIR="$BUILD/tmp" \
            "$VENV/bin/pip" install --quiet --disable-pip-version-check dmgbuild || return 1
    fi
    # 背景图
    "$OBJ/make-dmg-background" "$BUILD/dmg-background.png" || return 1
    # 计算镜像大小：内容 ×1.2 + 30MB 余量
    SIZE_M=$(( $(du -sk "$APP" | cut -f1) / 1024 * 12 / 10 + 30 ))
    cat > "$BUILD/dmg-settings.py" <<EOF
import os
app = "$APP"
volume_name = "$APP_NAME"
format = "ULFO"
size = "${SIZE_M}M"
files = [app]
symlinks = {"Applications": "/Applications"}
background = "$BUILD/dmg-background.png"
icon_locations = {
    "$APP_NAME.app": (200, 200),
    "Applications": (460, 200),
}
window_rect = ((100, 100), (660, 400))
icon_size = 96
EOF
    TMPDIR="$BUILD/tmp" "$VENV/bin/dmgbuild" -s "$BUILD/dmg-settings.py" "$APP_NAME" "$DMG"
}

if make_styled_dmg; then
    echo "    装修版 DMG 完成"
else
    echo "    使用 hdiutil 回退（ULFO 压缩）"
    # ULFO (LZFSE) 对文本为主的运行时压缩率优于 UDZO (zlib)
    hdiutil create -volname "$APP_NAME" -srcfolder "$DMG_DIR" -ov -format ULFO "$DMG" >/dev/null
fi
shasum -a 256 "$DMG" | tee "$DMG.sha256"

echo "==> [6/6] 完成"
echo "    App: $APP"
echo "    DMG: $DMG"
