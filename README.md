# Clash Workbench

Clash Workbench 把 ClashFX 的 macOS 菜单栏客户端和原生监控面板打包在一起。菜单栏中的「打开 Workbench 面板」会打开内置面板。面板使用同一个运行中的 Mihomo 控制器。

## 完整应用

需要 macOS 13 或更新版本、完整 Xcode、Go、Python 3 和 Ruby Bundler。首次构建：

```sh
./build-workbench.sh --prepare
```

以后运行 `./build-workbench.sh`。应用包输出到 `build-output/Clash Workbench.app`。上游 Helper 的授权和签名校验保留。要验证 TUN，请使用符合上游要求的签名并按正常流程授权。整合版与官方 ClashFX 共用运行时身份和配置，启动整合版前请先退出官方客户端。整合版通过本仓库更新。

## 单独构建面板

只有 Xcode 命令行工具时也可以构建面板。面板可以连接已经安装、正在运行的 ClashFX。它只连接本机的回环地址。

```sh
./build.sh
open "build-output/Clash Workbench Panel.app"
```

面板支持公网出口地图、实时和分应用流量、节点切换及按应用域名测速。配置页可以预览代理组、节点、订阅规则和自定义分流，也可以导入本地 YAML 或 HTTPS 订阅。

## 来源

上游 [ClashFX 1.1.12](https://github.com/Clash-FX/ClashFX/tree/ff967e52e88421dfa24035b7328f96cf1de30b27) 的源码、测试和改动说明见 [upstream](upstream/README.md)。该目录保留上游 [AGPL-3.0 许可证](upstream/clashfx/LICENSE)。

公网 IP 归属由 ipwho.is 查询，地图底图来自 [Natural Earth](https://www.naturalearthdata.com/about/terms-of-use/)。应用卡片中的服务图标来自相应服务的官方资源，商标归各自所有者。
