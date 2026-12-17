#!/bin/bash
# Antigravity-ZH macOS 安装脚本
# 把 Antigravity 桌面客户端（macOS, Apple Silicon）的界面切换成简体中文。
#
# 原理（已在官方 2.41.2 安装包上核实，见 ../REPORT.md）：
#   官方中文语言包不在 app.asar 里，而是内嵌在
#   Contents/Resources/bin/language_server 里的一个 zip 中
#   （i18n/zh-CN.json，6,957 条，与英文一一对应）。
#   脚本做三件事：
#     1. 从 language_server 里抽出官方界面资源，放到
#        ~/Library/Application Support/antigravity-zh/webui，
#        并把抽出来的 main.js 里 enable-i18n 开关的 enabled 改成 true；
#     2. 解包 app.asar，在 dist/languageServer.js 里给本机启动
#        language_server 的参数加上 --locale zh-CN --web_bundle_path <webui>；
#     3. 把解包后的 app 目录放进 Resources/app，并把原 app.asar
#        备份为 app.asar.orig-zh（Electron 在 app.asar 不存在时会加载 app 目录）。
#   语言包文件本身不做任何修改；Antigravity.exe / language_server 本体不改。
#
# 适用范围：Antigravity 桌面客户端 2.41.2，macOS 13+，Apple Silicon。
#   其它版本请勿运行 —— 脚本会在版本不符时直接退出，什么都不改。
#
# 安全设计：
#   - 所有检查先行，任何一项不通过就退出，客户端一个文件都不动；
#   - 全部改动先在临时目录里做好、校验通过，最后一步才换进客户端；
#   - 换入失败会自动回滚（删掉新 app 目录、恢复旧状态）；
#   - 备份始终与当前客户端版本一致。
#
# 用法（在 Mac 的“终端”里）：
#   cd 到本脚本所在目录，先完全退出 Antigravity，然后：
#       chmod +x install-antigravity-zh-mac.sh
#       ./install-antigravity-zh-mac.sh
#   如提示 /Applications 没有写入权限，先执行：
#       sudo chown -R "$(whoami)" /Applications/Antigravity.app
#   再重跑本脚本（不要用 sudo 跑本脚本，否则中文资源会装到 root 用户目录下）。
#
# 环境变量（一般不用改；仅供测试/自定义安装位置）：
#   ANTIGRAVITY_APP   客户端位置，默认 /Applications/Antigravity.app
#   AGY_WEBUI_ROOT    中文资源根目录，默认 ~/Library/Application Support/antigravity-zh
#   AGY_ALLOW_NON_DARWIN=1  允许在非 macOS 上跑（仅测试用）
#   AGY_SKIP_LS_HELP=1      跳过 language_server --help 检查（仅测试用，
#                           arm64 的 Mac 二进制在 x86 Linux 上跑不起来）
#   AGY_SKIP_CODESIGN=1     跳过签名处理（仅测试用）
#   AGY_SKIP_RUNNING_CHECK=1 跳过“客户端已退出”检查（仅测试用）

set -uo pipefail

EXPECTED_VERSION="2.41.2"
EXPECTED_ASAR_SHA256="e15441600d9bcd1e4237c83eed0981a77425f7ff1a51335685e08fb82e8bfe63"

APP="${ANTIGRAVITY_APP:-/Applications/Antigravity.app}"
HOME_DIR="${HOME:-/Users/$(whoami)}"
WEBUI_ROOT="${AGY_WEBUI_ROOT:-$HOME_DIR/Library/Application Support/antigravity-zh}"
WEBUI_DIR="$WEBUI_ROOT/webui"

RES_DIR="$APP/Contents/Resources"
ASAR="$RES_DIR/app.asar"
ASAR_BACKUP="$RES_DIR/app.asar.orig-zh"
APP_DIR="$RES_DIR/app"
LS_BIN="$RES_DIR/bin/language_server"
UNPACKED_DIR="$RES_DIR/app.asar.unpacked"
INFO_PLIST="$APP/Contents/Info.plist"

