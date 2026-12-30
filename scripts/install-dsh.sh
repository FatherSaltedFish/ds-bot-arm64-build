#!/usr/bin/env bash
# DSH ARM64 离线安装脚本（DeepSeek Harness Web，AppImage 方式）
# 用法: bash install-dsh.sh [--mode appimage] [--uninstall]
# 默认 AppImage 模式：不需要管理员权限，只写当前用户目录。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

MODE="appimage"
UNINSTALL=0
while [ $# -gt 0 ]; do
  case "$1" in
    --uninstall)
      UNINSTALL=1
      shift
      ;;
    --mode)
      if [ $# -lt 2 ]; then echo "错误：--mode 需要一个值（只支持 appimage）"; exit 2; fi
      MODE="$2"
      shift 2
      ;;
    --mode=*)
      MODE="${1#*=}"
      shift
      ;;
    -h|--help)
      cat <<'USAGE'
用法: bash install-dsh.sh [--mode appimage] [--uninstall]
  --mode appimage  默认；不需要管理员权限，把 DSH AppImage 放到 ~/.local/bin 并建启动器
  --uninstall      卸载本脚本安装的 DSH（保留 ~/.dsh 里的配置、模型密钥和会话）
  -h, --help       显示本帮助
USAGE
      exit 0
      ;;
    *)
      echo "未知参数: $1（--help 看用法）"
      exit 2
      ;;
  esac
done

if [ "$MODE" != "appimage" ]; then
  echo "--mode 只支持 appimage（本离线包按 AppImage 交付，不需要 sudo）"
  exit 2
fi

BIN_DIR="$HOME/.local/bin"
APP_DEST="$BIN_DIR/dsh.AppImage"
WRAPPER="$BIN_DIR/dsh"
APPS_DIR="$HOME/.local/share/applications"
ICON_DIR="$HOME/.local/share/icons"
ICON="$ICON_DIR/dsh.png"
DESKTOP_ENTRY="$APPS_DIR/dsh.desktop"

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

if [ "$UNINSTALL" -eq 1 ]; then
  echo "== 卸载 DSH（只删除本脚本安装的文件） =="
  rm -f "$APP_DEST" "$WRAPPER" "$ICON" "$DESKTOP_ENTRY"
  DSK="$(desktop_dir)"
  if [ -n "$DSK" ]; then
    rm -f "$DSK/DSH.desktop"
  fi
  echo "已删除：$APP_DEST"
  echo "已删除：$WRAPPER"
  echo "已删除：$DESKTOP_ENTRY"
  echo "已删除：$DSK/DSH.desktop"
  echo "已删除：$ICON"
  echo "保留：~/.dsh（profile、配置、模型密钥、会话）和离线安装包。"
  echo "== 完成 =="
  exit 0
fi

echo "== 1. 检查系统架构 =="
ARCH="$(uname -m)"
echo "当前架构: $ARCH"
case "$ARCH" in
  aarch64|arm64) echo "OK：ARM64 架构" ;;
  *) echo "错误：这个离线包只支持 ARM64 (aarch64) Linux，当前是 $ARCH。"; exit 1 ;;
esac
if [ -r /etc/os-release ]; then
  # shellcheck disable=SC1091
  . /etc/os-release
  echo "系统: ${PRETTY_NAME:-未知}"
fi

APPIMAGE="$(ls DSH-*-linux-arm64.AppImage 2>/dev/null | head -n1 || true)"
if [ -z "$APPIMAGE" ]; then
  # 兼容 GitHub Release 原始的小写文件名 dsh-...AppImage
  APPIMAGE="$(ls dsh-*-linux-arm64.AppImage 2>/dev/null | head -n1 || true)"
fi
echo "发现 DSH AppImage: ${APPIMAGE:-无}"
if [ -z "$APPIMAGE" ]; then
  echo "错误：目录里没有找到 DSH-*-linux-arm64.AppImage。请确认离线包已完整拷贝到本目录。"
  exit 1
fi

