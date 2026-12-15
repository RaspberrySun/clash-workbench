#!/bin/sh
set -eu
cd "$(dirname "$0")"

native="$PWD/Platforms/macOS"
output="$PWD/build-output"
arch=${WORKBENCH_ARCH:-}
release_version=${WORKBENCH_RELEASE_VERSION:-v0.1.5-dev.4}
team_id=${WORKBENCH_TEAM_ID:-UNSIGNED-WORKBENCH}
if [ "$team_id" != UNSIGNED-WORKBENCH ] && ! printf '%s' "$team_id" | LC_ALL=C grep -Eq '^[A-Z0-9]{10}$'; then
    echo "WORKBENCH_TEAM_ID must be a 10-character Apple Team ID." >&2
    exit 2
fi
export WORKBENCH_TEAM_ID="$team_id"
case "$arch" in
    '') ;;
    arm64|x86_64)
        if [ "$arch" != "$(uname -m)" ]; then
            echo "Build $arch on a Mac running that architecture." >&2
            exit 2
        fi
        ;;
    *) echo "Unsupported architecture: $arch" >&2; exit 2 ;;
esac
if ! xcodebuild -version >/dev/null 2>&1; then
    echo "完整构建需要 Xcode。只有命令行工具时，可运行 swift build 验证原生组件。" >&2
    exit 1
fi

if [ "${1:-}" = --prepare ]; then
    CLASHFX_NATIVE_CORE="$arch" bash "$native/install_dependency.sh"
elif [ "$#" -ne 0 ]; then
    echo "Usage: $0 [--prepare]" >&2
    exit 2
fi

if [ ! -f "$native/Podfile.lock" ] || [ ! -x "$native/ClashFX/goClash/mihomo_core" ]; then
    echo "请先运行 ./build-workbench.sh --prepare 准备 Workbench 构建依赖。" >&2
    exit 1
fi

mkdir -p "$output"
checks=$(mktemp -d "$output/.state.XXXXXX")
trap 'rm -rf "$checks"' EXIT
swiftc "$native/ClashFX/Macro/Paths.swift" \
    "$native/ClashFX/General/Utils/RuntimeControlLease.swift" \
    "$native/ClashFX/General/Utils/HandoffDiagnostics.swift" \
    Sources/WorkbenchRuntime/WorkbenchRuntime.swift Sources/WorkbenchUI/WorkbenchUpdateChecker.swift Tests/WorkbenchState/main.swift \
    -o "$checks/verify-state"
"$checks/verify-state"
rm -rf "$checks"
trap - EXIT
set --
if [ -n "$arch" ]; then
    set -- "ARCHS=$arch" ONLY_ACTIVE_ARCH=NO
fi
xcodebuild -workspace "$native/ClashFX.xcworkspace" -scheme ClashFX \
    -configuration Release -derivedDataPath "$output/DerivedData" \
    "CODE_SIGN_IDENTITY=${WORKBENCH_SIGN_IDENTITY:--}" ENABLE_HARDENED_RUNTIME="${WORKBENCH_HARDENED_RUNTIME:-NO}" \
    "WORKBENCH_TEAM_ID=$team_id" "WORKBENCH_RELEASE_VERSION=$release_version" "$@" build

product="$output/DerivedData/Build/Products/Release/ClashWorkbench.app"
test -x "$product/Contents/MacOS/ClashWorkbench"
test -s "$product/Contents/Resources/AppIcon.icns"
test ! -d "$product/Contents/Applications/Clash Workbench Panel.app"
test -n "$(find "$product/Contents/Resources" -name WorldLand.json -print -quit)"
if [ -n "$release_version" ]; then
    test "$(/usr/libexec/PlistBuddy -c 'Print :ClashWorkbenchVersion' "$product/Contents/Info.plist")" = "$release_version"
fi
if [ -n "$arch" ]; then
    for executable in Contents/MacOS/ClashWorkbench Contents/Resources/mihomo_core Contents/Library/LaunchServices/io.github.raspberrysun.clashworkbench.Helper; do
        actual=$(lipo -archs "$product/$executable")
        if [ "$actual" != "$arch" ]; then
            echo "Expected $arch for $executable, found $actual." >&2
            exit 1
        fi
    done
    printf 'Verified %s architecture for the app, Mihomo and its privileged helper.\n' "$arch"
fi
python3 scripts/verify-workbench.py "$product"

stage=$(mktemp -d "$output/.workbench.XXXXXX")
destination="$output/Clash Workbench.app"
backup="$stage/previous.app"
cleanup() {
    if [ -d "$backup" ] && [ ! -e "$destination" ]; then
        mv "$backup" "$destination"
    fi
    rm -rf "$stage"
}
trap cleanup EXIT
ditto "$product" "$stage/Clash Workbench.app"
if [ -e "$destination" ]; then mv "$destination" "$backup"; fi
mv "$stage/Clash Workbench.app" "$destination"
printf '%s\n' "$destination"
