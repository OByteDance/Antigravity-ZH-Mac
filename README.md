# Antigravity-ZH-Mac

Antigravity 桌面客户端 macOS 简体中文界面。

只支持 **Antigravity 2.41.2**，macOS 13+，Apple Silicon（M 系列芯片）。

## 原理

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

详细说明见 [INSTALL-MAC.md](INSTALL-MAC.md)，
测试记录见 [TEST-RESULTS.md](TEST-RESULTS.md)。

## 免责声明

非官方工具，与 Google 无关。它会修改客户端安装目录里的文件，不在官方支持范围内，
请自行判断是否使用。Antigravity 是 Google 的产品和商标，界面文案的版权归 Google 所有。
