#!/bin/sh
set -eu
cd "$(dirname "$0")"
app=${1:-"build-output/Clash Workbench Panel.app"}
case "$app" in
    *.app) ;;
    *) echo "Expected a destination ending in .app" >&2; exit 2 ;;
esac
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
temp_dir=$(mktemp -d)
trap 'rm -rf "$temp_dir"' EXIT
iconset="$temp_dir/CatIcon.iconset"
mkdir -p "$iconset"
for size in 16 32 128 256 512; do
    double=$((size * 2))
    sips -z "$size" "$size" Sources/WorkbenchUI/Assets/CatIcon.png --out "$iconset/icon_${size}x${size}.png" >/dev/null
    sips -z "$double" "$double" Sources/WorkbenchUI/Assets/CatIcon.png --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$app/Contents/Resources/CatIcon.icns"
mkdir -p "$app/Contents/Resources/BrandIcons"
cp Sources/WorkbenchUI/Assets/BrandIcons/*.png "$app/Contents/Resources/BrandIcons/"
cp Sources/WorkbenchUI/Assets/WorldLand.json "$app/Contents/Resources/"
set --
for arch in ${WORKBENCH_ARCHS:-$(uname -m)}; do
    case "$arch" in arm64|x86_64) ;; *) echo "Unsupported architecture: $arch" >&2; exit 2 ;; esac
    binary="$temp_dir/ClashMonitor-$arch"
    swiftc -target "$arch-apple-macosx13.0" -D WORKBENCH_STANDALONE -parse-as-library -O \
        Sources/WorkbenchUI/*.swift -o "$binary"
    set -- "$@" "$binary"
done
if [ "$#" -eq 1 ]; then
    cp "$1" "$app/Contents/MacOS/ClashMonitor"
else
    lipo -create "$@" -output "$app/Contents/MacOS/ClashMonitor"
fi
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Clash Workbench Panel</string>
<key>CFBundleIdentifier</key><string>local.clash-monitor.dashboard</string>
<key>CFBundleIconFile</key><string>CatIcon.icns</string>
<key>CFBundleExecutable</key><string>ClashMonitor</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
</dict></plist>
PLIST
codesign --force --sign "${WORKBENCH_SIGN_IDENTITY:--}" "$app"
codesign --verify "$app"
