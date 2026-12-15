#!/bin/zsh
set -euo pipefail

cd -- "${0:A:h}"
destination="${1:-$PWD/Отправить в Kindle.app}"
signing_identity="${KINDLE_SIGN_IDENTITY:--}"
if [[ -e "$destination" ]]; then
    print -u2 "Уже существует: $destination"
    exit 1
fi

build_dir="$(mktemp -d)"
trap 'rm -rf -- "$build_dir"' EXIT
module_cache="${KINDLE_MODULE_CACHE:-$build_dir}"
KINDLE_MODULE_CACHE="$module_cache" zsh ./test.sh

app="$build_dir/Отправить в Kindle.app"
extension="$app/Contents/PlugIns/KindleFinder.appex"
mkdir -p "$app/Contents/"{MacOS,Resources} "$extension/Contents/MacOS"

cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.sendtokindle</string>
  <key>CFBundleExecutable</key><string>SendToKindle</string>
  <key>CFBundleIconFile</key><string>AppIcon.icns</string>
  <key>CFBundleName</key><string>Отправить в Kindle</string>
  <key>CFBundleDisplayName</key><string>Отправить в Kindle</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.10.0</string>
  <key>CFBundleVersion</key><string>110</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSUIElement</key><true/>
  <key>NSAppleEventsUsageDescription</key>
  <string>Отправка выделенных в Finder файлов на твой адрес Kindle через приложение «Почта».</string>
  <key>CFBundleURLTypes</key>
  <array><dict>
    <key>CFBundleURLName</key><string>local.sendtokindle.settings</string>
    <key>CFBundleURLSchemes</key><array><string>send-to-kindle</string></array>
  </dict></array>
  <key>CFBundleDocumentTypes</key>
  <array><dict>
    <key>CFBundleTypeName</key><string>Запрос отправки в Kindle</string>
    <key>CFBundleTypeRole</key><string>Viewer</string>
    <key>LSHandlerRank</key><string>Owner</string>
    <key>LSItemContentTypes</key><array><string>local.sendtokindle.request</string></array>
  </dict></array>
  <key>UTExportedTypeDeclarations</key>
  <array><dict>
    <key>UTTypeIdentifier</key><string>local.sendtokindle.request</string>
    <key>UTTypeConformsTo</key><array><string>public.data</string></array>
    <key>UTTypeTagSpecification</key><dict>
      <key>public.filename-extension</key><array><string>kindle-request</string></array>
    </dict>
  </dict></array>
</dict></plist>
PLIST

cat > "$extension/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.sendtokindle.finder</string>
  <key>CFBundleExecutable</key><string>KindleFinder</string>
  <key>CFBundleName</key><string>Отправить в Kindle</string>
  <key>CFBundleDisplayName</key><string>Отправить в Kindle</string>
  <key>CFBundlePackageType</key><string>XPC!</string>
  <key>CFBundleShortVersionString</key><string>1.13</string>
  <key>CFBundleVersion</key><string>15</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>NSExtension</key><dict>
    <key>NSExtensionPointIdentifier</key><string>com.apple.FinderSync</string>
    <key>NSExtensionPrincipalClass</key><string>KindleFinderAction</string>
  </dict>
</dict></plist>
PLIST

cat > "$build_dir/finder.entitlements" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>com.apple.security.app-sandbox</key><true/>
  <key>com.apple.security.temporary-exception.files.home-relative-path.read-write</key>
  <array><string>/Library/Caches/local.sendtokindle.requests/</string></array>
  <key>com.apple.security.temporary-exception.files.home-relative-path.read-only</key>
  <array><string>/Library/Application Support/local.sendtokindle/</string></array>
</dict></plist>
PLIST

cat > "$build_dir/mail.entitlements" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>com.apple.security.automation.apple-events</key><true/>
</dict></plist>
PLIST

compile() {
    local architecture="$1"
    local -a flags
    flags=(-target "$architecture-apple-macosx15.0" -module-cache-path "$module_cache/cache-$architecture" -O -whole-module-optimization)
    xcrun swiftc "${flags[@]}" Sources/main.swift Sources/MailAutomation.swift Sources/MailDelivery.swift Sources/SendQueue.swift Sources/AddressMenu.swift Sources/GuideControls.swift Sources/KindleInterface.swift Sources/KindleGlyph.swift Sources/KindleTheme.swift Sources/KindleReaders.swift Sources/AppLanguage.swift Sources/Selection.swift Sources/FinderRequest.swift -o "$build_dir/SendToKindle-$architecture"
    xcrun swiftc "${flags[@]}" -parse-as-library -application-extension -Xlinker -e -Xlinker _NSExtensionMain \
      Sources/FinderAction.swift Sources/KindleGlyph.swift Sources/KindleReaders.swift Sources/AppLanguage.swift Sources/Selection.swift Sources/FinderRequest.swift -o "$build_dir/KindleFinder-$architecture"
}

compile arm64 &
arm_build=$!
compile x86_64 &
intel_build=$!
build_ok=true
wait "$arm_build" || build_ok=false
wait "$intel_build" || build_ok=false
"$build_ok" || exit 1

xcrun lipo -create "$build_dir/"SendToKindle-{arm64,x86_64} -output "$app/Contents/MacOS/SendToKindle"
xcrun lipo -create "$build_dir/"KindleFinder-{arm64,x86_64} -output "$extension/Contents/MacOS/KindleFinder"
osacompile -o "$app/Contents/Resources/Send.scpt" Sources/Send.applescript

iconset="$build_dir/AppIcon.iconset"
mkdir "$iconset"
xcrun swiftc -module-cache-path "$module_cache/icon-cache" -O Sources/RenderAppIcon.swift Sources/KindleGlyph.swift Sources/KindleTheme.swift -o "$build_dir/render-icon"
"$build_dir/render-icon" "$iconset/icon_512x512@2x.png"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$iconset/icon_512x512@2x.png" --out "$iconset/icon_${size}x${size}.png" >/dev/null
    if [[ "$size" != 512 ]]; then
        double_size=$((size * 2))
        sips -z "$double_size" "$double_size" "$iconset/icon_512x512@2x.png" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
    fi
done
iconutil -c icns "$iconset" -o "$app/Contents/Resources/AppIcon.icns"
cp LICENSE "$app/Contents/Resources/LICENSE.txt"
cp Assets/KindleExtension.png "$app/Contents/Resources/"
cp Assets/DonationQR.png "$app/Contents/Resources/DonationQR.png"

signing_flags=(--force --sign "$signing_identity")
if [[ "$signing_identity" != "-" ]]; then
    signing_flags+=(--options runtime --timestamp)
fi
codesign "${signing_flags[@]}" --entitlements "$build_dir/finder.entitlements" "$extension"
codesign "${signing_flags[@]}" --entitlements "$build_dir/mail.entitlements" "$app"
codesign --verify --deep --strict --all-architectures "$app"

ditto "$app" "$destination"
print -r -- "$destination"
