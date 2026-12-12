# Clash Workbench

Clash Workbench 是基于 ClashFX 1.1.12 源码的 macOS 桌面应用。应用启动时打开主窗口，同时在菜单栏提供快捷操作。桌面界面以 SwiftUI 模块编译进同一个 ClashFX 应用，并通过 AppDelegate 调用原有的代理、TUN、订阅和配置生命周期。

## 功能

- 在主窗口开关 TUN 和系统代理，重载配置或打开 ClashFX 设置。
- 选择、启用和编辑本地配置，管理 ClashFX 的订阅及自定义规则。
- 用应用卡片查看当前路由，在原有节点选择事务中切换节点，按应用域名测试延迟。
- 查看实时流量、分应用流量、活动连接及公网出口地图。

## 构建 macOS 应用

需要 macOS 13 或更新版本、完整 Xcode、Go、Python 3 和 Ruby Bundler。首次构建时运行：

```sh
./build-workbench.sh --prepare
```

以后运行 `./build-workbench.sh`。生成的桌面应用在 `build-output/Clash Workbench.app`。GitHub Actions 的构建产物使用临时签名。需要分发和使用特权 Helper 时，按上游要求使用发布签名，并通过正常的 macOS 授权流程验证。

整合版沿用 ClashFX 的配置目录和运行时身份。开始试用整合版前，请退出官方客户端。配置、节点和订阅由使用者在自己的设备上提供。

## 面板开发

只有 Xcode 命令行工具时，可以用 `swift build` 验证 SwiftUI 模块，或用 `./build.sh` 构建一个连接现有 ClashFX 的独立面板用于开发。正式应用使用的是集成到主进程的界面。

## 来源

项目采用 [AGPL-3.0](LICENSE)。上游 [ClashFX 1.1.12](https://github.com/Clash-FX/ClashFX/tree/ff967e52e88421dfa24035b7328f96cf1de30b27) 及改动说明见 [upstream](upstream/README.md)。

公网 IP 归属由 ipwho.is 查询，地图底图来自 [Natural Earth](https://www.naturalearthdata.com/about/terms-of-use/)。应用卡片中的服务图标来自相应服务的官方资源，商标归各自所有者。
