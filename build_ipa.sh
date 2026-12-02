#!/bin/bash
# ScanMaster 本地一键构建 IPA 脚本
# 用法：在 Mac 终端执行  bash build_ipa.sh
# 产物：./build/ipa/ScanMaster.ipa
set -euo pipefail

cd "$(dirname "$0")"

PROJECT="ScanMaster.xcodeproj"
SCHEME="ScanMaster"
CONFIGURATION="Release"
ARCHIVE_PATH="$PWD/build/ScanMaster.xcarchive"
EXPORT_PATH="$PWD/build/ipa"

echo "==> 1/3 清理旧产物"
rm -rf "$ARCHIVE_PATH" "$EXPORT_PATH"
mkdir -p "$EXPORT_PATH/Payload"

echo "==> 2/3 Archive（关闭签名，规避 Xcode 26 对 ad-hoc 的限制）"
xcodebuild \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  -configuration "$CONFIGURATION" \
  -destination 'generic/platform=iOS' \
  -archivePath "$ARCHIVE_PATH" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGNING_REQUIRED=NO \
  clean archive

echo "==> 3/3 ad-hoc 签名并打包 IPA"
APP=$(find "$ARCHIVE_PATH/Products/Applications" -maxdepth 1 -name '*.app' -print -quit)
if [ -z "$APP" ]; then
  echo "归档中未找到 .app"
  exit 1
fi
codesign --force --deep --sign - "$APP"
cp -R "$APP" "$EXPORT_PATH/Payload/"
(cd "$EXPORT_PATH" && zip -qry "$EXPORT_PATH/ScanMaster.ipa" Payload)

echo ""
echo "构建完成："
ls -lh "$EXPORT_PATH/ScanMaster.ipa"