STAGE="$(mktemp -d /tmp/antigravity-zh.XXXXXX)"
WEBUI_STAGE="$STAGE/webui"
APP_STAGE="$STAGE/app"
HELPER="$STAGE/agy.py"
SWAP_STARTED=0
SWAPPED_APP_DIR=0
SWAPPED_ASAR=0
SWAPPED_WEBUI=0
OLD_WEBUI_BACKUP=""

info()  { printf '[信息] %s\n' "$*"; }
ok()    { printf '[通过] %s\n' "$*"; }
warn()  { printf '[注意] %s\n' "$*"; }
fail()  { printf '[失败] %s\n' "$*" >&2; exit 1; }

cleanup() {
    rm -rf "$STAGE"
}
rollback() {
    # 只在换入阶段出问题时调用：把客户端恢复到运行前的状态。
    warn "正在回滚换入步骤……"
    if [ "$SWAPPED_WEBUI" = 1 ]; then
        rm -rf "$WEBUI_DIR"
        if [ -n "$OLD_WEBUI_BACKUP" ] && [ -d "$OLD_WEBUI_BACKUP" ]; then
            mv "$OLD_WEBUI_BACKUP" "$WEBUI_DIR"
        fi
    fi
    if [ "$SWAPPED_ASAR" = 1 ] && [ -f "$ASAR_BACKUP" ]; then
        mv -f "$ASAR_BACKUP" "$ASAR"
    fi
    if [ "$SWAPPED_APP_DIR" = 1 ]; then
        rm -rf "$APP_DIR"
    fi
    warn "已回滚，客户端恢复到运行前状态。"
}
trap 'rc=$?; if [ $rc -ne 0 ]; then [ "$SWAP_STARTED" = 1 ] && rollback; fi; cleanup; exit $rc' EXIT

# ---------------------------------------------------------------------------
# Python 助手：抽 webui、打补丁、解包 asar（带完整性校验）
# ---------------------------------------------------------------------------
cat > "$HELPER" <<'PYEOF'
import hashlib, io, json, os, re, struct, sys, zipfile

def die(msg):
    print("[失败] " + msg, file=sys.stderr)
    sys.exit(1)

def check_marker(ls_path):
    data = open(ls_path, "rb").read()
    n = data.count(b"i18n/zh-CN.json")
    print("language_server 里 i18n/zh-CN.json 出现次数：%d" % n)
    if n < 1:
        die("这个版本的 language_server 里没有自带简体中文语言包")
    return n

def extract_webui(ls_path, out_dir):
    data = open(ls_path, "rb").read()
    marker = data.find(b"i18n/zh-CN.json")
    if marker < 0:
        die("在 language_server 里找不到 i18n/zh-CN.json 标记")
    # 从标记往前最多 20MB 找 zip 中央目录结束记录 EOCD (PK\x05\x06)
    eocd = b"PK\x05\x06"
    search_from = max(0, marker - 20 * 1024 * 1024)
    zip_start = -1
    pos = search_from
    while True:
        p = data.find(eocd, pos)
        if p < 0:
            break
        if p + 22 > len(data):
            break
        cd_size, cd_off, entries = struct.unpack_from("<IIH", data, p + 12)[0], struct.unpack_from("<I", data, p + 16)[0], struct.unpack_from("<H", data, p + 10)[0]
        if entries > 0 and 0 < cd_size < 200 * 1024 * 1024:
            start = p - cd_size - cd_off
            if 0 <= start < marker and data[start:start + 4] == b"PK\x03\x04":
                zip_start = start
                zip_end = p + 22
                break
        pos = p + 4
    if zip_start < 0:
        die("没能定位 language_server 里内嵌的界面资源包")
    zf = zipfile.ZipFile(io.BytesIO(data[zip_start:zip_end]))
    names = zf.namelist()
    print("内嵌界面资源包：%d 个文件" % len(names))
    zf.extractall(out_dir)
    for need in ("index.html", "main.js", "i18n/zh-CN.json"):
        if not os.path.isfile(os.path.join(out_dir, need)):
            die("抽取结果不完整，缺少 %s" % need)
    with open(os.path.join(out_dir, "i18n", "zh-CN.json"), encoding="utf-8") as f:
        zh = json.load(f)
    n = len(zh)
    print("i18n/zh-CN.json 条目数：%d" % n)
    if not (6000 <= n <= 7500):
        die("中文语言包条目数异常（%d），不是预期的官方包" % n)
    return n

