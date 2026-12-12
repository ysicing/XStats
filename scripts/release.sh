#!/bin/bash
# 发布一个可分发的 Apple Silicon 版本：Developer ID 签名 → 公证 → 装订 → DMG（签名、公证、装订）
# → 在线升级包 → 版本清单 → Homebrew cask。
#
#   ./scripts/release.sh
#
# 需要钥匙串里的 Developer ID Application 证书和 notarytool 凭据。凭据按 Apple ID 与团队保存，
# 默认使用 “XStats” 凭据；如尚未保存，可以执行：
#   xcrun notarytool store-credentials XStats --apple-id you@example.com --team-id <TEAM_ID>
#   NOTARY_PROFILE=XStats ./scripts/release.sh
#
# SKIP_NOTARIZE=1 只生成未公证的 DMG 供本机测试——不要分发，别的 Mac 上 Gatekeeper 会拒绝打开。
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/codesign_retry.sh

# 安装包放在对象存储，由 scripts/publish_release.sh 用 mc 上传
DOWNLOAD_BASE="${DOWNLOAD_BASE:-https://c.ysicing.net/oss/apps/macOS/XStats}"
DIST="${DIST:-dist}"
NOTARY_PROFILE="${NOTARY_PROFILE:-XStats}"
SIGN_ID="${SIGN_ID:-$(security find-identity -v -p codesigning 2>/dev/null \
  | awk '/Developer ID Application/ { print $2; exit }' || true)}"
APP="build/DerivedData-arm64/Build/Products/Release/XStats.app"

# 构建只允许版本元数据有未提交改动；Swift、脚本或其他源码必须来自当前 HEAD。
BASE_SHA="$(python3 scripts/release_provenance.py prepare)"

if [ -z "$SIGN_ID" ]; then
  echo "error: 钥匙串里没有 Developer ID Application 证书，无法发布。" >&2
  exit 1
fi
TEAM_ID="$(security find-identity -v -p codesigning 2>/dev/null \
  | grep -F "$SIGN_ID" | head -1 | sed -nE 's/.*\(([A-Z0-9]+)\)"$/\1/p' || true)"
# 取不到团队号时后面的 TeamIdentifier 校验会匹配任意值，必须在这里失败
if [ -z "$TEAM_ID" ]; then
  echo "error: 无法从签名身份 $SIGN_ID 解析团队 ID，无法校验签名团队。" >&2
  exit 1
fi

# 公开版本号取自 CHANGELOG.md 顶部的正式标题，同时推进一次内部构建号；
# 顶部还是 “## 未发布” 时脚本会在这里失败
VERSION="$(./scripts/version.sh release)"
BUILD="$(sed -nE 's/^ *CURRENT_PROJECT_VERSION: *"?([0-9]+)"?.*/\1/p' project.yml | head -1)"
echo "版本 ${VERSION} · 签名身份：${SIGN_ID}"

notarize() {
  echo "提交公证：$(basename "$1")（通常需要几分钟）…"
  xcrun notarytool submit "$1" --keychain-profile "$NOTARY_PROFILE" --wait
}

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$DIST"
# dist 也保存独立产品的恢复制品，只清理本次主程序生成的文件。
NAME="XStats-${VERSION}-AppleSilicon"
rm -f "$DIST/$NAME.dmg" "$DIST/$NAME.zip" "$DIST/$NAME.xml" \
  "$DIST/appcast.json" "$DIST/xstats.rb" "$DIST/release-provenance.json"
PROVENANCE="$DIST/release-provenance.json"
python3 scripts/release_provenance.py record "$PROVENANCE" "$BASE_SHA" "$VERSION" "$BUILD"

echo
echo "==== Apple Silicon（arm64）===="

# ---- 构建 ------------------------------------------------------------------

# Rebuild every target from unstripped objects; preserve dependency downloads.
task build CONFIG=Release INSTALL=0 BUMP=0 CLEAN=1 SIGN_ID="$SIGN_ID"

# Xcode 在签名前裁剪 Release 符号并生成 dSYM；归档保留在 dist/build 清理范围之外。
# UUID 或调试信息缺失时必须在公证与打包之前停止，不发布无法符号化的制品。
SYMBOL_ARCHIVE="$(python3 scripts/archive_debug_symbols.py "$APP" "$(dirname "$APP")" \
  "${DEBUG_SYMBOLS_DIR:-release-symbols}")"
# 每次正式打包都先完成私有备份与回读校验；失败保留本地归档并停止后续流程。
SYMBOL_BACKUP="$(python3 scripts/backup_debug_symbols.py "$SYMBOL_ARCHIVE")"

