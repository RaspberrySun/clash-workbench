# Clash Monitor

Clash Monitor 是一个独立的 macOS 桌面面板，通过本机控制器连接正在运行的 ClashFX。

## 功能

- 在首页查看公网出口地图、实时上传和下载，以及按应用归类的活跃连接和流量。
- 用应用图标卡片查看代理组、节点和路由。可手动选择的代理组支持切换节点，并按应用域名测试延迟。
- 预览 ClashFX 配置中的代理组、节点和规则，查看自定义规则与当前运行规则的匹配状态。
- 导入本地 YAML 或 HTTPS 订阅，更新和删除由面板管理的配置。
- 支持跟随系统、浅色和深色外观。

## 本地构建

需要 macOS 13 或更新版本和 Xcode 命令行工具。在项目目录运行：

```sh
./build.sh
open "Clash Monitor.app"
```

构建脚本生成使用本地临时签名的应用包。此仓库发布源码和构建资源，应用包由本地生成。

## 使用

先启动 ClashFX，再打开 Clash Monitor。面板从本机 ClashFX 配置识别控制器，只连接回环地址。ClashFX 已有订阅可继续在 ClashFX 中管理。需要查看公司或其他自定义规则时，打开「配置 → 自定义规则」。

公网 IP 归属由 ipwho.is 查询，地图底图来自 [Natural Earth](https://www.naturalearthdata.com/about/terms-of-use/)。应用卡片中的服务图标来自相应服务的官方资源，商标归其各自所有者。