def patch_mainjs(webui_dir):
    p = os.path.join(webui_dir, "main.js")
    t = open(p, encoding="utf-8").read()
    # 锚点：dRe({enabled:<实验开关表达式>, appConfigLocale:...})，全包唯一。
    # 注意：enabled 的值本身含有逗号（MQe(T,()=>...)），不能用 [^,]+ 匹配，
    # 必须按位置切：找到唯一的 dRe({enabled:，再找其后的 ,appConfigLocale:
    needle = "dRe({enabled:"
    if t.count(needle) != 1:
        die("main.js 里语言开关锚点出现 %d 次（预期 1 次），结构变了，已停止" % t.count(needle))
    i = t.find(needle)
    j = t.find(",appConfigLocale:", i)
    if j < 0:
        die("main.js 里找不到 appConfigLocale 锚点，结构变了，已停止")
    t2 = t[:i + len(needle)] + "!0" + t[j:]
    if "dRe({enabled:!0,appConfigLocale:" not in t2:
        die("main.js 开关修改后校验失败")
    open(p, "w", encoding="utf-8").write(t2)
    print("main.js：enable-i18n 开关已改为开启")

def unpack_asar(asar_path, out_dir):
    data = open(asar_path, "rb").read()
    if len(data) < 16:
        die("app.asar 文件太小，不是有效的 asar 包")
    header_size = struct.unpack_from("<I", data, 12)[0]
    header = json.loads(data[16:16 + header_size])
    base = 16 + header_size + 2
    count = [0]
    def walk(node, rel):
        for name, entry in node.get("files", {}).items():
            target = os.path.join(out_dir, rel, name)
            if "files" in entry:
                os.makedirs(target, exist_ok=True)
                walk(entry, os.path.join(rel, name))
                continue
            if entry.get("unpacked"):
                # 不在 asar 数据区，存在 app.asar.unpacked/ 里，跳过（由脚本另行复制）
                continue
            off = base + int(entry["offset"])
            size = int(entry["size"])
            blob = data[off:off + size]
            if len(blob) != size:
                die("解包 %s 时越界" % os.path.join(rel, name))
            # 完整性校验：按 blockSize 分块核对 SHA-256
            integ = entry.get("integrity") or {}
            blocks = integ.get("blocks") or []
            bs = int(integ.get("blockSize") or 4194304)
            if blocks:
                for i, want in enumerate(blocks):
                    chunk = blob[i * bs:(i + 1) * bs]
                    if hashlib.sha256(chunk).hexdigest() != want:
                        die("解包 %s 时完整性校验失败（块 %d）" % (os.path.join(rel, name), i))
            os.makedirs(os.path.dirname(target), exist_ok=True)
            with open(target, "wb") as f:
                f.write(blob)
            os.chmod(target, 0o644)
            count[0] += 1
    os.makedirs(out_dir, exist_ok=True)
    walk(header, "")
    print("app.asar 解包完成：%d 个文件（unpacked 文件另行复制）" % count[0])
    for need in ("package.json", "dist/main.js", "dist/languageServer.js", "dist/lsDefaults.js"):
        if not os.path.isfile(os.path.join(out_dir, need)):
            die("解包结果缺少 %s" % need)
    return count[0]

