#!/bin/zsh
set -euo pipefail

cd -- "${0:A:h}"
destination="${1:-$PWD/Drop2Read.app}"
signing_identity="${KINDLE_SIGN_IDENTITY:--}"
if [[ -e "$destination" ]]; then
    print -u2 "Уже существует: $destination"
    exit 1
fi

build_dir="$(mktemp -d)"
trap 'rm -rf -- "$build_dir"' EXIT
module_cache="${KINDLE_MODULE_CACHE:-$build_dir}"
KINDLE_MODULE_CACHE="$module_cache" zsh ./test.sh

app="$build_dir/Drop2Read.app"
extension="$app/Contents/PlugIns/KindleFinder.appex"
mkdir -p "$app/Contents/"{MacOS,Resources} "$extension/Contents/MacOS"

cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.sendtokindle</string>
  <key>CFBundleExecutable</key><string>Drop2Read</string>
  <key>CFBundleIconFile</key><string>AppIcon.icns</string>
  <key>CFBundleName</key><string>Drop2Read</string>
  <key>CFBundleDisplayName</key><string>Drop2Read</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.14.0</string>
  <key>CFBundleVersion</key><string>291</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>en</string><string>ru</string></array>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSUIElement</key><true/>
  <key>CFBundleURLTypes</key>
  <array><dict>
    <key>CFBundleURLName</key><string>local.sendtokindle.settings</string>
    <key>CFBundleURLSchemes</key><array><string>drop2read</string><string>send-to-kindle</string></array>
  </dict></array>
  <key>CFBundleDocumentTypes</key>
  <array><dict>
    <key>CFBundleTypeName</key><string>Запрос Drop2Read</string>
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

# macOS reads the automation prompt from the app bundle, before any in-app language choice.
for lang in en ru; do
    resources="$app/Contents/Resources/$lang.lproj"
    mkdir -p "$resources"
    plutil -convert binary1 -o "$resources/InfoPlist.strings" "Assets/$lang.lproj/InfoPlist.strings"
done
default_prompt=$(plutil -extract NSAppleEventsUsageDescription raw "$app/Contents/Resources/en.lproj/InfoPlist.strings")
plutil -insert NSAppleEventsUsageDescription -string "$default_prompt" "$app/Contents/Info.plist"

cat > "$extension/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.sendtokindle.finder</string>
  <key>CFBundleExecutable</key><string>KindleFinder</string>
  <key>CFBundleName</key><string>Drop2Read</string>
  <key>CFBundleDisplayName</key><string>Drop2Read</string>
  <key>CFBundlePackageType</key><string>XPC!</string>
  <key>CFBundleShortVersionString</key><string>1.14.0</string>
  <key>CFBundleVersion</key><string>291</string>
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

typeset -a update_flags
update_flags=()
# Local ad hoc releases trust the project's public key. An explicit empty key opts out.
if [[ "$signing_identity" == "-" && -z "${DROP2READ_SPARKLE_PUBLIC_KEY+x}" ]]; then
    DROP2READ_SPARKLE_PUBLIC_KEY="$(<Packaging/Sparkle.pub)"
fi
if [[ -n "${DROP2READ_SPARKLE_PUBLIC_KEY:-}" ]]; then
    [[ "$signing_identity" == "-" ]] || { print -u2 "This Sparkle configuration supports ad hoc builds only"; exit 1; }
    [[ "$DROP2READ_SPARKLE_PUBLIC_KEY" =~ '^[A-Za-z0-9+/]{43}=$' ]] || { print -u2 "Invalid Sparkle public key"; exit 1; }
    sparkle="$build_dir/sparkle"
    zsh Packaging/sparkle.sh "$sparkle"
    mkdir -p "$app/Contents/Frameworks"
    ditto "$sparkle/Sparkle.framework" "$app/Contents/Frameworks/Sparkle.framework"
    cp "$sparkle/LICENSE" "$app/Contents/Resources/Sparkle-LICENSE.txt"
    update_flags=(-D DROP2READ_SPARKLE -F "$sparkle" -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks)
    info="$app/Contents/Info.plist"
    plutil -insert SUPublicEDKey -string "$DROP2READ_SPARKLE_PUBLIC_KEY" "$info"
    plutil -insert SUFeedURL -string 'https://escapism-commits.github.io/Drop2Read/appcast.xml' "$info"
    plutil -insert SUVerifyUpdateBeforeExtraction -bool YES "$info"
    plutil -insert SURequireSignedFeed -bool YES "$info"
    plutil -insert SUAllowsAutomaticUpdates -bool NO "$info"
    plutil -insert SUPromptUserOnFirstLaunch -bool YES "$info"
    plutil -insert SUScheduledCheckInterval -integer 86400 "$info"
fi

compile() {
    local architecture="$1"
    local -a flags
    flags=(-target "$architecture-apple-macosx15.0" -module-cache-path "$module_cache/cache-$architecture" -O -whole-module-optimization)
    xcrun swiftc "${flags[@]}" "${update_flags[@]}" Sources/main.swift Sources/AppUpdates.swift Sources/Gmail.swift Sources/MailAutomation.swift Sources/MailDelivery.swift Sources/SendQueue.swift Sources/AddressMenu.swift Sources/GuideControls.swift Sources/SetupScreen.swift Sources/AmazonActions.swift Sources/KindleInterface.swift Sources/KindleGlyph.swift Sources/KindleTheme.swift Sources/KindleReaders.swift Sources/AppLanguage.swift Sources/Selection.swift Sources/FinderRequest.swift -o "$build_dir/Drop2Read-$architecture"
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

xcrun lipo -create "$build_dir/"Drop2Read-{arm64,x86_64} -output "$app/Contents/MacOS/Drop2Read"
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
cp docs/icon.png "$app/Contents/Resources/"
# A standalone image needs the landing hero hill without the reader's fallback or fragment selectors.
sed -e '/<style>/,/<\/style>/d' -e 's|<path class="reader-hill"[^>]*/>||' docs/hills.svg > "$app/Contents/Resources/hills.svg"
cp Assets/Google.png "$app/Contents/Resources/Google.png"
cp Assets/SendStart.wav "$app/Contents/Resources/SendStart.wav"
if [[ -n "${DROP2READ_GOOGLE_DESKTOP_JSON:-}" ]]; then
    cp "$DROP2READ_GOOGLE_DESKTOP_JSON" "$app/Contents/Resources/GoogleDesktop.json"
fi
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
