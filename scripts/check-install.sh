#!/usr/bin/env bash
# DS Bot / DSH ARM64 离线安装检查脚本
# 只读检查：不安装、不修改已安装文件、不需要管理员权限。
# 说明：版本探测会实际执行 AppImage；没有 libfuse2 时会用 --appimage-extract-and-run 解包到临时目录运行。
# 用法: bash check-install.sh [--target all|dsh|ds-bot] [--dir <离线包目录>]
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DIR="$SCRIPT_DIR"
TARGET="all"

usage() {
  cat <<'USAGE'
用法: bash check-install.sh [--target all|dsh|ds-bot] [--dir <离线包目录>]
  --target all      默认；同时检查 DS Bot 和 DSH
  --target ds-bot   只检查 DS Bot
  --target dsh      只检查 DSH
  --dir <目录>      离线包所在目录（默认：本脚本所在目录），用于查找 AppImage 和 SHA256SUMS 文件
本脚本只读检查，不安装任何东西、不需要管理员权限。
USAGE
}

while [ $# -gt 0 ]; do
  case "$1" in
    --target)
      if [ $# -lt 2 ]; then echo "错误：--target 需要 all、dsh 或 ds-bot"; exit 2; fi
      TARGET="$2"
      shift 2
      ;;
    --target=*)
      TARGET="${1#*=}"
      shift
      ;;
    --dir)
      if [ $# -lt 2 ]; then echo "错误：--dir 需要一个目录"; exit 2; fi
      DIR="$2"
      shift 2
      ;;
    --dir=*)
      DIR="${1#*=}"
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "未知参数: $1（--help 看用法）"
      exit 2
      ;;
  esac
done

case "$TARGET" in
  all|dsh|ds-bot) ;;
  *) echo "错误：--target 只能是 all、dsh 或 ds-bot"; exit 2 ;;
esac

if [ ! -d "$DIR" ]; then
  echo "错误：离线包目录不存在：$DIR"
  exit 2
fi
DIR="$(cd "$DIR" && pwd)"

PASS=0
FAIL=0
WARN=0
pass() { PASS=$((PASS + 1)); printf '✅ %s\n' "$*"; }
fail() { FAIL=$((FAIL + 1)); printf '❌ %s\n' "$*"; }
warn() { WARN=$((WARN + 1)); printf '⚠️  %s\n' "$*"; }

has_fuse() {
  if command -v ldconfig >/dev/null 2>&1 && ldconfig -p 2>/dev/null | grep -q 'libfuse\.so\.2'; then
    return 0
  fi
  local p
  for p in /lib/libfuse.so.2 /usr/lib/libfuse.so.2 /usr/lib64/libfuse.so.2 /lib/*/libfuse.so.2 /usr/lib/*/libfuse.so.2; do
    [ -e "$p" ] && return 0
  done
  return 1
}

desktop_dir() {
  local d=""
  if command -v xdg-user-dir >/dev/null 2>&1; then
    d="$(xdg-user-dir DESKTOP 2>/dev/null || true)"
  fi
  if [ -z "$d" ] || [ "$d" = "$HOME" ] || [ ! -d "$d" ]; then
    if [ -d "$HOME/桌面" ]; then
      d="$HOME/桌面"
    elif [ -d "$HOME/Desktop" ]; then
      d="$HOME/Desktop"
    else
      d="$HOME/Desktop"
    fi
  fi
  printf '%s' "$d"
}

find_appimage() {
  local prefix="$1" f
  for f in "$DIR"/"$prefix"-*-linux-arm64.AppImage; do
    if [ -f "$f" ]; then
      printf '%s\n' "$f"
      return 0
    fi
  done
  # DSH AppImage 在 GitHub Release 原始文件名是小写 dsh-...，交付时可能改为大写 DSH-...
  if [ "$prefix" = "DSH" ]; then
    for f in "$DIR"/dsh-*-linux-arm64.AppImage; do
      if [ -f "$f" ]; then
        printf '%s\n' "$f"
        return 0
      fi
    done
  fi
  return 1
}