def patch_lsjs(lsjs_path):
    t = open(lsjs_path, encoding="utf-8").read()
    if "--locale" in t and "zh-CN" in t:
        die("dist/languageServer.js 里已经有中文补丁，请先卸载再重装")
    anchor = "            '--enable_sidecars',\n        ];"
    if t.count(anchor) != 1:
        die("dist/languageServer.js 里启动参数锚点出现 %d 次（预期 1 次），结构变了，已停止" % t.count(anchor))
    if "let spawnCmd = exports.LS_BINARY;" not in t:
        die("dist/languageServer.js 里找不到 spawn 锚点，结构变了，已停止")
    patch = anchor + """
        // Antigravity-ZH (macOS): 使用官方内嵌的简体中文界面资源。
        // 只有抽出来的 webui 存在时才生效，否则保持英文启动，绝不影响启动。
        try {
            const __agyZhWebUiDir = require("os").homedir() + "/Library/Application Support/antigravity-zh/webui";
            if (fs.existsSync(__agyZhWebUiDir + "/index.html")) {
                args.push("--locale", "zh-CN", "--web_bundle_path", __agyZhWebUiDir);
            }
        }
        catch (__agyZhErr) { /* 中文包不可用时保持英文 */ }"""
    t2 = t.replace(anchor, patch, 1)
    open(lsjs_path, "w", encoding="utf-8").write(t2)
    if "--locale" not in t2 or "--web_bundle_path" not in t2:
        die("dist/languageServer.js 补丁写入后校验失败")
    print("dist/languageServer.js：已加上 --locale zh-CN --web_bundle_path")

def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()

if __name__ == "__main__":
    cmd = sys.argv[1]
    if cmd == "check-marker":
        check_marker(sys.argv[2])
    elif cmd == "extract-webui":
        extract_webui(sys.argv[2], sys.argv[3])
    elif cmd == "patch-mainjs":
        patch_mainjs(sys.argv[2])
    elif cmd == "unpack-asar":
        unpack_asar(sys.argv[2], sys.argv[3])
    elif cmd == "patch-lsjs":
        patch_lsjs(sys.argv[2])
    elif cmd == "sha256":
        print(sha256_file(sys.argv[2]))
    else:
        die("未知命令：%s" % cmd)
PYEOF

# ---------------------------------------------------------------------------
# 0. 预检查：任何一项不通过就退出，客户端一个文件都不动
# ---------------------------------------------------------------------------
info "Antigravity 简体中文界面（macOS 安装）"
info "客户端：$APP"
info "中文资源目录：$WEBUI_DIR"
echo ""

if [ "$(uname -s)" != "Darwin" ] && [ "${AGY_ALLOW_NON_DARWIN:-0}" != "1" ]; then
    fail "这不是 macOS。只支持在 Mac 上运行。"
fi
command -v python3 >/dev/null 2>&1 || fail "找不到 python3，请先安装 Python 3。"
[ -d "$APP" ] || fail "没找到 Antigravity：$APP 不存在。请确认已安装桌面客户端（不是浏览器版）。"
[ -f "$INFO_PLIST" ] || fail "安装目录不完整：缺少 Contents/Info.plist。"
[ -f "$ASAR" ] || fail "安装目录里没有 Contents/Resources/app.asar，无法继续。"
[ -f "$LS_BIN" ] || fail "安装目录不完整：缺少 Contents/Resources/bin/language_server。"
[ -d "$APP_DIR" ] && fail "Resources/app 目录已存在（可能已装过汉化）。请先运行卸载脚本恢复英文，再重装。"
[ -f "$ASAR_BACKUP" ] && fail "已存在 app.asar.orig-zh 备份（可能已装过汉化）。请先运行卸载脚本恢复英文，再重装。"
[ -w "$RES_DIR" ] || fail "没有 $RES_DIR 的写入权限。请先执行：sudo chown -R \"$(whoami)\" \"$APP\" ，再重跑本脚本（不要用 sudo 跑本脚本）。"
ok "客户端目录与文件齐全"

