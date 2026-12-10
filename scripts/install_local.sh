#!/bin/bash
# SPDX-License-Identifier: AGPL-3.0-or-later
# 替换固定安装路径，定向修复系统扩展登记；保留桌面配置及其他位置的构建。
# 用移动而不是复制，所选编译目录里不留第二份；不修改签名或重启通知中心。
#
#   scripts/install_local.sh build/DerivedData-arm64/Build/Products/Release/XStats.app
set -euo pipefail
cd "$(dirname "$0")/.."

SOURCE="${1:?用法：scripts/install_local.sh <XStats.app> [--rollback]}"
ROLLBACK="${2:-}"
if [ "$#" -gt 2 ] || { [ -n "$ROLLBACK" ] && [ "$ROLLBACK" != "--rollback" ]; }; then
  echo "用法：scripts/install_local.sh <XStats.app> [--rollback]" >&2
  exit 1
fi
TARGET="/Applications/XStats.app"
BUNDLE_ID="work.12306.xstats.app"
WIDGET_ID="${BUNDLE_ID}.widget"
WIDGET_SUFFIX="/Contents/PlugIns/XStatsWidget.appex"
FINDER_ID="${BUNDLE_ID}.finder"
FINDER_SUFFIX="/Contents/PlugIns/XStatsFinderExtension.appex"
SHARE_ID="${BUNDLE_ID}.share"
SHARE_SUFFIX="/Contents/PlugIns/XStatsShareExtension.appex"
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

[ -d "$SOURCE" ] || { echo "error: 找不到 $SOURCE" >&2; exit 1; }
SOURCE="$(cd "$SOURCE" && pwd -P)"
[ "$SOURCE" != "$TARGET" ] && [ ! "$SOURCE" -ef "$TARGET" ] && [ ! -L "$TARGET" ] || {
  echo "error: 安装源不能是目标应用，目标路径也不能是符号链接" >&2
  exit 1
}
case "$SOURCE/" in
  "$TARGET/"*) echo "error: 安装源不能位于目标应用内部" >&2; exit 1 ;;
esac
codesign --verify --deep --strict "$SOURCE"
HAS_SHARE=1
if [ "$ROLLBACK" = "--rollback" ] && [ ! -e "$SOURCE$SHARE_SUFFIX" ]; then
  HAS_SHARE=0
fi

# 在退出旧应用前核对身份，避免把独立预览产品覆盖到正式安装路径。
python3 - "$SOURCE" "$BUNDLE_ID" "$WIDGET_ID" "$WIDGET_SUFFIX" "$FINDER_ID" "$FINDER_SUFFIX" \
  "$SHARE_ID" "$SHARE_SUFFIX" "$HAS_SHARE" <<'PY'
from pathlib import Path
import plistlib
import sys

source, app_id, widget_id, suffix, finder_id, finder_suffix, share_id, share_suffix, has_share = sys.argv[1:]
try:
    app = plistlib.loads((Path(source) / "Contents/Info.plist").read_bytes())
    widget = plistlib.loads(Path(source + suffix + "/Contents/Info.plist").read_bytes())
    finder = plistlib.loads(Path(source + finder_suffix + "/Contents/Info.plist").read_bytes())
    if (app.get("CFBundleIdentifier") != app_id
            or widget.get("CFBundleIdentifier") != widget_id
            or widget.get("NSExtension", {}).get("NSExtensionPointIdentifier")
            != "com.apple.widgetkit-extension"):
        raise ValueError("应用或 Widget 标识不匹配")
    if (finder.get("CFBundleIdentifier") != finder_id
            or finder.get("NSExtension", {}).get("NSExtensionPointIdentifier") != "com.apple.FinderSync"
            or any(finder.get(key) != app.get(key) for key in
                   ("CFBundleShortVersionString", "CFBundleVersion"))):
        raise ValueError("Finder 扩展标识或版本不匹配")
    if has_share == "1":
        share = plistlib.loads(Path(source + share_suffix + "/Contents/Info.plist").read_bytes())
        if (share.get("CFBundleIdentifier") != share_id
                or share.get("NSExtension", {}).get("NSExtensionPointIdentifier") != "com.apple.share-services"
                or any(share.get(key) != app.get(key) for key in
                       ("CFBundleShortVersionString", "CFBundleVersion"))):
            raise ValueError("分享扩展标识或版本不匹配")
