# 上游 ClashFX

`clashfx/` 来自 [ClashFX 1.1.12](https://github.com/Clash-FX/ClashFX/tree/ff967e52e88421dfa24035b7328f96cf1de30b27)，保留上游 AGPL-3.0 许可证。上游 CI、发布证书和本地工具设置没有导入。

Workbench 通过 Xcode 本地 Swift Package 依赖把桌面面板静态链接入原生客户端。AppDelegate 提供主窗口并连接上游生命周期。桌面窗口对节点的切换交由原生选择事务处理。代理内核、TUN、Helper 身份及签名校验由上游实现。整合版停用了上游的应用更新渠道。
