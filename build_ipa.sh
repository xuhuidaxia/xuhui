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
EXPORT_PLIST="$PWD/ExportOptions.plist"

echo "==> 1/3 清理旧产物"
rm -rf "$ARCHIVE_PATH" "$EXPORT_PATH"
mkdir -p "$EXPORT_PATH"

echo "==> 2/3 Archive（ad-hoc 签名）"
xcodebuild \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  -configuration "$CONFIGURATION" \
  -destination 'generic/platform=iOS' \
  -archivePath "$ARCHIVE_PATH" \
  CODE_SIGN_IDENTITY="-" \
  CODE_SIGNING_REQUIRED=NO \
  clean archive

echo "==> 3/3 导出 IPA（ad-hoc 签名，用本机证书）"
xcodebuild \
  -exportArchive \
  -archivePath "$ARCHIVE_PATH" \
  -exportPath "$EXPORT_PATH" \
  -exportOptionsPlist "$EXPORT_PLIST"

echo ""
echo "构建完成："
ls -lh "$EXPORT_PATH"/*.ipa
