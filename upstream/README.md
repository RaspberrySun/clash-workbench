# 上游 ClashFX

`clashfx/` 来自 [ClashFX 1.1.12](https://github.com/Clash-FX/ClashFX/tree/ff967e52e88421dfa24035b7328f96cf1de30b27)，保留上游 AGPL-3.0 许可证。上游 CI、发布证书和本地工具设置没有导入。

Workbench 通过 Xcode 本地 Swift Package 依赖把桌面面板静态链接入原生客户端。AppDelegate 提供主窗口并连接上游生命周期。桌面窗口对节点的切换交由原生选择事务处理。保留上游的 Mihomo、TUN 和签名校验实现。Workbench 使用独立的应用及辅助程序标识、授权记录、配置目录和 DNS 恢复记录，并通过本仓库的 GitHub Releases 检查更新。为兼容旧版，首次迁移会读取本地旧配置和偏好设置，启动检查也会识别旧版进程。
