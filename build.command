#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
architecture="$(uname -m)"
cache="${MODULE_CACHE:-$PWD/.cache}"
mkdir -p "$cache" build
flags=(-module-cache-path "$cache" -swift-version 5 -parse-as-library -target "$architecture-apple-macos14.0")
identity="${SIGN_IDENTITY:--}"
group="local"
if [[ "$identity" != "-" ]]; then
    group="${TEAM_ID:?Provide your Apple developer Team ID}.dev.safar.dayframe"
fi
stage=$(mktemp -d "${TMPDIR:-/tmp}/dayframe.XXXXXXXX")
app="$stage/Dayframe.app"
ext="$app/Contents/PlugIns/DayframeWidget.appex"
mkdir -p "$app/Contents/MacOS" "$ext/Contents/MacOS" "$app/Contents/Resources"
bundle() {
  local target="$1" name="$2" identifier="$3" type="$4" extra="$5" rights="$6"
  cat > "$target/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
<key>CFBundleIdentifier</key><string>$identifier</string>
<key>CFBundleExecutable</key><string>$name</string>
<key>CFBundleName</key><string>$name</string>
<key>CFBundleDisplayName</key><string>Dayframe</string>
<key>CFBundlePackageType</key><string>$type</string>
<key>CFBundleShortVersionString</key><string>1.3</string>
<key>CFBundleSupportedPlatforms</key><array><string>MacOSX</string></array>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleVersion</key><string>4</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>DayframeGroup</key><string>$group</string>
$extra
</dict></plist>
PLIST
  local permissions='<key>com.apple.security.app-sandbox</key><true/>'
  if [[ "$group" == local ]]; then
    if [[ "$name" == Dayframe ]]; then
      permissions=""
      rights=""
    else
      permissions+='<key>com.apple.security.temporary-exception.files.home-relative-path.read-only</key><array><string>/Library/Application Support/dev.safar.dayframe/</string></array>'
    fi
  else
    permissions+="<key>com.apple.security.application-groups</key><array><string>$group</string></array>"
  fi
  cat > "build/$name.entitlements" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
$permissions
$rights
</dict></plist>
PLIST
  plutil -lint "$target/Contents/Info.plist" "build/$name.entitlements"
  codesign --force --sign "$identity" --timestamp=none --entitlements "build/$name.entitlements" "$target"
}
swiftc "${flags[@]}" -application-extension -Xlinker -e -Xlinker _NSExtensionMain -Xlinker -u -Xlinker _main Sources/{Library,Widget}.swift -o "$ext/Contents/MacOS/DayframeWidget"
bundle "$ext" DayframeWidget dev.safar.dayframe.widget XPC! '<key>NSExtension</key><dict><key>NSExtensionPointIdentifier</key><string>com.apple.widgetkit-extension</string></dict>' ''

swiftc "${flags[@]}" Sources/{Library,Google,App}.swift -o "$app/Contents/MacOS/Dayframe"
cp Assets/Dayframe-Light.icns "$app/Contents/Resources/Dayframe.icns"
cp Assets/Dayframe-{Dark,Light}.png "$app/Contents/Resources/"
icon_plist=""
if [[ "${COMPILE_ADAPTIVE_ICON:-0}" == "1" ]]; then
  mkdir -p "$stage/icon-catalog"
  # Compile in an Xcode environment that can run Icon Composer.
  xcrun actool Assets/AppIcon.icon --compile "$stage/icon-catalog" --app-icon AppIcon --platform macosx --target-device mac --minimum-deployment-target 14.0 --output-partial-info-plist "$stage/icon-catalog/partial.plist" --errors --warnings --output-format human-readable-text
  cp "$stage/icon-catalog/Assets.car" "$app/Contents/Resources/"
  icon_plist='<key>CFBundleIconName</key><string>AppIcon</string>'
fi
bundle "$app" Dayframe dev.safar.dayframe APPL '<key>CFBundleIconFile</key><string>Dayframe</string>
<key>NSHumanReadableCopyright</key><string>© 2027 Muhammed Safar H</string>
'"$icon_plist"'
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>CFBundleURLTypes</key><array><dict><key>CFBundleURLName</key><string>dev.safar.dayframe</string><key>CFBundleURLSchemes</key><array><string>dayframe</string></array></dict></array>' '<key>com.apple.security.files.user-selected.read-only</key><true/>
<key>com.apple.security.network.client</key><true/>
<key>com.apple.security.network.server</key><true/>'
codesign --verify --deep --strict --verbose=2 "$app"
ditto -c -k --norsrc --keepParent "$app" "$PWD/build/Dayframe-Mac.zip"
echo "Built $PWD/build/Dayframe-Mac.zip"
rm -rf "$stage"
