# Antigravity-ZH-Mac

Antigravity 桌面客户端 macOS 简体中文界面。

只支持 **Antigravity 2.41.2**，macOS 13+，Apple Silicon（M 系列芯片）。

## 新人三步

1. 打开 Antigravity，确认是 **2.41.2**，不是就先更新到 2.41.2。
2. 完全退出 Antigravity（托盘进程也要退干净）。
3. 下载本仓库，终端里跑：
   ```bash
   chmod +x install-antigravity-zh-mac.sh
   ./install-antigravity-zh-mac.sh
   ```
   跑完重新打开 Antigravity，就是中文了。

更新后变回英文，重跑第 3 步。不想用了跑 `./uninstall-antigravity-zh-mac.sh` 恢复英文。

官方中文语言包就打包在客户端里（`language_server` 内嵌的界面资源，
`i18n/zh-CN.json` 6,957 条，与英文一一对应），只是被服务端下发的
`enable-i18n` 实验开关关着。本仓库不含任何翻译文件，脚本不下载翻译、
不改语言包本身：

1. 从 `language_server` 里抽出官方界面资源，放到
   `~/Library/Application Support/antigravity-zh/webui`，
   并把抽出来的 `main.js` 里那个开关的 `enabled` 改成开启；
2. 解包 `app.asar`，在 `dist/languageServer.js` 里给本机启动
   `language_server` 的参数加上 `--locale zh-CN --web_bundle_path <上面那个目录>`；
3. 把解包后的目录放进 `Contents/Resources/app`，原 `app.asar`
   备份为 `app.asar.orig-zh`，最后清隔离属性并重新自签。

约 600 条官方中文与英文原文相同，项目名、模型名、代码、终端输出不翻译。
Antigravity 更新后界面会变回英文，更新后重跑安装脚本即可。

Windows 版去原仓库：https://github.com/a3974892-cmd/Antigravity-ZH

## 安装

1. 确认 Antigravity 是 **2.41.2**，不是就先更新到 2.41.2。
2. 完全退出 Antigravity（托盘进程也要退干净）。
3. 终端里：

```bash
chmod +x install-antigravity-zh-mac.sh uninstall-antigravity-zh-mac.sh
./install-antigravity-zh-mac.sh
```

装完打开 Antigravity，界面应为简体中文。如提示“已损坏”，终端里执行：

```bash
xattr -cr /Applications/Antigravity.app
codesign --force --deep --sign - /Applications/Antigravity.app
```

## 卸载 / 恢复英文

```bash
./uninstall-antigravity-zh-mac.sh
```

## 其他版本怎么做

**不要直接改个版本号就跑。**脚本只认 2.41.2，版本不对会直接退出，这是故意的 ——
每个版本的 `app.asar` 哈希、`main.js` 开关写法、`languageServer.js` 启动参数位置
都可能不一样，硬跑会把客户端改坏。

要支持 2.41.1 或其他版本，按下面这 5 步做，做完再放开：

1. **拿那个版本的官方安装包**：去 antigravity.google/download 下对应版本的 `.dmg`，
   装到 Mac 上（或解包出来看），不要用第三方改过的包。
2. **改脚本里的两个常量**（安装和卸载两个脚本都要改）：
   - `EXPECTED_VERSION="2.41.2"` → 改成目标版本，例如 `"2.41.1"`
   - `EXPECTED_ASAR_SHA256="e1544160…bfe63"` → 改成目标版本 `app.asar` 的 SHA-256。
     取哈希的方法（终端里）：
     ```bash
     shasum -a 256 /Applications/Antigravity.app/Contents/Resources/app.asar
     ```
3. **验中文包还在不在**：跑下面两条，都通过才继续 ——
   ```bash
   /Applications/Antigravity.app/Contents/Resources/bin/language_server --help
   # 输出里必须有 -locale= 和 -web_bundle_path=
   strings /Applications/Antigravity.app/Contents/Resources/bin/language_server | grep -c "i18n/zh-CN.json"
   # 必须是 1 次以上；2.41.2 是 2 次
   ```
   注意：2.41.1 的中文包据社区记录是 6,299 条，不是 2.41.2 的 6,957 条，
   脚本里“条数在 6000–7500 之间”的校验能过，但不要直接拿 6,957 当标准。
4. **验两个打补丁的锚点还在不在**：抽出来的 `main.js` 里必须有且仅有 1 处 `dRe({enabled:`，
   `dist/languageServer.js` 里必须有且仅有 1 处 `'--enable_sidecars',` 后面
   跟 `let spawnCmd = exports.LS_BINARY;`。锚点变了就不能直接用，要改补丁代码。
5. **先在副本上跑一遍**：把官方包解出来的 `Antigravity.app` 拷一份，
   用 `ANTIGRAVITY_APP=<副本路径>` 跑安装脚本，确认能装完、能卸载还原，
   再在真机上跑。不要直接拿真机试新版本。

上面 5 步任何一步不通过，就说明这个版本不能直接用这套脚本，别硬改哈希绕过去。

详细说明见 [INSTALL-MAC.md](INSTALL-MAC.md)，核实记录见 `../REPORT.md`，
测试记录见 [TEST-RESULTS.md](TEST-RESULTS.md)。

## 免责声明

非官方工具，与 Google 无关。它会修改客户端安装目录里的文件，不在官方支持范围内，
请自行判断是否使用。Antigravity 是 Google 的产品和商标，界面文案的版权归 Google 所有。