# 版本检查：只支持 2.41.2
INSTALLED_VERSION="$(python3 -c "import plistlib,sys; print(plistlib.load(open('$INFO_PLIST','rb')).get('CFBundleShortVersionString',''))" 2>/dev/null || true)"
[ -n "$INSTALLED_VERSION" ] || fail "读不到客户端版本号（Info.plist）。"
info "当前客户端版本：$INSTALLED_VERSION"
[ "$INSTALLED_VERSION" = "$EXPECTED_VERSION" ] || fail "本脚本只支持 ${EXPECTED_VERSION}，当前是 ${INSTALLED_VERSION}。请先把 Antigravity 升到 $EXPECTED_VERSION 再重跑。"
ok "版本符合（${EXPECTED_VERSION}）"

# 客户端必须完全退出（托盘后台进程也算）
if [ "${AGY_SKIP_RUNNING_CHECK:-0}" != "1" ]; then
    if command -v pgrep >/dev/null 2>&1 && pgrep -x "Antigravity" >/dev/null 2>&1; then
        fail "Antigravity 还在运行。请完全退出（包括右上角菜单栏/程序坞里的托盘进程）后再重跑。"
    fi
    ok "Antigravity 已退出"
fi

# 原 app.asar 必须是官方原版（防备之前被别的汉化改过）
ASAR_SHA="$(python3 "$HELPER" sha256 "$ASAR")"
[ "$ASAR_SHA" = "$EXPECTED_ASAR_SHA256" ] || fail "app.asar 哈希与官方 2.41.2 不符（${ASAR_SHA}），可能已被别的工具改过。请重装官方客户端后再跑。"
ok "app.asar 是官方原版"

# language_server 必须带中文包、支持两个启动参数
python3 "$HELPER" check-marker "$LS_BIN" || fail "language_server 中文包检查失败。"
if [ "${AGY_SKIP_LS_HELP:-0}" != "1" ]; then
    LS_HELP="$("$LS_BIN" --help 2>&1 || true)"
    echo "$LS_HELP" | grep -q -- "-locale=" || fail "language_server --help 里没有 -locale= 参数，这个版本不支持。"
    echo "$LS_HELP" | grep -q -- "-web_bundle_path=" || fail "language_server --help 里没有 -web_bundle_path= 参数，这个版本不支持。"
    ok "language_server 支持 --locale / --web_bundle_path"
else
    warn "已跳过 language_server --help 检查（测试模式），以中文包标记为准"
fi

# ---------------------------------------------------------------------------
# 1. 从 language_server 里抽出官方界面资源（先放临时目录）
# ---------------------------------------------------------------------------
info "正在从 language_server 抽出官方界面资源……"
python3 "$HELPER" extract-webui "$LS_BIN" "$WEBUI_STAGE" || fail "抽取官方界面资源失败。"
python3 "$HELPER" patch-mainjs "$WEBUI_STAGE" || fail "main.js 语言开关修改失败。"
if command -v node >/dev/null 2>&1; then
    node --check "$WEBUI_STAGE/main.js" || fail "抽出来的 main.js 语法检查失败。"
    ok "main.js 语法检查通过"
else
    warn "没找到 node，跳过 main.js 的 node --check（已做锚点校验）"
fi

# ---------------------------------------------------------------------------
# 2. 解包 app.asar，打 languageServer.js 补丁（先放临时目录）
# ---------------------------------------------------------------------------
info "正在解包 app.asar……"
python3 "$HELPER" unpack-asar "$ASAR" "$APP_STAGE" || fail "解包 app.asar 失败。"
if [ -d "$UNPACKED_DIR" ]; then
    # unpacked: true 的文件不在 asar 数据区，在 app.asar.unpacked/ 里
    cp -a "$UNPACKED_DIR/." "$APP_STAGE/" || fail "复制 app.asar.unpacked 失败。"
    ok "已复制 app.asar.unpacked 内容"
fi
python3 "$HELPER" patch-lsjs "$APP_STAGE/dist/languageServer.js" || fail "languageServer.js 补丁失败。"
if command -v node >/dev/null 2>&1; then
    node --check "$APP_STAGE/dist/languageServer.js" || fail "打补丁后的 languageServer.js 语法检查失败。"
    ok "languageServer.js 语法检查通过"
