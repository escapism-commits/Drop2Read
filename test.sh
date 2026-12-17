#!/bin/zsh
set -euo pipefail

cd -- "${0:A:h}"
if (( $# > 1 )) || [[ "${1:-}" != "" && "${1:-}" != "--build" ]]; then
    print -u2 "Использование: zsh ./test.sh [--build]"
    exit 2
fi

scratch="$(mktemp -d)"
trap 'rm -rf -- "$scratch"' EXIT
module_cache="${KINDLE_MODULE_CACHE:-$scratch/swift-cache}"

if [[ "${1:-}" == "--build" ]]; then
    app="$scratch/Drop2Read.app"
    KINDLE_SIGN_IDENTITY=- KINDLE_MODULE_CACHE="$module_cache" zsh ./build.sh "$app"
    finder="$app/Contents/PlugIns/KindleFinder.appex"
    plutil -lint "$app/Contents/Info.plist" "$finder/Contents/Info.plist"
    for bundle in "$app" "$finder"; do
        for key in CFBundleName CFBundleDisplayName; do
            [[ "$(plutil -extract "$key" raw "$bundle/Contents/Info.plist")" == "Drop2Read" ]]
        done
    done
    print "PASS Названия приложения и модуля Finder"
    xcrun lipo "$app/Contents/MacOS/Drop2Read" -verify_arch arm64 x86_64
    xcrun lipo "$finder/Contents/MacOS/KindleFinder" -verify_arch arm64 x86_64
    [[ -s "$app/Contents/Resources/Send.scpt" ]]
    if LC_ALL=C grep -aFq 'SendHistory' "$app/Contents/MacOS/Drop2Read"; then
        print -u2 "FAIL В приложение попал ключ или код архива отправок"
        exit 1
    fi
    print "PASS В приложении нет ключа и модели истории отправок"
    icon=$(plutil -extract CFBundleIconFile raw "$app/Contents/Info.plist")
    iconutil -c iconset "$app/Contents/Resources/$icon" -o "$scratch/AppIcon.iconset"
    for size in 16 32 128 256 512; do
        [[ -s "$scratch/AppIcon.iconset/icon_${size}x${size}.png" ]]
        [[ -s "$scratch/AppIcon.iconset/icon_${size}x${size}@2x.png" ]]
    done
    print "PASS Все размеры иконки приложения"
    cmp LICENSE "$app/Contents/Resources/LICENSE.txt"
    cmp Assets/DonationQR.png "$app/Contents/Resources/DonationQR.png"
    codesign --verify --deep --strict --all-architectures "$app"
    print "PASS Сборка приложения и модуля Finder"
    xcrun swiftc -module-cache-path "$module_cache" Sources/KindleGlyph.swift Packaging/main.swift -o "$scratch/background"
    "$scratch/background" "$scratch/Matcha.tiff"
    [[ -s "$scratch/Matcha.tiff" ]]
    print "PASS Фон установщика"
    if python3 -c 'import ds_store, mac_alias' 2>/dev/null; then
        KINDLE_MODULE_CACHE="$module_cache" zsh Packaging/dmg.sh "$app" "$scratch/installer.dmg"
    else
        print "SKIP Проверка DMG требует Packaging/requirements.txt"
    fi
else
    xcrun swiftc -module-cache-path "$module_cache" \
        Sources/Selection.swift Sources/KindleReaders.swift Sources/AppLanguage.swift Sources/FinderRequest.swift Sources/FinderAction.swift Sources/MailDelivery.swift Sources/SendHistory.swift Sources/MailAutomation.swift \
        Sources/SendQueue.swift Sources/AddressMenu.swift Sources/GuideControls.swift Sources/SetupScreen.swift Sources/AmazonActions.swift Sources/KindleInterface.swift Sources/KindleGlyph.swift Sources/KindleTheme.swift \
        Tests/KindleTests.swift -o "$scratch/kindle-tests"
    "$scratch/kindle-tests"
    # Run the production matcher without loading the handlers that talk to Mail.
    {
        sed -n '/^use /p; /^on senderMatches(/,/^end senderMatches$/p' Sources/Send.applescript
        cat Tests/SenderAddress.applescript
    } > "$scratch/sender-tests.applescript"
    osascript "$scratch/sender-tests.applescript"
    if grep -Eq 'sent mailbox|drafts mailbox|messages of outbox|deliveryReports|deliveryStatus' Sources/Send.applescript; then
        print -u2 "FAIL Sending must not inspect mail folders"
        exit 1
    fi

fi

# The website tests are optional on Macs with only the Swift toolchain.
if command -v node >/dev/null && node -e 'process.exit(Number(process.versions.node.split(".")[0]) >= 18 ? 0 : 1)'; then
    node Tests/Landing.cjs
fi