for binary in "$APP/Contents/MacOS/XStats" "$APP/Contents/MacOS/xstats-cli" "$APP/Contents/MacOS/XStatsHelper" \
              "$APP/Contents/PlugIns/XStatsWidget.appex/Contents/MacOS/XStatsWidget" \
              "$APP/Contents/PlugIns/XStatsFinderExtension.appex/Contents/MacOS/XStatsFinderExtension" \
              "$APP/Contents/PlugIns/XStatsShareExtension.appex/Contents/MacOS/XStatsShareExtension" \
              "$APP/Contents/Frameworks/Sparkle.framework/Versions/Current/Sparkle" \
              "$APP/Contents/Frameworks/Sparkle.framework/Versions/Current/Autoupdate" \
              "$APP/Contents/Frameworks/Sparkle.framework/Versions/Current/Updater.app/Contents/MacOS/Updater" \
              "$APP/Contents/Frameworks/Sparkle.framework/Versions/Current/XPCServices/Installer.xpc/Contents/MacOS/Installer" \
              "$APP/Contents/Frameworks/Sparkle.framework/Versions/Current/XPCServices/Downloader.xpc/Contents/MacOS/Downloader"; do
  [ "$(lipo -archs "$binary")" = arm64 ] \
    || { echo "error: $binary 的架构是 $(lipo -archs "$binary")，应当只有 arm64" >&2; exit 1; }
done
codesign --verify --deep --strict --verbose=2 "$APP"
for binary in "$APP" "$APP/Contents/MacOS/xstats-cli" "$APP/Contents/MacOS/XStatsHelper" "$APP/Contents/PlugIns/XStatsWidget.appex" \
              "$APP/Contents/PlugIns/XStatsFinderExtension.appex" \
              "$APP/Contents/PlugIns/XStatsShareExtension.appex" \
              "$APP/Contents/Frameworks/Sparkle.framework" \
              "$APP/Contents/Frameworks/Sparkle.framework/Versions/Current/Autoupdate" \
              "$APP/Contents/Frameworks/Sparkle.framework/Versions/Current/Updater.app" \
              "$APP/Contents/Frameworks/Sparkle.framework/Versions/Current/XPCServices/Installer.xpc" \
              "$APP/Contents/Frameworks/Sparkle.framework/Versions/Current/XPCServices/Downloader.xpc"; do
  details="$(codesign -dvv "$binary" 2>&1)"
  echo "$details" | grep -q "TeamIdentifier=${TEAM_ID}" \
    || { echo "error: $binary 未使用团队 ${TEAM_ID} 签名" >&2; exit 1; }
  echo "$details" | grep -q "Timestamp=" \
    || { echo "error: $binary 缺少安全时间戳" >&2; exit 1; }
  echo "$details" | grep -Eq "flags=.*runtime" \
    || { echo "error: $binary 未启用 Hardened Runtime" >&2; exit 1; }
done

[ ! -d "$APP/Contents/Library/SystemExtensions" ] \
  || { echo "error: 主应用发行包不得包含网络系统扩展" >&2; exit 1; }
python3 - "$APP" "$TEAM_ID" <<'PY'
from pathlib import Path
import plistlib
import subprocess
import sys

app = Path(sys.argv[1])
group = sys.argv[2] + ".work.12306.xstats.finder"

def signed_entitlements(bundle):
    return plistlib.loads(subprocess.check_output(
        ["codesign", "-d", "--entitlements", ":-", "--xml", str(bundle)],
        stderr=subprocess.DEVNULL))

app_info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
entitlements = signed_entitlements(app)
for key in ("com.apple.developer.system-extension.install", "com.apple.developer.networking.networkextension"):
    if key in entitlements:
        raise SystemExit("error: 主应用发行签名不得包含 " + key)
if (app_info.get("FinderDocumentsGroup") != group
        or group not in entitlements.get("com.apple.security.application-groups", [])):
    raise SystemExit("error: 主应用缺少已签名的 Finder App Group")

read_only_key = "com.apple.security.files.user-selected.read-only"
for name, identifier, point, requires_read_only in (
    ("XStatsFinderExtension", "work.12306.xstats.app.finder", "com.apple.FinderSync", False),
    ("XStatsShareExtension", "work.12306.xstats.app.share", "com.apple.share-services", True),
):
    bundle = app / "Contents/PlugIns" / (name + ".appex")
    info = plistlib.loads((bundle / "Contents/Info.plist").read_bytes())
    if (info.get("CFBundleIdentifier") != identifier
            or info.get("NSExtension", {}).get("NSExtensionPointIdentifier") != point
            or info.get("FinderDocumentsGroup") != group
            or any(info.get(key) != app_info.get(key)
                   for key in ("CFBundleShortVersionString", "CFBundleVersion"))):
        raise SystemExit("error: 扩展标识、版本或 App Group 不匹配：" + name)
    extension_entitlements = signed_entitlements(bundle)
    read_only_matches = (extension_entitlements.get(read_only_key) is True
                         if requires_read_only else read_only_key not in extension_entitlements)
    if (extension_entitlements.get("com.apple.security.app-sandbox") is not True
            or not read_only_matches
            or extension_entitlements.get("com.apple.security.application-groups") != [group]
            or any(extension_entitlements.get(key) for key in (
                "keychain-access-groups", "com.apple.security.network.client",
                "com.apple.security.files.user-selected.read-write"))):
        raise SystemExit("error: 扩展签名权限不匹配：" + name)