except (OSError, ValueError, TypeError, AttributeError) as error:
    sys.exit(f"error: 无效的安装源：{error}")
PY

# 保存登记快照用于排障；不读取、写入或备份受系统保护的桌面布局数据库。
REGISTRATION_DIR="$(mktemp -d "${TMPDIR:-/private/tmp}/xstats-install.XXXXXX")"
echo "扩展登记快照：$REGISTRATION_DIR"

read_extension_registration() {
  local snapshot="$1"
  local identifier="$2" suffix="$3"
  if ! pluginkit -m -A -D -vvv -i "$identifier" >"$snapshot" 2>"$snapshot.stderr" \
      || [ -s "$snapshot.stderr" ]; then
    cat "$snapshot.stderr" >&2
    echo "error: 无法读取 $identifier 登记，停止安装；快照：$REGISTRATION_DIR" >&2
    return 1
  fi
  # --raw 在部分系统上返回 XPC 描述而非 plist，解析带字段名的详细列表。
  python3 - "$snapshot" "$identifier" "$suffix" >"$snapshot.paths" <<'PY'
from pathlib import Path
import re
import sys

snapshot, identifier, suffix = sys.argv[1:]
text = Path(snapshot).read_text()
records = []
path = None
try:
    for line in text.splitlines():
        field = re.fullmatch(r"\s*(Path|Parent Bundle) = (.+)", line)
        if not field:
            continue
        key, value = field.groups()
        if key == "Path":
            if path is not None:
                raise ValueError("扩展登记缺少父应用")
            path = value
        else:
            if (path is None or not path.endswith(suffix)
                    or path[:-len(suffix)] != value or not value.endswith(".app")
                    or not Path(value).is_absolute() or "\t" in path
                    or ".." in Path(value).parts):
                raise ValueError("扩展路径或父应用不匹配")
            records.append((path, value))
            path = None
    headers = re.findall(r"^\s*[+!=?\-]?\s*" + re.escape(identifier) + r"\([^\n]+\)",
                         text, re.MULTILINE)
    count = re.search(r"^\s*\((\d+) plug-ins?\)\s*$", text, re.MULTILINE)
    if (path is not None or len(headers) != len(records)
            or (count and int(count[1]) != len(records))
            or (not records
                and not re.fullmatch(r"\s*(?:\(no matches\)|\(0 plug-ins?\))?\s*", text))):
        raise ValueError("无法确认扩展登记列表完整性")
except ValueError as error:
    sys.exit(f"error: {error}；登记快照：{snapshot}")
for path, parent in records:
    print(path + "\t" + parent)
PY
}

read_extension_registration "$REGISTRATION_DIR/before.txt" "$WIDGET_ID" "$WIDGET_SUFFIX"
read_extension_registration "$REGISTRATION_DIR/finder-before.txt" "$FINDER_ID" "$FINDER_SUFFIX"
read_extension_registration "$REGISTRATION_DIR/share-before.txt" "$SHARE_ID" "$SHARE_SUFFIX"

# 即使父应用已改名或文件已删除，也按 Widget 登记中的确切路径注销。
# 其他工作区只取消登记并提示，绝不删除、移动或重新签名其构建。
LEGACY_UNREGISTERED=0
while IFS=$'\t' read -r widget parent; do
  if [ "$parent" != "$TARGET" ] && [ "$parent" != "$SOURCE" ]; then
    echo "提示：取消旧 Widget 登记，保留文件（仍可能被系统重新发现）：$parent"
  fi
  if ! pluginkit -r "$widget"; then
    echo "error: 无法注销旧 Widget，停止替换应用；登记快照：$REGISTRATION_DIR" >&2
    exit 1
  fi
done <"$REGISTRATION_DIR/before.txt.paths"

while IFS=$'\t' read -r finder parent; do
  pluginkit -r "$finder"
done <"$REGISTRATION_DIR/finder-before.txt.paths"

while IFS=$'\t' read -r share parent; do
  pluginkit -r "$share"