sums_pick_base() {
  # 从校验文件里挑出第一个匹配前缀的 .AppImage 文件名
  local sums="$1" prefix="$2"
  awk -v pre="$prefix" '
    {
      n = $2
      sub(/^\*/, "", n)
      sub(/^\.\//, "", n)
      m = split(n, parts, "/")
      f = parts[m]
      if (index(f, pre) == 1 && f ~ /\.AppImage$/) { print f; exit }
    }' "$sums" | tr -d '\r'
}

checksum_for() {
  local sums="$1" base="$2"
  awk -v base="$base" '
    {
      n = $2
      sub(/^\*/, "", n)
      sub(/^\.\//, "", n)
      m = split(n, parts, "/")
      if (parts[m] == base) { print $1; exit }
    }' "$sums" | tr -d '\r'
}

sha_of() {
  sha256sum "$1" 2>/dev/null | awk '{print $1}'
}

first_line() {
  printf '%s\n' "$1" | tr -d '\r' | head -n 1 | cut -c1-200
}

first_version_line() {
  printf '%s\n' "$1" | tr -d '\r' | grep -E '[0-9]+\.[0-9]+' | head -n 1 | cut -c1-200
}

check_exec() {
  local label="$1" file="$2"
  if [ ! -f "$file" ]; then
    fail "$label：不存在（$file）"
  elif [ ! -x "$file" ]; then
    fail "$label：存在但不可执行（$file；请 chmod +x）"
  else
    pass "$label：$file（可执行）"
  fi
}

check_file() {
  local label="$1" file="$2"
  if [ -f "$file" ]; then
    pass "$label：$file"
  else
    fail "$label：未找到（$file）"
  fi
}

check_sha() {
  local label="$1" file="$2" expected="$3" actual
  actual="$(sha_of "$file")"
  if [ -z "$actual" ]; then
    fail "$label：无法计算 SHA256（文件不存在或 sha256sum 不可用）"
  elif [ "$actual" = "$expected" ]; then
    pass "$label：SHA256 一致（${expected:0:12}…）"
  else
    fail "$label：SHA256 不一致（期望 ${expected:0:12}…，实际 ${actual:0:12}…）"
  fi
}

probe_version_dsbot() {
  local app="$1" out rc out2 rc2 line line2
  if ! command -v timeout >/dev/null 2>&1; then
    warn "DS Bot 版本探测：系统缺少 timeout 命令，跳过（避免启动后无法自动结束）"
    return
  fi
  # 1) 直接执行 --version
  out="$(timeout -k 5 20 "$app" --version 2>&1)"
  rc=$?
  line="$(first_version_line "$out")"
  if [ -n "$line" ] && { [ "$rc" -eq 0 ] || printf '%s' "$out" | grep -q 'DS Bot'; }; then
    pass "DS Bot 版本探测：$line"
    return
  fi
  # 2) 失败时用 --appimage-extract-and-run 兜底重试（没有 libfuse2 时会走这条路）
  out2="$(timeout -k 5 180 "$app" --appimage-extract-and-run --version 2>&1)"
  rc2=$?
  line2="$(first_version_line "$out2")"
  if [ -n "$line2" ] && { [ "$rc2" -eq 0 ] || printf '%s' "$out2" | grep -q 'DS Bot'; }; then
    pass "DS Bot 版本探测（解包运行）：$line2"
    return
  fi
  if [ -z "${DISPLAY:-}" ] && [ -z "${WAYLAND_DISPLAY:-}" ]; then
    warn "DS Bot 版本探测：无显示环境（DISPLAY/WAYLAND_DISPLAY 均未设置），跳过 GUI 版本探测"
  elif [ "$rc" -eq 124 ] || [ "$rc2" -eq 124 ]; then
    warn "DS Bot 版本探测超时（退出码 $rc / 解包重试 $rc2）：应用可能忽略 --version 并启动了界面；请手动打开应用确认版本"
  else
    fail "DS Bot 版本探测失败（退出码 $rc / 解包重试 $rc2）：$(first_line "${out2:-$out}")"
  fi
}

probe_version_dsh() {
  local app="$1" out rc out2 rc2 line line2
  if ! command -v timeout >/dev/null 2>&1; then
    warn "DSH 版本探测：系统缺少 timeout 命令，跳过（避免启动后无法自动结束）"
    return
  fi
  # DSH AppImage 的 AppRun 把参数原样传给 DSH CLI（没有 --args）：--version
  out="$(timeout -k 5 30 "$app" --version 2>&1)"
  rc=$?
  line="$(first_version_line "$out")"
  if [ "$rc" -eq 0 ] && [ -n "$line" ]; then
    pass "DSH 版本探测：$line"
    return
  fi
  out2="$(timeout -k 5 120 "$app" --appimage-extract-and-run --version 2>&1)"
  rc2=$?
  line2="$(first_version_line "$out2")"
  if [ "$rc2" -eq 0 ] && [ -n "$line2" ]; then
    pass "DSH 版本探测（解包运行）：$line2"
    return
  fi
  if [ -z "${DISPLAY:-}" ] && [ -z "${WAYLAND_DISPLAY:-}" ]; then
    warn "DSH 版本探测：无显示环境（DISPLAY/WAYLAND_DISPLAY 均未设置），未能确认命令行版本；已跳过"
  elif [ "$rc" -eq 124 ] || [ "$rc2" -eq 124 ]; then
    warn "DSH 版本探测超时（退出码 $rc / 解包重试 $rc2）：--version 未返回；请手动运行 dsh --version 确认"
  else
    fail "DSH 版本探测失败（退出码 $rc / 解包重试 $rc2）：$(first_line "${out2:-$out}")"
  fi
}

check_env() {
  echo "== 系统环境 =="
  local arch kernel glibc
  arch="$(uname -m 2>/dev/null || echo 未知)"
  case "$arch" in
    aarch64|arm64) pass "架构：$arch（ARM64）" ;;
    *) fail "架构：$arch（需要 aarch64/arm64）" ;;
  esac
  if [ -r /etc/os-release ]; then
    # shellcheck disable=SC1091
    . /etc/os-release
    pass "发行版：${PRETTY_NAME:-${NAME:-未知}}"
  else
    warn "发行版：读不到 /etc/os-release"
  fi
  kernel="$(uname -r 2>/dev/null || echo 未知)"
  if [ "$kernel" = "未知" ]; then warn "内核：无法读取"; else pass "内核：$kernel"; fi
  glibc="$(ldd --version 2>&1 | head -n 1 || true)"
  if printf '%s' "$glibc" | grep -qi 'glibc\|GNU libc\|GNU C Library'; then
    pass "glibc：$glibc"
  else
    warn "glibc：无法读取版本（ldd --version 输出：${glibc:-空}）"
  fi
  if has_fuse; then
    pass "FUSE：libfuse.so.2 已安装（AppImage 可直接挂载运行）"
  else
    warn "FUSE：未检测到 libfuse2（不影响使用；安装脚本/包装器会自动用 --appimage-extract-and-run 解包运行，首次启动较慢）"
  fi
}

