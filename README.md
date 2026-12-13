# Clash Workbench

<img src="upstream/clashfx/ClashFX/Images.xcassets/AppIcon.appiconset/icon_128x128.png" alt="Clash Workbench 猫咪应用图标" width="96">

简体中文 · [English](README.en.md)

Clash Workbench 是基于 ClashFX 源码的原生 macOS 代理客户端。主窗口和菜单栏共用 ClashFX 的代理、TUN 和配置管理，内置 Mihomo 内核。

## 下载

**系统要求** · macOS 13 或更新版本。打开 ** → 关于本机**，查看「芯片」或「处理器」。

| Mac | 下载 ZIP |
| --- | --- |
| Apple 芯片（M 系列） | [arm64](https://github.com/RaspberrySun/clash-workbench/releases/download/v0.1.3-preview/Clash-Workbench-macOS-arm64.zip) |
| Intel 芯片 | [x86_64](https://github.com/RaspberrySun/clash-workbench/releases/download/v0.1.3-preview/Clash-Workbench-macOS-x86_64.zip) |

[发布说明与 SHA-256 校验值](https://github.com/RaspberrySun/clash-workbench/releases/tag/v0.1.3-preview) · [所有版本](https://github.com/RaspberrySun/clash-workbench/releases)

1. 解压对应的 ZIP，将 **Clash Workbench.app** 拖到「应用程序」。
2. 如果原装 ClashFX 正在运行，先从菜单栏退出，让 Workbench 接管本机代理。
3. 首次打开 Workbench 时，应用会把现有 ClashFX 配置、分流规则、订阅和节点选择复制到独立目录 `~/.config/clashwb`。如果是全新安装，可以在「配置」页导入 Clash YAML，或从订阅管理添加订阅。

之后，Workbench 在新目录保存配置，并沿用原有的系统代理互斥保护。首次迁移会带上本机可读的 iCloud 配置副本，Workbench 后续使用本地配置。YAML 中手写的绝对文件路径按原值保留。

> **预览版**使用临时签名，尚未经过 Apple 公证。macOS 可能阻止首次打开。TUN 和系统代理的授权需在目标 Mac 上验证。

## 应用截图

**网络概览**

![网络概览，显示代理开关、出口地图和实时流量图](docs/screenshots/overview.png)

**应用代理**

![应用代理页，按图标卡片展示代理路由和活跃连接](docs/screenshots/app-proxies.png)

截图使用示例流量、节点和 IP。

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

项目采用 [AGPL-3.0](LICENSE)。基于 [ClashFX 1.1.12](https://github.com/Clash-FX/ClashFX/tree/ff967e52e88421dfa24035b7328f96cf1de30b27)，源码与修改说明见 [upstream](upstream/README.md)。

公网出口由 ipwho.is 查询，地图底图来自 [Natural Earth](https://www.naturalearthdata.com/about/terms-of-use/)。应用卡片中的商标归各自权利人所有。