PY

# ---- 公证 App --------------------------------------------------------------

if [ "${SKIP_NOTARIZE:-0}" != "1" ]; then
  # ditto 而不是 zip：保留包内的符号链接与扩展属性
  ditto -c -k --keepParent "$APP" "$WORK/$NAME-notarize.zip"
  notarize "$WORK/$NAME-notarize.zip"
  xcrun stapler staple "$APP"
  xcrun stapler validate "$APP"
  if ! spctl -a -vv "$APP" 2>&1 | grep -q accepted; then
    echo "error: Gatekeeper 仍然拒绝该 App，停止发布。" >&2
    spctl -a -vv "$APP" || true
    exit 1
  fi
fi

# ---- DMG -------------------------------------------------------------------

rm -rf "$WORK/dmg"
mkdir -p "$WORK/dmg"
ditto "$APP" "$WORK/dmg/XStats.app"
ln -s /Applications "$WORK/dmg/Applications"
hdiutil create -volname "XStats ${VERSION}" -srcfolder "$WORK/dmg" -ov \
  -fs APFS -format ULMO -imagekey udif-chunk-size=8192 "$DIST/$NAME.dmg" >/dev/null
codesign_with_timestamp_retry --force --timestamp --sign "$SIGN_ID" "$DIST/$NAME.dmg"

if [ "${SKIP_NOTARIZE:-0}" != "1" ]; then
  notarize "$DIST/$NAME.dmg"
  xcrun stapler staple "$DIST/$NAME.dmg"
  spctl -a -t open --context context:primary-signature -vv "$DIST/$NAME.dmg"
fi

# ---- 在线升级 ----------------------------------------------------------------

# 应用内升级下载已装订票据的 .app 压缩包
ditto -c -k --keepParent --zlibCompressionLevel 9 "$APP" "$DIST/$NAME.zip"

# 版本清单只包含 Apple Silicon 安装包
python3 scripts/appcast.py "$VERSION" "$BUILD" "$DOWNLOAD_BASE" \
  "$DIST/XStats-${VERSION}-AppleSilicon.zip" "$DIST/XStats-${VERSION}-AppleSilicon.dmg" "$APP" > "$DIST/appcast.json"
python3 scripts/sparkle_appcast.py "$DIST/appcast.json" "$DIST/$NAME.zip"

# ---- Homebrew cask ------------------------------------------------------------

SHA_ARM="$(shasum -a 256 "$DIST/XStats-${VERSION}-AppleSilicon.dmg" | cut -d' ' -f1)"
cat > "$DIST/xstats.rb" <<CASK
cask "xstats" do
  version "${VERSION}"
  sha256 "${SHA_ARM}"

  url "${DOWNLOAD_BASE}/XStats-#{version}-AppleSilicon.dmg"
  name "XStats"
  desc "Menu bar system monitor with fan control, keep-awake and cleanup"
  homepage "https://github.com/ysicing/xstats"

  livecheck do
    url :homepage
    regex(/^v(\d+\.\d+\.\d+)$/i)
    strategy :github_releases
  end

  # 应用内置在线升级，brew upgrade 默认不再重复升级
  auto_updates true
  depends_on arch: :arm64
  depends_on macos: :sonoma

  app "XStats.app"
  binary "#{appdir}/XStats.app/Contents/MacOS/xstats-cli", target: "xstats"

  uninstall quit: "work.12306.xstats.app"

  # XStatsCapture 素材缓存由两个产品共用，卸载任一产品时保留。
  zap trash: [
    "~/Library/Application Support/XStats",
    "~/Library/Caches/work.12306.xstats.app",
    "~/Library/Caches/XStats",
    "~/Library/Logs/XStats",
    "~/Library/Preferences/work.12306.xstats.app.plist",
  ]
end
CASK

# 发版只生成并校验制品，不替换或启动当前机器上的 XStats。
# 已公证的 App 留在 DerivedData，供发布前核验；本地安装需另行明确执行。

echo
echo "✅ ${DIST}/${NAME}.dmg  SHA-256 $(shasum -a 256 "$DIST/$NAME.dmg" | cut -d' ' -f1)"
echo "   在线升级：${DIST}/*.zip · ${DIST}/*.xml · ${DIST}/appcast.json"
echo "   Homebrew cask：${DIST}/xstats.rb"
echo "   故障排查符号：${SYMBOL_ARCHIVE}（不随安装包分发）"
echo "   私有符号备份：${SYMBOL_BACKUP}（SHA-256 回读校验通过）"
echo "   本机已安装的 XStats 保持不变"
if [ "${SKIP_NOTARIZE:-0}" = "1" ]; then
  echo "⚠️  未公证，仅供本机测试。"
else
  echo "下一步：提交并推送版本改动（project.yml、CHANGELOG.md、README 徽章），"
  echo "        再运行 ./scripts/publish_release.sh 上传安装包并发布。"
fi