done <"$REGISTRATION_DIR/share-before.txt.paths"

while IFS= read -r parent; do
  "$LSREGISTER" -u "$parent"
  if [ "$parent" = /Applications/OpenStats.app ]; then
    LEGACY_UNREGISTERED=1
  fi
done < <(cut -f2 "$REGISTRATION_DIR/before.txt.paths" "$REGISTRATION_DIR/finder-before.txt.paths" \
  "$REGISTRATION_DIR/share-before.txt.paths" | sort -u)

# 先注销旧登记再退出旧进程，避免 Finder 在替换前从旧登记重启扩展。
# 按完整可执行路径匹配，避免终止其他工作区的同名应用或扩展。
python3 - "$SOURCE" "$TARGET" <<'PY' >"$REGISTRATION_DIR/process-patterns.txt"
import re
import sys

for app in [*sys.argv[1:], "/Applications/OpenStats.app"]:
    for executable in ["/Contents/MacOS/XStats",
                       "/Contents/PlugIns/XStatsWidget.appex/Contents/MacOS/XStatsWidget",
                       "/Contents/PlugIns/XStatsFinderExtension.appex/Contents/MacOS/XStatsFinderExtension",
                       "/Contents/PlugIns/XStatsShareExtension.appex/Contents/MacOS/XStatsShareExtension"]:
        print("^" + re.escape(app + executable) + "([[:space:]]|$)")
print("^" + re.escape("/Applications/OpenStats.app/Contents/MacOS/OpenStats") + "([[:space:]]|$)")
PY
while IFS= read -r pattern; do
  if pgrep -f "$pattern" >/dev/null; then
    pkill -f "$pattern" 2>/dev/null || true
    for _ in $(seq 1 25); do pgrep -f "$pattern" >/dev/null || break; sleep 0.2; done
    if pgrep -f "$pattern" >/dev/null; then
      echo "error: 目标应用或扩展尚未退出，请退出后重新安装" >&2
      exit 1
    fi
  fi
done <"$REGISTRATION_DIR/process-patterns.txt"

# 仅移除旧应用包；旧偏好、日志与历史数据库不迁移，也不删除。
if [ -d /Applications/OpenStats.app ]; then
  if [ "$LEGACY_UNREGISTERED" -eq 0 ]; then
    "$LSREGISTER" -u /Applications/OpenStats.app
  fi
  rm -rf /Applications/OpenStats.app
fi

if [ -d "$TARGET" ]; then
  # 已在登记循环中注销；重复注销可能返回 -10814 并中断替换。
  rm -rf "$TARGET"
fi
mv "$SOURCE" "$TARGET"
# 启动后由系统发现内嵌扩展，避免启动前额外触发一次登记。
if ! open -a "$TARGET"; then
  echo "error: 应用已替换，但启动失败；保留现有配置，登记快照：$REGISTRATION_DIR" >&2
  exit 1
fi

# 先等待系统发现；连续三次为空才补登记一次，再确认是否可见。
verify_extension_registration() {
  local snapshot="$1" identifier="$2" suffix="$3" label="$4"
  local expected attempt current_snapshot
  expected="$(printf '%s\t%s' "$TARGET$suffix" "$TARGET")"
  for attempt in 1 2 3 4 5; do
    current_snapshot="$snapshot"
    if [ "$attempt" -gt 1 ]; then
      current_snapshot="$snapshot.retry-$((attempt - 1))"
    fi
    read_extension_registration "$current_snapshot" "$identifier" "$suffix" || return 1
    if [ "$(cat "$current_snapshot.paths")" = "$expected" ]; then
      return 0
    fi
    if [ -s "$current_snapshot.paths" ] || [ "$attempt" -eq 5 ]; then
      cat "$current_snapshot" >&2
      echo "error: $label 登记未收敛到正式安装；应用已替换，保留全部配置和其他构建，请检查快照：$REGISTRATION_DIR" >&2
      return 1
    fi
    if [ "$attempt" -eq 3 ] && ! pluginkit -a "$TARGET$suffix"; then
      echo "error: $label 重新登记失败；保留现有配置，登记快照：$REGISTRATION_DIR" >&2
      return 1
    fi
    sleep 0.5
  done
}