else
    warn "没找到 node，跳过 languageServer.js 的 node --check（已做锚点校验）"
fi

# ---------------------------------------------------------------------------
# 3. 换入：先放 app 目录，再备份 app.asar，最后放 webui
#    （从这里开始，失败会自动回滚）
# ---------------------------------------------------------------------------
SWAP_STARTED=1
info "正在把改动换进客户端……"
mv "$APP_STAGE" "$APP_DIR" || fail "把解包后的 app 目录移入客户端失败。"
SWAPPED_APP_DIR=1
mv "$ASAR" "$ASAR_BACKUP" || fail "备份 app.asar 失败。"
SWAPPED_ASAR=1
BACKUP_SHA="$(python3 "$HELPER" sha256 "$ASAR_BACKUP")"
[ "$BACKUP_SHA" = "$EXPECTED_ASAR_SHA256" ] || fail "备份后的 app.asar.orig-zh 哈希不对，已回滚。"
mkdir -p "$WEBUI_ROOT"
if [ -d "$WEBUI_DIR" ]; then
    OLD_WEBUI_BACKUP="$STAGE/webui.old"
    mv "$WEBUI_DIR" "$OLD_WEBUI_BACKUP"
fi
mv "$WEBUI_STAGE" "$WEBUI_DIR" || fail "把中文界面资源移入 $WEBUI_DIR 失败。"
SWAPPED_WEBUI=1
{
    echo "version=$INSTALLED_VERSION"
    echo "installed=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "app_asar_sha256=$BACKUP_SHA"
} > "$WEBUI_ROOT/installed-version.txt"
ok "改动已换入，备份已就位"

# ---------------------------------------------------------------------------
# 4. 签名处理：改 app.asar 会破坏原签名，Gatekeeper 可能拦截
# ---------------------------------------------------------------------------
if [ "$(uname -s)" = "Darwin" ] && [ "${AGY_SKIP_CODESIGN:-0}" != "1" ]; then
    info "正在处理代码签名（改动会破坏原签名）……"
    if command -v codesign >/dev/null 2>&1; then
        if codesign --verify --deep "$APP" 2>/dev/null; then
            ok "签名仍有效（意外情况）"
        else
            warn "原签名已失效（预期内，改 app.asar 必然如此），正在清除隔离属性并重新自签……"
            xattr -cr "$APP" 2>/dev/null || warn "xattr -cr 失败，稍后手动执行"
            if codesign --force --deep --sign - "$APP" 2>/dev/null; then
                ok "已重新自签（ad-hoc）"
            else
                warn "重新自签失败！先别急，打开 Antigravity 试试；如系统报“已损坏”，按下面的手动步骤处理。"
            fi
        fi
        if codesign --verify --deep "$APP" 2>/dev/null; then
            ok "签名校验通过"
        else
            warn "签名校验仍未通过 —— 打开应用时如被拦截，见下面的手动处理步骤。"
        fi
    else
        warn "没找到 codesign，跳过签名处理。如启动被拦截，见下面的手动步骤。"
    fi
else
    warn "已跳过签名处理（非 macOS / 测试模式）。在真机上这是关键一步，见说明。"
fi

SWAP_STARTED=0
echo ""
echo "========================================="
echo "  安装完成"
echo "========================================="
echo "  现在打开 Antigravity，界面应为简体中文。"
echo ""
echo "  如 macOS 提示“Antigravity 已损坏，无法打开”，在终端里依次执行："
echo "      xattr -cr /Applications/Antigravity.app"
echo "      codesign --force --deep --sign - /Applications/Antigravity.app"
echo "  再重新打开。如仍打不开，运行卸载脚本恢复英文："
echo "      ./uninstall-antigravity-zh-mac.sh"
echo ""
echo "  注意：Antigravity 更新后界面会变回英文，更新后重跑本脚本即可。"
echo "  约 600 条官方中文与英文原文相同，项目名、模型名、代码、终端输出不翻译。"
