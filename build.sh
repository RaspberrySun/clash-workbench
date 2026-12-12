#!/bin/sh
set -eu
cd "$(dirname "$0")"
app="Clash Monitor.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
temp_dir=$(mktemp -d)
trap 'rm -rf "$temp_dir"' EXIT
iconset="$temp_dir/CatIcon.iconset"
mkdir -p "$iconset"
for size in 16 32 128 256 512; do
    double=$((size * 2))
    sips -z "$size" "$size" Assets/CatIcon.png --out "$iconset/icon_${size}x${size}.png" >/dev/null
    sips -z "$double" "$double" Assets/CatIcon.png --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$app/Contents/Resources/CatIcon.icns"
mkdir -p "$app/Contents/Resources/BrandIcons"
cp Assets/BrandIcons/*.png "$app/Contents/Resources/BrandIcons/"
cp Assets/WorldLand.json "$app/Contents/Resources/"
swiftc -parse-as-library -O Monitor.swift Profiles.swift EgressMap.swift CustomRules.swift -o "$app/Contents/MacOS/ClashMonitor"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Clash Monitor</string>
<key>CFBundleIdentifier</key><string>local.clash-monitor.dashboard</string>
<key>CFBundleIconFile</key><string>CatIcon.icns</string>
<key>CFBundleExecutable</key><string>ClashMonitor</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
</dict></plist>
PLIST
codesign --force --sign - "$app"
codesign --verify "$app"
