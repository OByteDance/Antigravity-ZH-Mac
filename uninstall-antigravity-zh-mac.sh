#!/bin/bash
# Antigravity-ZH macOS 卸载脚本
# 把安装脚本做的改动全部还原，恢复官方英文原版。
#
# 还原步骤：
#   1. 删掉 Resources/app（解包打补丁后的目录）；
#   2. 把 app.asar.orig-zh 改回 app.asar，并校验哈希与官方 2.41.2 一致；
#   3. 删掉 ~/Library/Application Support/antigravity-zh/（中文资源与安装记录）。
#   还原后 app.asar 与官方安装包字节一致，签名校验应能重新通过。
#
# 用法（在 Mac 的“终端”里）：
#   cd 到本脚本所在目录，先完全退出 Antigravity，然后：
#       chmod +x uninstall-antigravity-zh-mac.sh
#       ./uninstall-antigravity-zh-mac.sh
#
# 环境变量（一般不用改；仅供测试/自定义安装位置）：
#   ANTIGRAVITY_APP   客户端位置，默认 /Applications/Antigravity.app
#   AGY_WEBUI_ROOT    中文资源根目录，默认 ~/Library/Application Support/antigravity-zh
#   AGY_ALLOW_NON_DARWIN=1  允许在非 macOS 上跑（仅测试用）
#   AGY_SKIP_CODESIGN=1     跳过签名校验输出（仅测试用）
#   AGY_SKIP_RUNNING_CHECK=1 跳过“客户端已退出”检查（仅测试用）

set -uo pipefail

EXPECTED_VERSION="2.41.2"
EXPECTED_ASAR_SHA256="e15441600d9bcd1e4237c83eed0981a77425f7ff1a51335685e08fb82e8bfe63"

APP="${ANTIGRAVITY_APP:-/Applications/Antigravity.app}"
HOME_DIR="${HOME:-/Users/$(whoami)}"
WEBUI_ROOT="${AGY_WEBUI_ROOT:-$HOME_DIR/Library/Application Support/antigravity-zh}"

RES_DIR="$APP/Contents/Resources"
ASAR="$RES_DIR/app.asar"
ASAR_BACKUP="$RES_DIR/app.asar.orig-zh"
APP_DIR="$RES_DIR/app"
INFO_PLIST="$APP/Contents/Info.plist"

info() { printf '[信息] %s\n' "$*"; }
ok()   { printf '[通过] %s\n' "$*"; }
warn() { printf '[注意] %s\n' "$*"; }
fail() { printf '[失败] %s\n' "$*" >&2; exit 1; }

info "Antigravity 简体中文界面（macOS 卸载 / 恢复英文）"
info "客户端：$APP"
echo ""

if [ "$(uname -s)" != "Darwin" ] && [ "${AGY_ALLOW_NON_DARWIN:-0}" != "1" ]; then
    fail "这不是 macOS。只支持在 Mac 上运行。"
fi
[ -d "$APP" ] || fail "没找到 Antigravity：$APP 不存在。"
[ -f "$ASAR_BACKUP" ] || fail "没找到 app.asar.orig-zh 备份，说明没有装过汉化（或备份已被删），无需卸载。"
[ -d "$APP_DIR" ] || fail "Resources/app 目录不存在，当前状态不像是已安装汉化。请不要手动删文件，先检查客户端状态。"
[ -w "$RES_DIR" ] || fail "没有 $RES_DIR 的写入权限。请先执行：sudo chown -R \"$(whoami)\" \"$APP\" ，再重跑本脚本（不要用 sudo 跑本脚本）。"

INSTALLED_VERSION="$(python3 -c "import plistlib; print(plistlib.load(open('$INFO_PLIST','rb')).get('CFBundleShortVersionString',''))" 2>/dev/null || true)"
info "当前客户端版本：${INSTALLED_VERSION:-未知}"
if [ -f "$WEBUI_ROOT/installed-version.txt" ]; then
    RECORDED_VERSION="$(grep '^version=' "$WEBUI_ROOT/installed-version.txt" | cut -d= -f2)"
    info "汉化安装时记录的版本：${RECORDED_VERSION:-未知}"
    if [ -n "$INSTALLED_VERSION" ] && [ -n "$RECORDED_VERSION" ] && [ "$INSTALLED_VERSION" != "$RECORDED_VERSION" ]; then
        fail "备份版本（${RECORDED_VERSION}）与当前客户端版本（${INSTALLED_VERSION}）不一致，绝不能用旧备份覆盖新客户端。请重装官方客户端恢复英文。"
    fi
fi

if [ "${AGY_SKIP_RUNNING_CHECK:-0}" != "1" ]; then
    if command -v pgrep >/dev/null 2>&1 && pgrep -x "Antigravity" >/dev/null 2>&1; then
        fail "Antigravity 还在运行。请完全退出（包括托盘进程）后再重跑。"
    fi
    ok "Antigravity 已退出"
fi

# 备份必须是官方原版才允许恢复（防备备份本身被改过）
BACKUP_SHA="$(python3 -c "import hashlib,sys; h=hashlib.sha256();
f=open(sys.argv[1],'rb')
for c in iter(lambda: f.read(1<<20), b''): h.update(c)
print(h.hexdigest())" "$ASAR_BACKUP")"
if [ "$INSTALLED_VERSION" = "$EXPECTED_VERSION" ] && [ "$BACKUP_SHA" != "$EXPECTED_ASAR_SHA256" ]; then
    fail "备份 app.asar.orig-zh 哈希与官方 2.41.2 不符（${BACKUP_SHA}），备份不可信，拒绝恢复。请重装官方客户端。"
fi
ok "备份校验通过"

info "正在还原……"
rm -rf "$APP_DIR" || fail "删除 Resources/app 失败。"
mv "$ASAR_BACKUP" "$ASAR" || fail "把备份改回 app.asar 失败。"
RESTORED_SHA="$(python3 -c "import hashlib,sys; h=hashlib.sha256();
f=open(sys.argv[1],'rb')
for c in iter(lambda: f.read(1<<20), b''): h.update(c)
print(h.hexdigest())" "$ASAR")"
[ "$RESTORED_SHA" = "$BACKUP_SHA" ] || fail "还原后 app.asar 哈希与备份不一致。"
if [ "$INSTALLED_VERSION" = "$EXPECTED_VERSION" ]; then
    [ "$RESTORED_SHA" = "$EXPECTED_ASAR_SHA256" ] || fail "还原后 app.asar 与官方 2.41.2 不符。"
fi
ok "app.asar 已恢复（哈希与备份一致）"

if [ -d "$WEBUI_ROOT" ]; then
    rm -rf "$WEBUI_ROOT"
    ok "已删除中文资源目录 $WEBUI_ROOT"
fi

if [ "$(uname -s)" = "Darwin" ] && [ "${AGY_SKIP_CODESIGN:-0}" != "1" ] && command -v codesign >/dev/null 2>&1; then
    if codesign --verify --deep "$APP" 2>/dev/null; then
        ok "签名校验通过，客户端已恢复官方状态"
    else
        warn "签名校验未通过 —— 这通常是因为安装时做的自签还在。执行一次可恢复："
        warn "  xattr -cr \"$APP\" && codesign --force --deep --sign - \"$APP\""
        warn "如仍提示已损坏，删除重装官方客户端即可。"
    fi
fi

echo ""
echo "========================================="
echo "  卸载完成，已恢复英文原版"
echo "========================================="
echo "  现在打开 Antigravity，界面应为英文。"
