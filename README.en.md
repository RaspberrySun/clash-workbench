# Clash Workbench

<img src="Platforms/macOS/ClashFX/Images.xcassets/AppIcon.appiconset/icon_128x128.png" alt="Clash Workbench cat app icon" width="96">

[简体中文](README.md) · English

Clash Workbench is a standalone native macOS proxy client with the Mihomo core built in. The main window and menu bar share system proxy, TUN, and profile controls.

## Independent runtime in v0.1.6 (Build 13)

This branch integrates the engine, menu bar, subscriptions, and profiles into a single application. A fresh install listens locally on port 17890. After an upgrade, the local engine can start when Workbench confirms the previous core has stopped and no network settings need recovery. If prior authorization is stale, enable the system proxy again when needed. The system proxy button can request network preferences access directly from macOS without installing a helper. Workbench can reuse an already approved helper. TUN and tunnel recovery may still require the bundled helper. Quit the old app and replace it in place. Keep ZIP backups to avoid duplicate Spotlight results. Download the branch artifacts from Actions.

### Menu bar icon

The green-eyed Blue Cat is now the default menu bar icon. It dims when the proxy is off. Settings → Appearance lets you choose the classic icon or reset to Blue Cat. Existing custom PNGs and other explicit icon choices are preserved.

### Getting started with ChatGPT and Work

When Workbench recognizes an installed ChatGPT app, Overview offers a proxy launch once the engine is ready. If ChatGPT is already running, opt in to a single relaunch, save your work and press ⌘Q within 60 seconds. You can cancel the wait. Workbench never forces an app to quit. Restore a hidden guide or manually choose another app under App Proxies.

Ordinary Dock launches do not inherit previous proxy arguments. The optional TUN prompt explains system routing and DNS changes. Check VPN routes and internal DNS before enabling it. Prefer a single-app launch with a corporate VPN. Check your profile for DIRECT or REJECT decisions if Work keeps reconnecting. Observed traffic alone cannot confirm a working session.

The optional private network setting in App Proxies mirrors only the exact RFC 1918 blocks already present in the system proxy exceptions when Workbench next generates a TUN configuration. Manual exclusions remain in place. Verify internal DNS and routes separately. Custom TUN configurations are unchanged.

Overview distinguishes Work traffic from ordinary ChatGPT connections using the application bundle and the Work host. Traffic alone does not confirm a successful handshake.

### Launch one app with the proxy

Save your work and quit the target app. In App Proxies, select and launch the application. Workbench passes loopback proxy variables to that new process and a proxy switch to Electron, ChatGPT and Codex. It uses the active mixed or HTTP port. Launch from here each time. This leaves the Dock, system preferences, TUN and existing processes unchanged.

The optional ChatGPT diagnostic sends unauthenticated HTTPS HEAD requests through the proxy to chatgpt.com, ws.chatgpt.com and codex-cloud-environments.chatgpt.com. Check an actual Work session to verify its WebSocket connection.

## Previous release

**Requires macOS 13 or later.** Open ** → About This Mac** and look for **Chip** or **Processor**.

| Mac | Download ZIP |
| --- | --- |
| Apple silicon (M-series) | [arm64](https://github.com/RaspberrySun/clash-workbench/releases/download/v0.1.4-preview/Clash-Workbench-macOS-arm64.zip) |
| Intel | [x86_64](https://github.com/RaspberrySun/clash-workbench/releases/download/v0.1.4-preview/Clash-Workbench-macOS-x86_64.zip) |

[Release notes and SHA-256 checksums](https://github.com/RaspberrySun/clash-workbench/releases/tag/v0.1.4-preview) · [All releases](https://github.com/RaspberrySun/clash-workbench/releases)

1. Unzip the archive and drag **Clash Workbench.app** to **Applications**.
2. Quit previous builds and other clients managing your proxy or TUN. No other client is required.
3. This development build uses only ~/.config/clashwb. Import any additional profiles explicitly.
4. macOS may ask you to authorize the new **Clash Workbench Helper** when using the system proxy or TUN. The new app has its own identifier, background service, and DNS recovery journal. It leaves previous services installed.

On a fresh installation, import a Clash YAML profile or add a subscription in the configuration view.

> This **preview** is ad hoc signed and has yet to be notarized by Apple. macOS may block the first launch. TUN and system proxy authorization need to be verified on the target Mac.

## Screenshots

These examples show the previous preview. The connection badge now displays the proxy engine status.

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

Clash Workbench uses [AGPL-3.0](LICENSE) and builds on [ClashFX 1.1.12](https://github.com/Clash-FX/ClashFX/tree/ff967e52e88421dfa24035b7328f96cf1de30b27). See [upstream](Platforms/README.md) for the source and integration changes.

Public egress lookups use ipwho.is. The map uses data from [Natural Earth](https://www.naturalearthdata.com/about/terms-of-use/). App card trademarks belong to their respective owners.
