#!/usr/bin/env bash
# DS Bot 插件版（预置 DSH web profile）离线安装脚本
# 用法: bash install-plugin-profile.sh [--uninstall]
# 需要先装好 DSH（bash install-dsh.sh）；不需要管理员权限，不联网。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

ARCHIVE="ds-bot-plugin-web-profile-arm64.tar.gz"
SUMS="SHA256SUMS-plugin-profile.txt"
DSH_HOME_DIR="${DSH_HOME:-$HOME/.dsh}"
PROFILE_DIR="$DSH_HOME_DIR/profiles/web"

UNINSTALL=0
while [ $# -gt 0 ]; do
  case "$1" in
    --uninstall) UNINSTALL=1; shift ;;
    -h|--help)
      cat <<'USAGE'
用法: bash install-plugin-profile.sh [--uninstall]
  安装：把预置的 DSH web profile（已装好 ds-bot 插件）解压到 ~/.dsh/profiles/web
  卸载：把 ~/.dsh/profiles/web 改名备份为 web.bak-时间戳（不删除数据）
  可用环境变量 DSH_HOME 指定 DSH 主目录（默认 ~/.dsh）
USAGE
      exit 0 ;;
    *) echo "未知参数: $1（--help 看用法）"; exit 2 ;;
  esac
done

ARCH="$(uname -m)"
case "$ARCH" in
  aarch64|arm64) ;;
  *) echo "错误：这个离线包只支持 ARM64 (aarch64) Linux，当前是 $ARCH。"; exit 1 ;;
esac

TS="$(date +%Y%m%d-%H%M%S)"

if [ "$UNINSTALL" -eq 1 ]; then
  if [ -d "$PROFILE_DIR" ]; then
    mv "$PROFILE_DIR" "${PROFILE_DIR}.bak-${TS}"
    echo "已把插件版 profile 改名备份为：${PROFILE_DIR}.bak-${TS}"
    echo "DSH 程序和 ~/.dsh 里其它数据没有动。"
  else
    echo "没有找到 $PROFILE_DIR，无需卸载。"
  fi
  exit 0
fi

[ -f "$ARCHIVE" ] || { echo "错误：目录里找不到 $ARCHIVE，请确认离线包已完整拷贝到本目录。"; exit 1; }

echo "== 1. 校验 profile 包完整性 =="
if [ -f "$SUMS" ] && command -v sha256sum >/dev/null 2>&1; then
  sha256sum -c "$SUMS" || { echo "校验失败：$ARCHIVE 可能拷贝不完整，已停止安装。"; exit 1; }
else
  echo "提示：缺少校验文件或 sha256sum，跳过校验。"
fi

if [ ! -x "$HOME/.local/bin/dsh" ]; then
  echo "提示：还没检测到 ~/.local/bin/dsh。插件版要配合独立 DSH 使用，请先运行 bash install-dsh.sh。"
fi

echo "== 2. 解压预置 profile 到 $PROFILE_DIR =="
mkdir -p "$DSH_HOME_DIR/profiles"
if [ -d "$PROFILE_DIR" ]; then
  mv "$PROFILE_DIR" "${PROFILE_DIR}.bak-${TS}"
  echo "已先备份原有的 web profile 到：${PROFILE_DIR}.bak-${TS}"
fi
tar -xzf "$ARCHIVE" -C "$DSH_HOME_DIR/profiles"

if [ -f "$PROFILE_DIR/node_modules/ds-bot/package.json" ]; then
  echo "OK：ds-bot 插件与依赖已在 profile 里。"
else
  echo "错误：解压后没有找到 ds-bot 插件，压缩包可能不对，请反馈。"; exit 1
fi

echo "== 完成 =="
echo "启动：在终端运行 dsh web（或双击桌面/菜单里的 DSH），终端里会打印访问地址。"
echo "首次使用仍需联网：登录 DeepSeek 账号或配置模型 API Key，然后在 DS Bot 里开始对话。"
echo "卸载：bash install-plugin-profile.sh --uninstall"