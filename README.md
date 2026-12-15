# Clash Workbench

<img src="Platforms/macOS/ClashFX/Images.xcassets/AppIcon.appiconset/icon_128x128.png" alt="Clash Workbench 猫咪应用图标" width="96">

简体中文 · [English](README.en.md)

Clash Workbench 是一款独立的原生 macOS 代理客户端，内置 Mihomo。主窗口和菜单栏共用同一套系统代理、TUN 和配置管理功能。

## 独立运行开发版

本分支的 v0.1.6 (Build 13) 将内核、配置、订阅与菜单栏集成到同一个 Workbench 应用。全新安装可直接运行普通代理，默认只在本机监听 17890 端口。升级时，确认旧内核已退出且无待恢复的网络设置后，可直接启动内置代理。若旧版授权已失效，请按需重新开启系统代理。点击系统代理时，Workbench 可直接向 macOS 请求网络设置权限，无需安装辅助程序。取消授权会保留原设置。已授权的辅助程序仍可复用。启用 TUN 或恢复未完成的隧道操作时可能需要安装或更新随包组件。

在 Mac 上升级时先退出旧版，再替换原位置的应用。保留压缩包即可回退，避免将多个解压的版本同时留在聚焦搜索中。

从分支构建的 Artifacts 下载对应处理器的安装包。下方链接保留已发布的历史版本。

### 菜单栏图标

菜单栏默认显示绿眼蓝猫，关闭代理时图标会变淡。可在「设置 → 外观」选择经典猫脸或其他图案，也可点「恢复默认」切回蓝猫。保留已有的自定义 PNG 和其他图标选择。

### 新用户使用 ChatGPT 与 Work

如果已安装 ChatGPT，代理引擎就绪后请看「概览」的「ChatGPT 与 Work」。系统代理已开启也可能有应用未使用它。

* 使用公司 VPN 时，建议点「通过代理启动 ChatGPT」。如果 ChatGPT 正在运行，可选择「等我退出后用代理重开」，在 60 秒内保存工作并按 ⌘Q 退出。Workbench 只重开一次。可取消等待，不会强制退出应用。
* 从 Dock 正常启动不会继承上一次的启动参数。需要时可选择「从 Dock 使用 TUN…」了解并确认开启 TUN。TUN 影响整机路由和 DNS，先确认内网 VPN 的网段和域名解析不冲突。
* 如果当前连接命中 DIRECT 或 REJECT，请检查配置中的分流规则。看到流量并不代表 Work 已经连通，请在 Work 实际打开会话验证。
* 在「应用代理」中可开启「TUN 保留系统代理例外中的私有网段」。下次开启自动生成的 TUN 时，Workbench 会同时排除系统代理例外中已有的完整私有网段（`10.0.0.0/8`、`172.16.0.0/12`、`192.168.0.0/16`）。这不会自动配置内网 DNS，使用内网 VPN 时仍需验证解析与路由。手工 TUN 排除项继续生效，自定义 TUN 模式仍使用原配置。
* 概览会单独识别来自 ChatGPT 应用及其内置执行器的 Work 流量。普通网页流量无法证明 Work 已连接。

概览提示可以隐藏，再从「应用代理」恢复。如果未识别到 ChatGPT，可手动选择应用。Workbench 不会自动开启 TUN、关闭其他应用或修改 Dock。

### 让单个应用使用代理

先保存工作，完全退出需要代理的应用。打开「应用代理」→「选择并启动应用…」，选择目标应用。Workbench 会读取当前内核的混合端口或 HTTP 端口，向这个新进程传入代理环境变量，并为 Electron、ChatGPT 和 Codex 添加代理启动参数。无需切换系统代理或 TUN。不会关闭已有进程，也不会修改原应用或 Dock。后续需要代理时仍从这里启动。

「检测 ChatGPT」只在点击时通过本机代理请求 chatgpt.com、ws.chatgpt.com 和 codex-cloud-environments.chatgpt.com 的 HTTPS 响应头。它不发送账号凭据。要确认 Work 长连接，请实际打开会话，在「连接」里检查应用、域名和出口。

## 已发布版本

**系统要求** · macOS 13 或更新版本。打开 ** → 关于本机**，查看「芯片」或「处理器」。

| Mac | 下载 ZIP |
| --- | --- |
| Apple 芯片（M 系列） | [arm64](https://github.com/RaspberrySun/clash-workbench/releases/download/v0.1.4-preview/Clash-Workbench-macOS-arm64.zip) |
| Intel 芯片 | [x86_64](https://github.com/RaspberrySun/clash-workbench/releases/download/v0.1.4-preview/Clash-Workbench-macOS-x86_64.zip) |

[发布说明与 SHA-256 校验值](https://github.com/RaspberrySun/clash-workbench/releases/tag/v0.1.4-preview) · [所有版本](https://github.com/RaspberrySun/clash-workbench/releases)

1. 解压对应的 ZIP，将 **Clash Workbench.app** 拖到「应用程序」。
2. 先退出旧版和其他正在接管系统代理或 TUN 的客户端。运行 Workbench 无需安装其他客户端。
3. 开发版只使用 `~/.config/clashwb`，保留 Workbench 原有配置。在「配置」中导入本地 YAML 或添加订阅。
4. 使用系统代理或 TUN 时，macOS 可能要求授权安装新的 **Clash Workbench Helper**。新版使用独立的应用标识、后台服务和 DNS 恢复记录，不会移除旧版服务。

全新安装时，可在「配置」页导入 Clash YAML，或在订阅管理中添加订阅。

> **预览版**使用临时签名，尚未经过 Apple 公证。macOS 可能阻止首次打开。TUN 和系统代理的授权需在目标 Mac 上验证。

## 应用截图

**网络概览**

![网络概览，显示代理开关、出口地图和实时流量图](docs/screenshots/overview.png)

**应用代理**

![应用代理页，按图标卡片展示代理路由和活跃连接](docs/screenshots/app-proxies.png)

截图来自上一预览版，使用示例流量、节点和 IP。新版状态栏会显示「代理引擎已连接」。

## 功能

- 在主窗口切换系统代理和 TUN，重载配置，也可从菜单栏快捷操作。
- 按应用查看代理路由、切换节点，并用该应用的目标域名测试延迟。
- 查看实时上传和下载、分应用流量、活跃连接及公网出口地图。
- 导入、启用和编辑配置，管理订阅，并查看自定义分流规则。
- 直接切换浅色、深色或跟随系统外观。
- 启动时和运行期间每 12 小时检查 GitHub Releases。概览页下载图标和菜单栏「帮助 → 检查 Workbench 更新」也支持手动检查，更新提示会提供适合本机芯片的下载链接。

## 从源代码构建

需要完整 Xcode、Go、Python 3 和 Ruby Bundler。

```sh
./build-workbench.sh --prepare
```

应用生成在 `build-output/Clash Workbench.app`。之后可运行 `./build-workbench.sh` 重新构建。只构建当前 Mac 的架构时，可使用 `WORKBENCH_ARCH=$(uname -m) ./build-workbench.sh --prepare`。只有 Xcode 命令行工具时，可以用 `swift build` 检查 SwiftUI 模块。

## 许可与来源

项目采用 [AGPL-3.0](LICENSE)。基于 [ClashFX 1.1.12](https://github.com/Clash-FX/ClashFX/tree/ff967e52e88421dfa24035b7328f96cf1de30b27)，源码与修改说明见 [upstream](Platforms/README.md)。

公网出口由 ipwho.is 查询，地图底图来自 [Natural Earth](https://www.naturalearthdata.com/about/terms-of-use/)。应用卡片中的商标归各自权利人所有。
