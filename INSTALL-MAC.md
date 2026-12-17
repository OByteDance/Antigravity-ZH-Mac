# Antigravity 桌面客户端 macOS 简体中文安装说明

适用：Antigravity 桌面客户端 **2.41.2**，macOS 13+，Apple Silicon（M 系列芯片）。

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
4. **验两个打补丁的锚点还在不在**：按 `mac-adapt-plan.md` 里的写法核对 ——
   抽出来的 `main.js` 里必须有且仅有 1 处 `dRe({enabled:`，
   `dist/languageServer.js` 里必须有且仅有 1 处 `'--enable_sidecars',` 后面
   跟 `let spawnCmd = exports.LS_BINARY;`。锚点变了就不能直接用，要改补丁代码。
5. **先在副本上跑一遍**：把官方包解出来的 `Antigravity.app` 拷一份，
   用 `ANTIGRAVITY_APP=<副本路径>` 跑安装脚本，确认能装完、能卸载还原，
   再在真机上跑。不要直接拿真机试新版本。

上面 5 步任何一步不通过，就说明这个版本不能直接用这套脚本，别硬改哈希绕过去。

## 它做了什么

官方中文语言包其实就打包在客户端里（`language_server` 内嵌的界面资源，
`i18n/zh-CN.json` 6,957 条，与英文一一对应），只是被一个服务端下发的
`enable-i18n` 实验开关关着。安装脚本不下载任何翻译、不改语言包本身：

1. 从 `language_server` 里抽出官方界面资源，放到
   `~/Library/Application Support/antigravity-zh/webui`，
   并把抽出来的 `main.js` 里那个开关的 `enabled` 改成开启；
2. 解包 `app.asar`，在 `dist/languageServer.js` 里给本机启动
   `language_server` 的参数加上 `--locale zh-CN --web_bundle_path <上面那个目录>`；
3. 把解包后的目录放进 `Contents/Resources/app`，原 `app.asar`
   备份为 `app.asar.orig-zh`。

约 600 条官方中文与英文原文相同，项目名、模型名、代码、终端输出不翻译。
Antigravity 更新后界面会变回英文，更新后重跑安装脚本即可。

## 安装前

1. **确认版本**：打开 Antigravity → 关于，确认是 **2.41.2**。
   不是 2.41.2 请先更新到 2.41.2（官方下载页 antigravity.google/download）。
2. **完全退出 Antigravity**：关掉所有窗口，菜单栏/程序坞里的托盘进程也要退。
   没退干净脚本会拒绝运行。
3. 把 `mac-installer` 整个文件夹拷到 Mac 上（两个 `.sh` 和本说明要在同一目录，
   脚本不联网、不下载任何东西）。

## 安装

在 Mac 的“终端”里：

```bash
cd mac-installer
chmod +x install-antigravity-zh-mac.sh uninstall-antigravity-zh-mac.sh
./install-antigravity-zh-mac.sh
```

脚本会先做一串检查（版本、官方原版 `app.asar` 哈希、中文包标记、
`language_server` 的两个启动参数），任何一项不通过就退出，客户端一个文件都不动。
全部改动先在临时目录做好、校验通过，最后一步才换进客户端；换入失败会自动回滚。

如提示 `/Applications` 没有写入权限，先执行：

```bash
sudo chown -R "$(whoami)" /Applications/Antigravity.app
```

再重跑安装脚本。**不要用 `sudo` 跑安装脚本**，否则中文资源会装到 root 用户目录下。

## 装完第一件事：试启动

改 `app.asar` 会破坏客户端原有的代码签名，macOS 的 Gatekeeper 可能拦截。
脚本最后会清隔离属性并重新自签（ad-hoc），但这一步在真机上是第一次验证，
请按顺序试：

1. 直接打开 Antigravity，能进、界面是中文 → 成功。
2. 如系统提示“Antigravity 已损坏，无法打开”，在终端里执行：
   ```bash
   xattr -cr /Applications/Antigravity.app
   codesign --force --deep --sign - /Applications/Antigravity.app
   ```
   再重新打开。
3. 如仍打不开，运行卸载脚本恢复英文（见下），并把报错原样记下来 ——
   这说明自签这条路在你这台机上行不通，不要反复试。

## 卸载 / 恢复英文

```bash
./uninstall-antigravity-zh-mac.sh
```

卸载会删掉 `Resources/app`，把 `app.asar.orig-zh` 改回 `app.asar`，
并校验哈希与官方 2.41.2 一致，删掉中文资源目录。还原后 `app.asar`
与官方安装包字节一致。

## 常见问题

- **重跑安装脚本报错“已存在 app 目录 / 备份”**：说明已经装过。
  先运行卸载脚本，再重装。
- **更新 Antigravity 后变回英文**：正常。更新会换掉整个客户端，
  更新后重跑安装脚本即可（脚本会按新版本重新备份）。**但新版本不一定能直接跑**，
  先看上面“其他版本怎么做”那一节，按 5 步验过再放开，别只改版本号。
- **远程 / SSH 窗口还是英文**：正常，中文开关只加在本机启动路径上。
- **脚本中途报错退出了**：先看报错第一行写的原因。换入前的报错
  不会动客户端；换入中的报错会自动回滚。确认原因后修好再重跑，
  不要手动删 `Resources/` 里的文件。