check_dsbot() {
  echo
  echo "== DS Bot 检查 =="
  local bp=$PASS bf=$FAIL bw=$WARN
  local src="" src_base="" sums="$DIR/SHA256SUMS-arm64.txt" base="" expected=""
  local app="$HOME/.local/bin/ds-bot.AppImage"
  local wrapper="$HOME/.local/bin/dsbot"
  local desk=""

  src="$(find_appimage "DS-Bot")" || src=""
  if [ -n "$src" ]; then
    pass "离线包：找到 $(basename "$src")"
    src_base="$(basename "$src")"
  else
    warn "离线包：$DIR 里没有 DS-Bot-*-linux-arm64.AppImage（继续检查已安装内容）"
  fi

  check_exec "已安装 AppImage" "$app"
  check_exec "启动命令 dsbot" "$wrapper"

  if [ ! -f "$sums" ]; then
    fail "SHA256：离线目录缺少校验文件 SHA256SUMS-arm64.txt，无法校验"
  else
    base="$src_base"
    if [ -z "$base" ]; then base="$(sums_pick_base "$sums" "DS-Bot-")"; fi
    if [ -z "$base" ]; then
      fail "SHA256：校验文件 SHA256SUMS-arm64.txt 里没有 DS-Bot-*.AppImage 的条目"
    else
      expected="$(checksum_for "$sums" "$base")"
      if [ -z "$expected" ]; then
        fail "SHA256：校验文件里找不到 $base 的哈希"
      else
        if [ -n "$src" ]; then check_sha "离线包 SHA256（$base）" "$src" "$expected"; fi
        if [ -f "$app" ]; then check_sha "已安装 AppImage SHA256" "$app" "$expected"; fi
      fi
    fi
  fi

  check_file "菜单项" "$HOME/.local/share/applications/ds-bot.desktop"
  desk="$(desktop_dir)"
  check_exec "桌面快捷方式" "$desk/DS Bot.desktop"
  check_file "图标" "$HOME/.local/share/icons/ds-bot.png"

  if [ -x "$app" ]; then
    probe_version_dsbot "$app"
  else
    warn "版本探测：已安装 AppImage 不存在或不可执行，跳过"
  fi
  echo "-- DS Bot 汇总：通过 $((PASS - bp)) 项，失败 $((FAIL - bf)) 项，提示 $((WARN - bw)) 项"
}