echo "== 2. 校验文件完整性 =="
SUMS="SHA256SUMS-dsh-appimage-arm64.txt"
if [ -f "$SUMS" ]; then
  if command -v sha256sum >/dev/null 2>&1; then
    EXPECTED="$(awk -v base="$(basename "$APPIMAGE")" '
      {
        n = $2
        sub(/^\*/, "", n)
        sub(/^\.\//, "", n)
        m = split(n, parts, "/")
        if (parts[m] == base) { print $1; exit }
      }' "$SUMS" | tr -d '\r')"
    if [ -z "$EXPECTED" ]; then
      echo "校验文件 $SUMS 中没有 $APPIMAGE 的条目，跳过校验。"
    else
      ACTUAL="$(sha256sum "$APPIMAGE" | awk '{print $1}')"
      if [ "$ACTUAL" != "$EXPECTED" ]; then
        echo "校验失败：$APPIMAGE 的 SHA256 与 $SUMS 不一致，离线包可能拷贝不完整或被改动，已停止安装。"
        exit 1
      fi
      echo "OK：$APPIMAGE 的 SHA256 校验通过"
    fi
  else
    echo "找不到 sha256sum，跳过校验"
  fi
else
  echo "未找到 $SUMS，跳过校验（无法确认文件完整性）"
fi

echo "== 3. 安装 DSH AppImage 到 ~/.local/bin（不需要管理员权限，不写系统目录） =="
mkdir -p "$BIN_DIR" "$APPS_DIR" "$ICON_DIR"
cp -f "$APPIMAGE" "$APP_DEST"
chmod +x "$APP_DEST"

# 启动包装器：参数原样传给 AppImage。AppRun 在无参数时默认执行 dsh web，
# 带参数时把参数原样转给 DSH CLI（如 dsh web、dsh --version、dsh plugin ...）。
# 注意：DSH AppImage 没有 --args 这个参数，传了会被 CLI 拒绝。
# 没有 libfuse2 时自动改用 --appimage-extract-and-run 解包运行。
cat > "$WRAPPER" <<'WRAP'
#!/usr/bin/env bash
APP="$HOME/.local/bin/dsh.AppImage"

has_libfuse2() {
  if command -v ldconfig >/dev/null 2>&1 && ldconfig -p 2>/dev/null | grep -q 'libfuse\.so\.2'; then
    return 0
  fi
  local p
  for p in /lib/libfuse.so.2 /usr/lib/libfuse.so.2 /usr/lib64/libfuse.so.2 /lib/*/libfuse.so.2 /usr/lib/*/libfuse.so.2; do
    [ -e "$p" ] && return 0
  done
  return 1
}

if has_libfuse2; then
  exec "$APP" "$@"
else
  exec "$APP" --appimage-extract-and-run "$@"
fi
WRAP
chmod +x "$WRAPPER"

if [ -f "$SCRIPT_DIR/dsh.png" ]; then
  cp -f "$SCRIPT_DIR/dsh.png" "$ICON"
  chmod 644 "$ICON" 2>/dev/null || true
  echo "已安装图标（独立 dsh.png）: $ICON"
elif [ -f "$SCRIPT_DIR/ds-bot.png" ]; then
  cp -f "$SCRIPT_DIR/ds-bot.png" "$ICON"
  chmod 644 "$ICON" 2>/dev/null || true
  echo "未找到独立图标 dsh.png，先用 ds-bot.png 复制为 dsh.png（以后可用独立 dsh.png 覆盖）"
else
  echo "提示：目录里没有 dsh.png 或 ds-bot.png，菜单项暂时没有自定义图标。"
fi

# 菜单启动器：Terminal=true，让终端窗口显示 dsh web 的输出与访问地址。
cat > "$DESKTOP_ENTRY" <<DESK
[Desktop Entry]
Type=Application
Name=DSH
Name[zh_CN]=DeepSeek Harness (DSH)
GenericName=DeepSeek Harness
Comment=DeepSeek Harness Web (ARM64, AppImage)
Exec="$WRAPPER" web
Path=$HOME
Icon=$ICON
Terminal=true
Categories=Development;Utility;
StartupNotify=false
DESK
chmod 644 "$DESKTOP_ENTRY"

# 桌面快捷方式（桌面目录可能是 桌面 或 Desktop）
DESKTOP_DIR="$(desktop_dir)"
mkdir -p "$DESKTOP_DIR" 2>/dev/null || true
if [ -d "$DESKTOP_DIR" ]; then
  cp -f "$DESKTOP_ENTRY" "$DESKTOP_DIR/DSH.desktop" 2>/dev/null || true
  chmod +x "$DESKTOP_DIR/DSH.desktop" 2>/dev/null || true
  if command -v gio >/dev/null 2>&1; then
    gio set "$DESKTOP_DIR/DSH.desktop" metadata::trusted true 2>/dev/null || true
  fi
  echo "已在桌面放置快捷方式: $DESKTOP_DIR/DSH.desktop"
else
  echo "提示：找不到桌面目录（$DESKTOP_DIR），跳过桌面快捷方式；菜单项仍已创建。"
fi

echo "== 完成 =="
echo "安装位置：$APP_DEST"
echo "启动命令：$WRAPPER"
echo "  - 双击桌面/菜单里的 DSH：启动 dsh web，终端窗口显示访问地址；"
echo "  - 终端运行 dsh：同样启动 dsh web；"
echo "  - 终端运行 dsh web、dsh --version、dsh plugin ...：参数经 AppRun 原样传给 DSH CLI。"
echo "首次启动会在 ~/.dsh 下创建 web profile；模型密钥请在界面里自行配置。"
echo "卸载：bash install-dsh.sh --uninstall（不会删除 ~/.dsh 里的数据）"