# Mac 安装脚本测试记录

日期：2026-12-17。测试环境：Linux x86_64 虚拟机，测试对象为官方 Mac 2.41.2
安装包解出的 `Antigravity.app` 的**副本**（`mac-installer/test/Antigravity.app`，
545 MB）。原始解包副本 `../extracted/Antigravity.app` 未被直接修改；
测试前 `cp -a` 复制，测试后恢复原状。用户的真机 `/Applications/Antigravity.app`
全程未碰。

测试时使用的环境变量（仅测试用，真机上不需要）：
`AGY_ALLOW_NON_DARWIN=1 AGY_SKIP_LS_HELP=1 AGY_SKIP_CODESIGN=1 AGY_SKIP_RUNNING_CHECK=1`
（arm64 的 Mac 版 `language_server` 在 x86 Linux 上跑不起来，故跳过 `--help`
检查；签名处理只在 macOS 上有意义，故跳过）。

## 测试 1：安装（干净状态）—— 通过

- 退出码 0。全部预检查通过：版本 2.41.2、`app.asar` 哈希与官方一致、
  `language_server` 里 `i18n/zh-CN.json` 出现 2 次。
- 抽出的界面资源包：565 个文件，`i18n/zh-CN.json` **6,957 条**。
- `main.js` 里 `dRe({enabled:!0,appConfigLocale:` 已翻转，`node --check` 通过；
  `i18n/zh-CN.json` 未改动（英文仍 6,957 条）。
- `app.asar` 解包：816 个文件，逐文件 SHA-256 完整性校验通过；
  `app.asar.unpacked` 内容已复制；解包后共 1,197 个文件。
- `dist/languageServer.js` 已打补丁（`--locale zh-CN --web_bundle_path`，
  带 webui 存在才生效的保护），`node --check` 通过。
- 换入后：`Resources/app` 就位，`app.asar.orig-zh` 备份哈希
  `e1544160…bfe63` 与官方一致，`installed-version.txt` 已写（version=2.41.2）。

## 测试 2：重复安装 —— 正确拒绝

- 已安装状态下重跑：退出码 1，报错退出，客户端未被改动。

## 测试 3：残缺客户端 —— 正确拒绝

- 指向一个只有空 `Resources/` 的假 `.app`：退出码非 0，
  报“缺少 Contents/Info.plist”退出，未创建任何文件。

## 测试 4：卸载 / 恢复 —— 通过（跑过两次）

- 退出码 0。`Resources/app` 已删，`app.asar.orig-zh` 改回 `app.asar`，
  还原后哈希 `e1544160…bfe63`，与官方 2.41.2 字节一致；
  中文资源目录已删，备份文件已不存在。

## 测试中发现并修复的两个 bug

1. **`main.js` 补丁锚点正则失效**：`enabled:` 的值本身含逗号
  （`MQe(T,()=>Y.then(...))`），`[^,]+` 永远匹配不上，锚点计数为 0。
   已改为按位置切（找唯一的 `dRe({enabled:`，再找其后的 `,appConfigLocale:`）。
2. **助手失败时脚本继续往下跑**：第一次测试里 `patch-mainjs` 失败后，
   脚本仍继续解包、换入，装了一个开关没翻转的半成品。
   已给全部 5 处 Python 助手调用加上 `|| fail`，任何一步失败立即退出；
   换入阶段的失败还会自动回滚。

## 未能测试的项目（必须在真机上验证）

1. **启动**：改动后的 `.app` 在 Apple Silicon Mac 上能不能打开，
   Gatekeeper 是否拦截，自签（`xattr -cr` + `codesign --force --deep --sign -`）
   是否够用。这是最大风险。
2. `language_server --help` 在 Mac 二进制上的输出（预期含 `-locale=` 与
   `-web_bundle_path=`；Linux 同版本已验证）。
3. 登录后完整界面是否为中文（不只是 `__APP_CONFIG__.locale`）。
4. 用户真机是 2.41.2（任务说明已确认 `CFBundleShortVersionString` 为 2.41.2，
   且 `~/Downloads` 里两个 dmg 均为 259,027,038 字节，与官方一致）——
   与本测试用的版本一致，无需再升级。
5. 更新后变回英文、重装、卸载后签名是否恢复：逻辑上已覆盖，
   真机行为待验证。

## 2026-12-17 21:44 修复 bug 3：全角括号导致 macOS bash 3.2 报 unbound variable

- 真机报错：`line 299: EXPECTED_VERSION?: unbound variable`，装到“版本符合”那一步就退了，客户端一个文件都没动。
- 原因：脚本里 `ok "版本符合（$EXPECTED_VERSION）"`，变量后面紧跟全角 `）`。macOS 自带 bash 3.2 处理不了这种多字节字符，会把 `）` 的字节算进变量名里，查一个不存在的变量，`set -u` 下直接报错。第 298 行没炸是因为那里的变量都在引号内、后面是 ASCII。
- 修法：把两个脚本里所有“变量后面紧跟非 ASCII 字符”的地方都改成 `${VAR}` 大括号形式（安装脚本 4 处、卸载脚本 3 处），`bash -n` 校验通过。
- 复测（Linux 上对官方 Mac 2.41.2 副本）：安装退出码 0，“版本符合（2.41.2）”正常通过，webui 565 个文件、中文 6,957 条，`main.js` 开关与 `languageServer.js` 补丁均通过，测试副本已恢复原状。
