#!/bin/bash
# 用 Apple Developer ID 重新签名并公证，消除 Gatekeeper 警告。
#
# 前置条件：
#   1. 拥有 Apple Developer Program 账号（https://developer.apple.com）
#   2. 在 Keychain 中导入 Developer ID Application 证书
#   3. 配置 notarytool 凭据（二选一）：
#      a) 环境变量：APPLE_ID + APPLE_TEAM_ID + APPLE_APP_PASSWORD（App 专用密码）
#      b) 已保存的 keychain profile：notarytool store-credentials dsh-notary \
#           --apple-id <APPLE_ID> --team-id <TEAM_ID> --password <APP_SPECIFIC_PASSWORD>
#
# 用法：
#   DEVELOPER_ID="Developer ID Application: Your Name (TEAMID)" \
#   ./sign-and-notarize.sh build/Staging/DeepSeek\ Harness.app
#
# 产物：签名+公证+装订后的 .app（原地），随后可自行打包 DMG 分发。
set -euo pipefail

APP="${1:?用法: sign-and-notarize.sh <path-to.app>}"
DEVELOPER_ID="${DEVELOPER_ID:?需要 DEVELOPER_ID，如 \"Developer ID Application: Name (TEAMID)\"}"
PROFILE="${NOTARY_PROFILE:-dsh-notary}"

echo "==> [1/3] Developer ID 签名（hardened runtime）"
codesign --force --deep --options runtime --timestamp --sign "$DEVELOPER_ID" "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"
echo "    签名校验通过"

echo "==> [2/3] 提交公证（notarytool）"
if [ -n "${APPLE_ID:-}" ] && [ -n "${APPLE_TEAM_ID:-}" ] && [ -n "${APPLE_APP_PASSWORD:-}" ]; then
    xcrun notarytool submit "$APP" \
        --apple-id "$APPLE_ID" --team-id "$APPLE_TEAM_ID" --password "$APPLE_APP_PASSWORD" \
        --wait --timeout 20m
else
    xcrun notarytool submit "$APP" --keychain-profile "$PROFILE" --wait --timeout 20m
fi
echo "    公证通过"

echo "==> [3/3] 装订（staple）"
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"
echo "完成：$APP 已签名并公证，可直接打包分发"