verify_extension_registration "$REGISTRATION_DIR/after.txt" "$WIDGET_ID" "$WIDGET_SUFFIX" "Widget"
verify_extension_registration "$REGISTRATION_DIR/finder-after.txt" "$FINDER_ID" "$FINDER_SUFFIX" "Finder 扩展"
if [ "$HAS_SHARE" -eq 1 ]; then
  verify_extension_registration "$REGISTRATION_DIR/share-after.txt" "$SHARE_ID" "$SHARE_SUFFIX" "分享扩展"
else
  read_extension_registration "$REGISTRATION_DIR/share-after.txt" "$SHARE_ID" "$SHARE_SUFFIX"
  if [ -s "$REGISTRATION_DIR/share-after.txt.paths" ]; then
    echo "error: 回装后仍存在分享扩展登记；登记快照：$REGISTRATION_DIR" >&2
    exit 1
  fi
fi

# Finder 和打开／保存对话框可以各自承载扩展。只检查 Finder 自己的服务。
finder_extension_processes() {
  local services
  if ! services="$(launchctl print "pid/$1")" || ! awk -v prefix="$FINDER_ID." '
    $1 == "services" && $2 == "=" && $3 == "{" { in_services = 1; next }
    in_services && $1 == "}" { saw_services = 1; exit }
    in_services && $1 ~ /^[1-9][0-9]*$/ &&
      index($NF, prefix) == 1 && length($NF) == length(prefix) + 36 { print $1 }
    END { if (!saw_services) exit 1 }
  ' <<<"$services"; then
    echo "error: 无法确认 Finder 扩展实例；快照：$REGISTRATION_DIR" >&2
    return 1
  fi
}

# macOS 自身也可能连续登记同一路径。若同一个 Finder 保留了两份实例，
# 在应用已启动后定向刷新一次扩展，使 Finder 从当前登记重新加载。
finder_pid="$(pgrep -x -u "$UID" Finder || true)"
if [ -n "$finder_pid" ] &&
    [ "$(ps -p "$finder_pid" -o comm=)" = /System/Library/CoreServices/Finder.app/Contents/MacOS/Finder ]; then
  sleep 1
  finder_pids="$(finder_extension_processes "$finder_pid")"
  if [[ "$finder_pids" == *$'\n'* ]]; then
    echo "检测到 Finder 重复加载扩展，正在刷新 XStats Finder 扩展"
    pluginkit -r "$TARGET$FINDER_SUFFIX"
    for extension_pid in $finder_pids; do
      if [ "$(ps -p "$extension_pid" -o comm=)" = \
          "$TARGET$FINDER_SUFFIX/Contents/MacOS/XStatsFinderExtension" ]; then
        kill -TERM "$extension_pid" 2>/dev/null || true
      fi
    done
    finder_exit_confirmed=0
    for attempt in 1 2 3 4 5; do
      finder_pids="$(finder_extension_processes "$finder_pid")" || break
      if [ -z "$finder_pids" ]; then
        finder_exit_confirmed=1
        break
      fi
      if [ "$attempt" -eq 5 ]; then
        echo "error: Finder 扩展未退出；快照：$REGISTRATION_DIR" >&2
        break
      fi
      sleep 0.25
    done
    # 即使无法确认旧实例退出，也先恢复已注销的扩展登记。
    verify_extension_registration "$REGISTRATION_DIR/finder-recovered.txt" "$FINDER_ID" \
      "$FINDER_SUFFIX" "Finder 扩展"
    [ "$finder_exit_confirmed" -eq 1 ] || exit 1
    sleep 1
    finder_pids="$(finder_extension_processes "$finder_pid")"
    if [[ "$finder_pids" == *$'\n'* ]]; then
      echo "error: Finder 仍加载了多份 XStats 扩展；快照：$REGISTRATION_DIR" >&2
      exit 1
    fi
  fi
fi

version="$(defaults read "$TARGET/Contents/Info" CFBundleShortVersionString) ($(defaults read "$TARGET/Contents/Info" CFBundleVersion))"
echo "✅ 已安装并启动 XStats ${version}：${TARGET}"
