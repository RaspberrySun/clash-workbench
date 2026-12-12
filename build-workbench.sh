#!/bin/sh
set -eu
cd "$(dirname "$0")"

upstream="$PWD/upstream/clashfx"
output="$PWD/build-output"
if ! xcodebuild -version >/dev/null 2>&1; then
    echo "完整构建需要 Xcode。只有命令行工具时，可以运行 ./build.sh 构建独立面板。" >&2
    exit 1
fi

if [ "${1:-}" = --prepare ]; then
    bash "$upstream/install_dependency.sh"
elif [ "$#" -ne 0 ]; then
    echo "Usage: $0 [--prepare]" >&2
    exit 2
fi

if [ ! -f "$upstream/Podfile.lock" ] || [ ! -x "$upstream/ClashFX/goClash/mihomo_core" ]; then
    echo "请先运行 ./build-workbench.sh --prepare 准备 ClashFX 构建依赖。" >&2
    exit 1
fi

mkdir -p "$output"
xcodebuild -workspace "$upstream/ClashFX.xcworkspace" -scheme ClashFX \
    -configuration Release -derivedDataPath "$output/DerivedData" \
    "CODE_SIGN_IDENTITY=${WORKBENCH_SIGN_IDENTITY:--}" ENABLE_HARDENED_RUNTIME="${WORKBENCH_HARDENED_RUNTIME:-NO}" build

product="$output/DerivedData/Build/Products/Release/ClashFX.app"
test -x "$product/Contents/MacOS/ClashFX"
test ! -d "$product/Contents/Applications/Clash Workbench Panel.app"
test -n "$(find "$product/Contents/Resources" -name WorldLand.json -print -quit)"
codesign --verify --strict "$product"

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
