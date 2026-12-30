#!/usr/bin/env bash
# DS Bot ARM64 离线安装脚本
# 用法: bash install.sh [--mode appimage|deb]   (默认 appimage：不需要管理员权限)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

MODE="appimage"
while [ $# -gt 0 ]; do
  case "$1" in
    --mode) MODE="${2:-auto}"; shift 2 ;;
    --mode=*) MODE="${1#*=}"; shift ;;
    -h|--help)
      cat <<'USAGE'
用法: bash install.sh [--mode appimage|deb]
  --mode appimage 默认；不需要管理员权限，把 AppImage 放到 ~/.local/bin 并建启动器
  --mode deb      用 dpkg 安装 .deb（Kylin 桌面/Debian/Ubuntu 系，需要管理员密码）
  --mode auto      优先 deb，失败时改用 appimage
USAGE
      exit 0 ;;
    *) echo "未知参数: $1（--help 看用法）"; exit 2 ;;
  esac
done

echo "== 1. 检查系统架构 =="
ARCH="$(uname -m)"
echo "当前架构: $ARCH"
case "$ARCH" in
  aarch64|arm64) echo "OK：ARM64 架构" ;;
  *) echo "错误：这个离线包只支持 ARM64 (aarch64) Linux，当前是 $ARCH。"; exit 1 ;;
esac
if [ -r /etc/os-release ]; then . /etc/os-release; echo "系统: ${PRETTY_NAME:-未知}"; fi

echo "== 2. 校验文件完整性 =="
if [ -f SHA256SUMS-arm64.txt ]; then
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum -c SHA256SUMS-arm64.txt || { echo "校验失败：离线包可能下载不完整，请重新拷贝。"; exit 1; }
  else
    echo "找不到 sha256sum，跳过校验"
  fi
else
  echo "未找到 SHA256SUMS-arm64.txt，跳过校验"
fi

DEB="$(ls DS-Bot-*-linux-arm64.deb 2>/dev/null | head -n1 || true)"
APPIMAGE="$(ls DS-Bot-*-linux-arm64.AppImage 2>/dev/null | head -n1 || true)"
echo "发现 deb: ${DEB:-无}"
echo "发现 AppImage: ${APPIMAGE:-无}"

if [ -z "$DEB" ] && [ -z "$APPIMAGE" ]; then
  echo "错误：目录里没有找到 ARM64 的 .deb 或 .AppImage 文件。"; exit 1
fi

install_deb() {
  [ -n "$DEB" ] || { echo "没有 .deb 文件"; return 1; }
  [ "$(id -u)" -eq 0 ] && SUDO="" || SUDO="sudo"
  echo "== 3. 安装 deb（需要管理员密码，仅安装本软件，不装系统服务） =="
  echo "执行: $SUDO dpkg -i $DEB"
  if $SUDO dpkg -i "$DEB"; then
    echo "安装成功。可以在应用菜单找到 DS Bot，或在终端运行: dsbot"
    return 0
  fi
  echo "dpkg 提示缺少依赖。尝试本地已缓存的依赖修复（不联网则可能失败）..."
  if command -v apt-get >/dev/null 2>&1; then
    $SUDO apt-get -f install -y --no-download || true
  fi
  echo "--- 当前缺失依赖 (dpkg --audit) ---"
  dpkg --audit || true
  echo "如果上面有缺失依赖且无法联网安装，请改用 AppImage 方式：bash install.sh --mode appimage"
  return 1
}

install_appimage() {
  [ -n "$APPIMAGE" ] || { echo "没有 AppImage 文件"; return 1; }
  echo "== 3. 安装 AppImage 到 ~/.local/bin（不需要管理员权限，不写系统目录） =="
  mkdir -p "$HOME/.local/bin" "$HOME/.local/share/applications" "$HOME/.local/share/icons"
  HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  if [ -f "$HERE/ds-bot.png" ]; then cp -f "$HERE/ds-bot.png" "$HOME/.local/share/icons/ds-bot.png"; chmod 644 "$HOME/.local/share/icons/ds-bot.png"; fi
  DEST="$HOME/.local/bin/ds-bot.AppImage"
  cp -f "$APPIMAGE" "$DEST"
  chmod +x "$DEST"
  # 包装器：有 libfuse2 就直接跑；没有就自动用 extract-and-run 模式
  cat > "$HOME/.local/bin/dsbot" <<'WRAP'
#!/usr/bin/env bash
APP="$HOME/.local/bin/ds-bot.AppImage"
if ldconfig -p 2>/dev/null | grep -q 'libfuse\.so\.2'; then
  exec "$APP" "$@"
else
  exec "$APP" --appimage-extract-and-run "$@"
fi
WRAP
  chmod +x "$HOME/.local/bin/dsbot"
  # 生成菜单启动器
  EXEC="$HOME/.local/bin/dsbot"
  cat > "$HOME/.local/share/applications/ds-bot.desktop" <<DESK
[Desktop Entry]
Type=Application
Name=DS Bot
Comment=DeepSeek Harness + DS Bot (ARM64, AppImage)
Exec=$EXEC %U
Icon=$HOME/.local/share/icons/ds-bot.png
Terminal=false
Categories=Utility;Development;
StartupWMClass=dsbot
DESK
  # 桌面图标（桌面目录可能是 桌面 或 Desktop）
  DESKTOP_DIR="$(xdg-user-dir DESKTOP 2>/dev/null || true)"
  if [ -z "$DESKTOP_DIR" ] || [ ! -d "$DESKTOP_DIR" ]; then
    if [ -d "$HOME/桌面" ]; then DESKTOP_DIR="$HOME/桌面"; else DESKTOP_DIR="$HOME/Desktop"; fi
  fi
  mkdir -p "$DESKTOP_DIR" 2>/dev/null || true
  if [ -d "$DESKTOP_DIR" ]; then
    cp -f "$HOME/.local/share/applications/ds-bot.desktop" "$DESKTOP_DIR/DS Bot.desktop" 2>/dev/null || true
    chmod +x "$DESKTOP_DIR/DS Bot.desktop" 2>/dev/null || true
    command -v gio >/dev/null 2>&1 && gio set "$DESKTOP_DIR/DS Bot.desktop" metadata::trusted true 2>/dev/null || true
    echo "已在桌面放置图标: $DESKTOP_DIR/DS Bot.desktop"
  fi
  echo "安装完成：已复制到 $DEST"
  echo "启动方式：桌面菜单里的 DS Bot，或终端执行 dsbot。"
  echo "（如果在远程终端里看不到图形界面，请在本地桌面会话中启动。）"
  return 0
}

case "$MODE" in
  deb) install_deb || exit 1 ;;
  appimage) install_appimage || exit 1 ;;
  auto)
    if [ -n "$DEB" ] && command -v dpkg >/dev/null 2>&1; then
      install_deb || { echo "deb 安装未完成，自动改用 AppImage..."; install_appimage || exit 1; }
    else
      install_appimage || exit 1
    fi
    ;;
  *) echo "--mode 只能是 deb、appimage 或 auto"; exit 2 ;;
esac
echo "== 完成 =="