check_dsh() {
  echo
  echo "== DSH 检查 =="
  local bp=$PASS bf=$FAIL bw=$WARN
  local src="" src_base="" sums="$DIR/SHA256SUMS-dsh-appimage-arm64.txt" base="" expected=""
  local app="$HOME/.local/bin/dsh.AppImage"
  local wrapper="$HOME/.local/bin/dsh"
  local desk=""

  src="$(find_appimage "DSH")" || src=""
  if [ -n "$src" ]; then
    pass "离线包：找到 $(basename "$src")"
    src_base="$(basename "$src")"
  else
    warn "离线包：$DIR 里没有 DSH-*-linux-arm64.AppImage（继续检查已安装内容）"
  fi

  check_exec "已安装 AppImage" "$app"
  check_exec "启动命令 dsh" "$wrapper"

  if [ ! -f "$sums" ]; then
    fail "SHA256：离线目录缺少校验文件 SHA256SUMS-dsh-appimage-arm64.txt，无法校验"
  else
    base="$src_base"
    if [ -z "$base" ]; then base="$(sums_pick_base "$sums" "DSH-")"; fi
    if [ -z "$base" ]; then base="$(sums_pick_base "$sums" "dsh-")"; fi
    if [ -z "$base" ]; then
      fail "SHA256：校验文件 SHA256SUMS-dsh-appimage-arm64.txt 里没有 DSH-*.AppImage 的条目"
    else
      expected="$(checksum_for "$sums" "$base")"
      if [ -z "$expected" ]; then
        fail "SHA256：校验文件里找不到 $base 的哈希"
      else
        if [ -n "$src" ]; then check_sha "离线包 SHA256（$base）" "$src" "$expected"; fi
        if [ -f "$app" ]; then check_sha "已安装 AppImage SHA256" "$app" "$expected"; fi
      fi
    fi
  fi

  check_file "菜单项" "$HOME/.local/share/applications/dsh.desktop"
  desk="$(desktop_dir)"
  check_exec "桌面快捷方式" "$desk/DSH.desktop"
  check_file "图标" "$HOME/.local/share/icons/dsh.png"

  if [ -x "$app" ]; then
    probe_version_dsh "$app"
  else
    warn "版本探测：已安装 AppImage 不存在或不可执行，跳过"
  fi
  echo "-- DSH 汇总：通过 $((PASS - bp)) 项，失败 $((FAIL - bf)) 项，提示 $((WARN - bw)) 项"
}

echo "离线包目录: $DIR"
echo "检查目标: $TARGET"
echo "检查时间: $(date '+%Y-%m-%d %H:%M:%S')"
echo
check_env

if [ "$TARGET" = "all" ] || [ "$TARGET" = "ds-bot" ]; then
  check_dsbot
fi
if [ "$TARGET" = "all" ] || [ "$TARGET" = "dsh" ]; then
  check_dsh
fi

echo
echo "== 总结 =="
echo "通过 $PASS 项，失败 $FAIL 项，提示 $WARN 项"
if [ "$FAIL" -eq 0 ]; then
  echo "检查结果：成功"
  exit 0
else
  echo "检查结果：失败"
  exit 1
fi