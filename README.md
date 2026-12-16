# Clash Workbench

<img src="Platforms/macOS/ClashFX/Images.xcassets/AppIcon.appiconset/icon_128x128.png" alt="Clash Workbench 猫咪应用图标" width="96">

简体中文 · [English](README.en.md)

Clash Workbench 是一款独立的原生 macOS 代理客户端，内置 Mihomo。主窗口和菜单栏共用同一套系统代理、TUN 和配置管理功能。

## 用本地 Agent 替换或升级

**当前源码为 v0.1.6（Build 17），适用于 macOS 13 及以上。** 主窗口关闭、最小化或被完全遮挡后，仪表盘会暂停实时采样，代理和菜单栏照常运行。重新显示窗口即可恢复采样。

在「设置 → 外观 → 应用图标」可从默认白猫和 11 款新图标中选择。升级时，已移除的内置图标会回退到默认白猫，自定义图片和菜单栏图标不受影响。

开发构建使用临时签名，尚未经过 Apple 公证。以下升级步骤使用 [main 分支的 GitHub Actions](https://github.com/RaspberrySun/clash-workbench/actions/workflows/verify-macos.yml?query=branch%3Amain)，版本以该分支的提交为准。下方的历史 Release 使用旧版迁移逻辑。

把下面这段发给能操作这台 Mac 的本地 Agent。若只想使用系统代理或需要保留指定端口，可以在末尾补充要求。

> 请阅读 <https://github.com/RaspberrySun/clash-workbench/blob/main/README.md>，按其中的本地升级步骤把我正在用的 Clash 客户端替换为 Clash Workbench，已有 Workbench 则原位升级。先检查并备份，再准备和验证匹配本机芯片的 main 构建。沿用当前配置、端口、节点、分流、内网例外和已启用的代理方式，保留公司 VPN。切换前说明断网风险，系统授权由我在本机完成。请实际测试代理、内网及目标应用，失败时恢复原客户端。不要上传配置、订阅地址或日志，不要卸载旧客户端。最后告诉我版本、测试结果和备份位置。

### 1. 确认现状并备份

在用户的 Mac 本地执行。先确定实际运行的应用路径、版本、配置来源、代理端口及占用进程、系统代理、TUN、DNS 和已有 VPN。记录当前选中的代理组和节点，并用用户常用的内外网地址做切换前测试。不要把原始配置、命令输出或带凭据的网址贴到聊天或仓库。

用独立临时目录读取 `main`，避免覆盖用户已有的工作区。以下命令用普通用户身份运行。脚本需要 Python 3.9+ 和 Xcode 命令行工具。

```sh
work=$(mktemp -d)
git clone --depth 1 --branch main https://github.com/RaspberrySun/clash-workbench.git "$work/repo"
cd "$work/repo"
git rev-parse HEAD
```

将 `OLD_APP` 设为**正在使用的旧应用绝对路径**。从其他客户端迁入时，将 `OLD_CONFIG` 设为已确认的配置目录或导出的 YAML 路径。先下载仅存于云端的文件。两条备份命令按情况选一条。

```sh
# 原位升级已有 Workbench
bash scripts/backup-upgrade.sh "$OLD_APP"
# 从其他 Clash 客户端迁入
bash scripts/backup-upgrade.sh "$OLD_APP" "$OLD_CONFIG"
```

[备份脚本](scripts/backup-upgrade.sh)在 `~/Library/Application Support/Clash Workbench/Backups/` 创建私有目录，保存旧应用、已有 Workbench 配置和偏好、指定的旧配置、网络设置及校验值。另行保留旧客户端依赖的外部规则文件、订阅关联和可用的回退方式。钥匙串和其他客户端的私有数据库不会自动迁移。确认脚本输出 `Backup verified` 并记下路径，任何一步失败都先保持原客户端运行。

### 2. 准备匹配的安装包

保持原代理在线。用已有的 GitHub CLI 登录状态运行以下命令。下载 [Actions 构建产物](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/download-workflow-artifacts)需要已登录且有仓库读取权限。

```sh
python3 scripts/prepare-upgrade.py
```

[准备脚本](scripts/prepare-upgrade.py)按本机芯片选取 `arm64` 或 `x86_64`，只接受本次检出提交的 `main` 推送构建。它检查运行时回归测试和对应架构的构建结果、外层 ZIP 的 GitHub SHA-256、应用版本、架构、签名以及内置辅助程序。把输出的 `Staged app` 路径保存为 `STAGED_APP`。脚本不会启动程序、关闭代理或更改网络。

- 构建仍在运行时等待该提交通过后重试。若 Agent 有 GitHub 连接器，也可从该提交的 `Build macOS application` 成功任务下载 `Clash-Workbench-macOS-<架构>` 原始产物，并从 GitHub 元数据读取独立的 `sha256:…`。用 `python3 scripts/prepare-upgrade.py --archive "$OUTER_ZIP" --digest "$GITHUB_DIGEST"` 校验。外层 ZIP 包含另一个应用 ZIP，两层哈希不同。
- 产物已过期或无法下载时，有完整 Xcode 的 Mac 可从本次检出按下文构建，并运行 `python3 scripts/verify-workbench.py "build-output/Clash Workbench.app"`。校验失败或无法取得可信安装包时保留现状，切勿自动降级到历史 Release。
- 若已装同一版本和构建号且运行正常，无需重复替换。发现更高版本时先核对目标，避免降级。

### 3. 切换应用与配置

从 Build 13 或 14 升级时，如果退出提示网络设置恢复失败，请选「保持 Clash Workbench 运行」。先在概览分别关闭 TUN 和系统代理，逐项确认还原后再退出。旧版退出弹窗中的「重试」可能导致窗口失去响应。Build 15 已改为只重试尚未完成的还原步骤。

1. 确认备份、候选应用和回退步骤已在本机，说明可能短暂断网，尤其是 Agent 也依赖当前代理时。让用户自行完成系统授权。只关闭旧代理客户端管理的 TUN 和系统代理，正常退出旧客户端。保留独立的公司 VPN。若恢复失败、端口仍被占用或有未完成的 DNS 恢复，先处理原客户端的恢复提示。不要强杀内核、删除恢复记录或覆盖其他服务的设置。
2. 已有 Workbench 时，在原路径替换整个 `Clash Workbench.app`，避免把两个应用包的内容合并。首次迁入可装到 `~/Applications/Clash Workbench.app` 或用户指定的位置，保留原 Clash 客户端。将 `DEST` 设为目标应用的完整路径。原位更新时先把已退出的旧应用移到备份目录并以 `.app.backup` 结尾。用 `ditto "$STAGED_APP" "$DEST"` 将校验过的应用复制到空的目标路径，执行 `codesign --verify --deep --strict "$DEST"`，再用 `open "$DEST"` 启动。遇到 macOS 拦截请用户核对来源并按系统提示处理，不要关闭系统安全保护。
3. 原位升级保留 `~/.config/clashwb/`、`.profile_mixin.yaml` 及现有订阅。跨客户端迁移时在「配置 → 导入」选择兼容的本地 YAML 或 HTTPS 订阅，再选「启用配置」。核对外部规则、相对路径、节点选择和订阅刷新。不要复制旧内核、缓存、控制密钥、运行时生成的 YAML 或旧客户端的网络恢复记录。
4. 全新安装的本地默认端口是 `17890`。沿用用户实际的混合或 HTTP/SOCKS 端口，原来使用 `7890` 时继续使用 `7890`。先验证本地引擎和选中节点，再按原使用方式开启系统代理或 TUN。普通系统代理可单独申请网络设置权限。TUN 可能需要更新随包辅助程序。若升级后仍提示恢复，请确认旧客户端已退出、网络已还原，再在概览点「重试」并按系统提示授权。
5. 按原有规则分别核对系统代理例外、内核 DIRECT 规则、内网 DNS、TUN 路由排除。与公司 VPN 共存时先验证所需网段和解析，再按需开启「应用代理 → TUN 保留系统代理例外中的私有网段」。不要把别人的域名、DNS 服务器或网卡编号套用到本机。

### 4. 实测与回退

将 `PORT` 设为实际混合或 HTTP 端口，`TEST_URL` 设为用户允许测试的外部 HTTPS 地址。SOCKS 专用端口请把代理地址改为 `socks5h://127.0.0.1:$PORT`。下面最后一条仅在已启用 TUN 并获准测试该地址时执行。

```sh
lsof -nP -iTCP:"$PORT" -sTCP:LISTEN
scutil --proxy
curl -q --connect-timeout 5 --max-time 15 --noproxy "" --proxy "http://127.0.0.1:$PORT" -sS -o /dev/null -w '%{http_code}\n' "$TEST_URL"
curl -q --connect-timeout 5 --max-time 15 --noproxy "*" -sS -o /dev/null -w '%{http_code}\n' "$TEST_URL"
```

- 核对实际监听者和系统代理目标。TUN 内核可能由系统辅助程序持有，普通用户的 `lsof` 未显示时可用 `netstat -anv -p tcp` 和 Workbench「连接」交叉验证。显式代理与不带代理参数的请求需分别核对预期响应和实际出口。
- 对照切换前结果验证内网域名解析、`route -n get "$INTERNAL_IP"` 和业务入口。使用 ChatGPT Work 时，确认执行器和云端连接都成功，检查真实长连接的收发情况。网页返回 HTTP 响应无法证明 WebSocket 已握手。
- 验证失败时先关闭新版 TUN 和系统代理，确认 DNS、路由和例外恢复，再正常退出。跨客户端迁移可重开原客户端。原位升级则从已验证的 `original-app.zip` 解压回原路径。按需从备份还原用户配置文件，避免整包回写旧的运行状态和恢复记录。重启原代理并重复基线测试，若恢复遇阻，保留备份和现场并明确告知用户。成功后也保留私有备份，清理临时安装目录。

## 使用说明

### 菜单栏图标

菜单栏默认显示绿眼蓝猫，关闭代理时图标会变淡。可在「设置 → 外观」选择经典猫脸或其他图案，也可点「恢复默认」切回蓝猫。保留已有的自定义 PNG 和其他图标选择。

### 新用户使用 ChatGPT 与 Work

如果已安装 ChatGPT，代理引擎就绪后请看「概览」的「ChatGPT 与 Work」。系统代理已开启也可能有应用未使用它。

* 使用公司 VPN 时，建议点「通过代理启动 ChatGPT」。如果 ChatGPT 正在运行，可选择「等我退出后用代理重开」，在 60 秒内保存工作并按 ⌘Q 退出。Workbench 只重开一次。可取消等待，不会强制退出应用。
* 从 Dock 正常启动不会继承上一次的启动参数。需要时可选择「从 Dock 使用 TUN…」了解并确认开启 TUN。TUN 影响整机路由和 DNS，先确认内网 VPN 的网段和域名解析不冲突。
* 如果当前连接命中 DIRECT 或 REJECT，请检查配置中的分流规则。看到流量并不代表 Work 已经连通，请在 Work 实际打开会话验证。
* 在「应用代理」中可开启「TUN 保留系统代理例外中的私有网段」。下次开启自动生成的 TUN 时，Workbench 会同时排除系统代理例外中已有的完整私有网段（`10.0.0.0/8`、`172.16.0.0/12`、`192.168.0.0/16`）。这不会自动配置内网 DNS，使用内网 VPN 时仍需验证解析与路由。手工 TUN 排除项继续生效，自定义 TUN 模式仍使用原配置。
* 概览识别到 Work 流量经过代理时，不再显示确认提示。直连和拒绝提醒仍会显示。

概览提示可以隐藏，再从「应用代理」恢复。如果未识别到 ChatGPT，可手动选择应用。Workbench 不会自动开启 TUN、关闭其他应用或修改 Dock。

### 让单个应用使用代理

先保存工作，完全退出需要代理的应用。打开「应用代理」→「选择并启动应用…」，选择目标应用。Workbench 会读取当前内核的混合端口或 HTTP 端口，向这个新进程传入代理环境变量，并为 Electron、ChatGPT 和 Codex 添加代理启动参数。无需切换系统代理或 TUN。不会关闭已有进程，也不会修改原应用或 Dock。后续需要代理时仍从这里启动。

「检测 ChatGPT」只在点击时通过本机代理请求 chatgpt.com、ws.chatgpt.com 和 codex-cloud-environments.chatgpt.com 的 HTTPS 响应头。它不发送账号凭据。要确认 Work 长连接，请实际打开会话，在「连接」里检查应用、域名和出口。

## 历史下载 · v0.1.4-preview

以下链接仅供需要旧版的用户使用。请按上文获取当前开发构建。

| Mac | 下载 ZIP |
| --- | --- |
| Apple 芯片（M 系列） | [arm64](https://github.com/RaspberrySun/clash-workbench/releases/download/v0.1.4-preview/Clash-Workbench-macOS-arm64.zip) |
| Intel 芯片 | [x86_64](https://github.com/RaspberrySun/clash-workbench/releases/download/v0.1.4-preview/Clash-Workbench-macOS-x86_64.zip) |

[发布说明与 SHA-256 校验值](https://github.com/RaspberrySun/clash-workbench/releases/tag/v0.1.4-preview) · [所有版本](https://github.com/RaspberrySun/clash-workbench/releases)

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
