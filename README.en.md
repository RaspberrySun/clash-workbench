# Clash Workbench

<img src="Platforms/macOS/ClashFX/Images.xcassets/AppIcon.appiconset/icon_128x128.png" alt="Clash Workbench cat app icon" width="96">

[简体中文](README.md) · English

Clash Workbench is a standalone native macOS proxy client with the Mihomo core built in. The main window and menu bar share system proxy, TUN, and profile controls.

## Upgrade or switch clients with a local agent

**The current source is v0.1.6 (Build 17) for macOS 13 or later.** The dashboard pauses live sampling while its window is closed, minimized or fully covered. Proxy services and the menu bar keep running. Sampling resumes when the window becomes visible again.

Choose the default white cat or one of 11 new icons in Settings → Appearance → App Icon. If your previous built-in icon was retired, Workbench falls back to the white cat. Custom images and menu bar icons are unchanged.

Development builds are ad hoc signed and have not been notarized by Apple. The upgrade steps below use [Actions builds from main](https://github.com/RaspberrySun/clash-workbench/actions/workflows/verify-macos.yml?query=branch%3Amain). The installed version depends on the commit on that branch. The historical release below uses older migration logic.

Give this request to an agent that can operate your Mac. Add any specific requirements such as a fixed port or system proxy only.

> Read https://github.com/RaspberrySun/clash-workbench/blob/main/README.en.md and follow the local upgrade procedure to replace my active Clash client with Clash Workbench or upgrade my existing Workbench in place. Check and back up my setup first. Prepare and verify a main build for my Mac. Keep the active profile, ports, selections, rules, internal exceptions, proxy modes and separate corporate VPN. Explain any network interruption before switching. I will approve macOS prompts locally. Test the proxy, intranet and target apps. Restore my previous setup on failure. Keep my old client and keep my profiles, subscription links and logs private. Report the version, test results and backup location.

### 1. Inventory and backup

Work locally as the logged-in user. Identify the running app's full path, version, profile source, ports and owners, proxy groups and selections, system proxies, TUN, DNS and other VPNs. Establish a baseline using approved public and internal services. Keep raw network output and credentials out of chat and source control.

Use a fresh checkout and the Xcode Command Line Tools with Python 3.9 or later.

```sh
work=$(mktemp -d)
git clone --depth 1 --branch main https://github.com/RaspberrySun/clash-workbench.git "$work/repo"
cd "$work/repo"
git rev-parse HEAD
```

Set `OLD_APP` to the absolute path of the active application. When migrating, set `OLD_CONFIG` to its dedicated configuration directory or exported YAML. Download any cloud-only files first. Choose **one** command.

```sh
# In-place Workbench upgrade
bash scripts/backup-upgrade.sh "$OLD_APP"
# Migration from another Clash client
bash scripts/backup-upgrade.sh "$OLD_APP" "$OLD_CONFIG"
```

The [backup tool](scripts/backup-upgrade.sh) saves the old app, existing Workbench files and preferences, the specified profile, network settings and checksums in a private folder under `~/Library/Application Support/Clash Workbench/Backups/`. Preserve external rule files and subscription associations separately. Keychain items and other clients' private databases do not migrate automatically. Record the backup path and require `Backup verified` before switching.

### 2. Prepare the matching application

Keep the old client connected. Use an authenticated GitHub CLI with read access to [download Actions artifacts](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/download-workflow-artifacts).

```sh
python3 scripts/prepare-upgrade.py
```

The [preparation tool](scripts/prepare-upgrade.py) selects the native architecture and matches the checked-out commit to a push on `main`. It requires successful runtime tests and a successful build job for that architecture. It checks GitHub's outer SHA-256 digest, the app version, build, architecture, signature and helper. Save the printed `Staged app` path as `STAGED_APP`. Running apps and networking remain untouched.

- If CI is pending, wait for that commit and retry. Agents with a GitHub connector can instead fetch the original `Clash-Workbench-macOS-<arch>` artifact ZIP from the matching successful job and the independent `sha256:…` digest from GitHub metadata. Run `python3 scripts/prepare-upgrade.py --archive "$OUTER_ZIP" --digest "$GITHUB_DIGEST"`. The outer artifact and the inner app ZIP have different hashes.
- If downloads have expired or are unavailable, use the source build instructions below with full Xcode and run `python3 scripts/verify-workbench.py "build-output/Clash Workbench.app"`. Keep the old client running if validation fails. Avoid installing a historical release by mistake. Skip healthy identical builds and check before downgrading.

### 3. Switch clients

When upgrading from Build 13 or 14, choose **Keep Clash Workbench Open** if restoring network settings fails during quit. Turn off TUN and the system proxy separately in Overview. Verify each change before quitting again. Retry in the old quit dialog can freeze the window. Build 15 retries only unfinished steps.

1. Keep the verified candidate, backup and recovery steps available offline. Explain the brief outage, especially if the agent also needs the proxy. The user handles system prompts. Turn off only the old client's TUN and system proxy, then quit it normally. Keep the corporate VPN active. Resolve outstanding DNS recovery, proxy restoration or port conflicts before proceeding. Do not force-stop the core or delete recovery records.
2. Replace an existing Workbench bundle in its original location. For a migration, keep the previous client and use `~/Applications/Clash Workbench.app` or the user's preferred location. Set `DEST` to the full target app path. For in-place upgrades move the stopped bundle into the backup folder with an `.app.backup` suffix. Use `ditto "$STAGED_APP" "$DEST"` to copy into the vacant path without merging bundles. Run `codesign --verify --deep --strict "$DEST"` and `open "$DEST"`. If macOS blocks the app, let the user verify its origin and follow the system prompts. Keep system protections enabled.
3. Preserve `~/.config/clashwb/`, `.profile_mixin.yaml` and subscriptions on upgrades. When changing clients, use Configuration → Import to add compatible local YAML or an HTTPS subscription, then activate it. Check external rules, file paths, selections and subscription refresh. Do not transfer cores, caches, controller secrets, generated runtime configurations or another client's recovery journals.
4. Fresh installs default to local port `17890`. Keep the actual mixed, HTTP and SOCKS ports, including `7890` if previously configured. Test the local engine and selected node first, then restore the requested proxy modes. System proxy access can be authorized separately. TUN may require an updated bundled helper. If recovery is pending, confirm the old client stopped and settings were restored, then use Retry on Overview and follow the macOS prompts.
5. Verify system bypasses, DIRECT rules, internal DNS and TUN exclusions independently. For a corporate VPN, check its routes and resolver first. Use the private network option in App Proxies when appropriate. Never copy another user's internal domains, DNS or interface names.

### 4. Verify and recover

Set `PORT` to the actual mixed or HTTP port and `TEST_URL` to an approved HTTPS endpoint. For SOCKS-only setups use `socks5h://127.0.0.1:$PORT`. Run the final command only when testing TUN with an approved destination.

```sh
lsof -nP -iTCP:"$PORT" -sTCP:LISTEN
scutil --proxy
curl -q --connect-timeout 5 --max-time 15 --noproxy "" --proxy "http://127.0.0.1:$PORT" -sS -o /dev/null -w '%{http_code}\n' "$TEST_URL"
curl -q --connect-timeout 5 --max-time 15 --noproxy "*" -sS -o /dev/null -w '%{http_code}\n' "$TEST_URL"
```

- Verify the listener, proxy destinations, expected responses and real routing. For a privileged TUN core use `netstat -anv -p tcp` and Workbench Connections if `lsof` has no output. Check internal resolution, `route -n get "$INTERNAL_IP"` and real service entry points against the baseline. With ChatGPT Work, check both the local executor and the cloud connection. HTTP responses alone do not verify a WebSocket handshake.
- On failure, disable the new TUN and system proxy, verify DNS, routes and exceptions, and quit cleanly. Reopen the old client or recover the previous bundle in place from `original-app.zip`. Restore user files selectively, avoiding stale runtime state and journals. Re-enable the previous proxy and repeat baseline tests. Preserve the private backup and report any unresolved recovery issue. After success, clean up temporary copies.

## Usage

### Menu bar icon

The green-eyed Blue Cat is now the default menu bar icon. It dims when the proxy is off. Settings → Appearance lets you choose the classic icon or reset to Blue Cat. Existing custom PNGs and other explicit icon choices are preserved.

### Getting started with ChatGPT and Work

When Workbench recognizes an installed ChatGPT app, Overview offers a proxy launch once the engine is ready. If ChatGPT is already running, opt in to a single relaunch, save your work and press ⌘Q within 60 seconds. You can cancel the wait. Workbench never forces an app to quit. Restore a hidden guide or manually choose another app under App Proxies.

Ordinary Dock launches do not inherit previous proxy arguments. The optional TUN prompt explains system routing and DNS changes. Check VPN routes and internal DNS before enabling it. Prefer a single-app launch with a corporate VPN. Check your profile for DIRECT or REJECT decisions if Work keeps reconnecting. Observed traffic alone cannot confirm a working session.

The optional private network setting in App Proxies mirrors only the exact RFC 1918 blocks already present in the system proxy exceptions when Workbench next generates a TUN configuration. Manual exclusions remain in place. Verify internal DNS and routes separately. Custom TUN configurations are unchanged.

Overview omits the confirmation message for proxied Work traffic. Direct and blocked Work connections still trigger guidance.

### Launch one app with the proxy

Save your work and quit the target app. In App Proxies, select and launch the application. Workbench passes loopback proxy variables to that new process and a proxy switch to Electron, ChatGPT and Codex. It uses the active mixed or HTTP port. Launch from here each time. This leaves the Dock, system preferences, TUN and existing processes unchanged.

The optional ChatGPT diagnostic sends unauthenticated HTTPS HEAD requests through the proxy to chatgpt.com, ws.chatgpt.com and codex-cloud-environments.chatgpt.com. Check an actual Work session to verify its WebSocket connection.

## Historical release · v0.1.4-preview

These links are for the previous preview. Use the instructions above for the current development build.

| Mac | Download ZIP |
| --- | --- |
| Apple silicon (M-series) | [arm64](https://github.com/RaspberrySun/clash-workbench/releases/download/v0.1.4-preview/Clash-Workbench-macOS-arm64.zip) |
| Intel | [x86_64](https://github.com/RaspberrySun/clash-workbench/releases/download/v0.1.4-preview/Clash-Workbench-macOS-x86_64.zip) |

[Release notes and SHA-256 checksums](https://github.com/RaspberrySun/clash-workbench/releases/tag/v0.1.4-preview) · [All releases](https://github.com/RaspberrySun/clash-workbench/releases)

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
