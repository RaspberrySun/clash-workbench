# Clash Workbench

<img src="upstream/clashfx/ClashFX/Images.xcassets/AppIcon.appiconset/icon_128x128.png" alt="Clash Workbench cat app icon" width="96">

[简体中文](README.md) · English

Clash Workbench is a native macOS proxy client based on ClashFX. Its main window and menu bar share ClashFX's system proxy, TUN, and configuration controls. The app bundles the Mihomo core.

## Download

**Requires macOS 13 or later.** Open ** → About This Mac** and look for **Chip** or **Processor**.

| Mac | Download ZIP |
| --- | --- |
| Apple silicon (M-series) | [arm64](https://github.com/RaspberrySun/clash-workbench/releases/download/v0.1.3-preview/Clash-Workbench-macOS-arm64.zip) |
| Intel | [x86_64](https://github.com/RaspberrySun/clash-workbench/releases/download/v0.1.3-preview/Clash-Workbench-macOS-x86_64.zip) |

[Release notes and SHA-256 checksums](https://github.com/RaspberrySun/clash-workbench/releases/tag/v0.1.3-preview) · [All releases](https://github.com/RaspberrySun/clash-workbench/releases)

1. Unzip the archive and drag **Clash Workbench.app** to **Applications**.
2. Quit the official ClashFX app from the menu bar if it is running. This lets Workbench take control of the system proxy.
3. On first launch, Workbench copies existing ClashFX profiles, routing rules, subscriptions, and node selections into its own directory at `~/.config/clashwb`. On a fresh installation, import a Clash YAML profile on the configuration page or add a subscription.

Workbench stores subsequent configuration changes in its own directory, while the apps continue to take turns controlling the system proxy. First launch also imports locally available iCloud profile copies. Workbench uses local profiles after that. Absolute file paths in YAML are preserved.

> This **preview** is ad hoc signed and has yet to be notarized by Apple. macOS may block the first launch. TUN and system proxy authorization need to be verified on the target Mac.

## Screenshots

**Network overview**

![Network overview with proxy controls, a public egress map, and a live traffic chart](docs/screenshots/overview.png)

**App proxies**

![App proxy cards showing each route and its active connections](docs/screenshots/app-proxies.png)

The screenshots use sample traffic, nodes, and IP addresses. They show the current Chinese-language interface.

## Features

- Toggle the system proxy and TUN or reload the configuration from the main window, with quick controls in the menu bar.
- Inspect routes, switch nodes, and test latency against the destination domain for each app.
- View live download and upload rates, per-app traffic, active connections, and the public egress map.
- Import, activate, and edit profiles, manage subscriptions, and inspect custom routing rules.
- Switch directly between light, dark, and system appearance.
- Check GitHub Releases at launch and every 12 hours while running. Check manually from the overview or the menu bar’s Help menu. When an update is available, Workbench links to the download for your Mac.

## Build from source

Requires full Xcode, Go, Python 3, and Ruby Bundler.

```sh
./build-workbench.sh --prepare
```

The app is built at `build-output/Clash Workbench.app`. Run `./build-workbench.sh` for subsequent builds. To build only for the current Mac's architecture, run `WORKBENCH_ARCH=$(uname -m) ./build-workbench.sh --prepare`. With only the Xcode Command Line Tools installed, you can use `swift build` to check the SwiftUI module.

## License and credits

Clash Workbench uses [AGPL-3.0](LICENSE) and builds on [ClashFX 1.1.12](https://github.com/Clash-FX/ClashFX/tree/ff967e52e88421dfa24035b7328f96cf1de30b27). See [upstream](upstream/README.md) for the source and integration changes.

Public egress lookups use ipwho.is. The map uses data from [Natural Earth](https://www.naturalearthdata.com/about/terms-of-use/). App card trademarks belong to their respective owners.
