#!/bin/zsh
set -euo pipefail

if (( $# != 2 )); then
    print -u2 "Usage: zsh Packaging/dmg.sh /path/to/app.app /path/to/new.dmg"
    exit 2
fi
app="${1:A}"
output="${2:a}"
cd -- "${0:A:h:h}"
[[ -d "$app" && ! -e "$output" && "$output" == *.dmg ]] || exit 1
codesign --verify --deep --strict --all-architectures "$app"
python3 -c 'import ds_store, mac_alias'
work="$(mktemp -d)"
mount="$work/volume"
mkdir "$mount"
attached=0
cleanup() {
    if (( attached )); then
        hdiutil detach "$mount" || { print -u2 "Detach manually: $mount"; return 1; }
    fi
    rm -rf -- "$work"
}
trap cleanup EXIT
xcrun swiftc -module-cache-path "${KINDLE_MODULE_CACHE:-$work/cache}" Sources/KindleGlyph.swift Packaging/main.swift -o "$work/background"
hdiutil create -size 64m -fs HFS+ -volname 'Drop2Read' "$work/install.dmg"
hdiutil attach -nobrowse -noautoopen -mountpoint "$mount" "$work/install.dmg"
attached=1
mkdir "$mount/.background"
"$work/background" "$mount/.background/Matcha.tiff"
ditto --noextattr --noqtn "$app" "$mount/Drop2Read.app"
cp "$app/Contents/Resources/AppIcon.icns" "$mount/.VolumeIcon.icns"
SetFile -a C "$mount"
ln -s /Applications "$mount/Applications"
python3 Packaging/Layout.py "$mount"
python3 Tests/Installer.py "$mount"
codesign --verify --deep --strict --all-architectures "$mount/Drop2Read.app"
hdiutil detach "$mount"
attached=0
hdiutil convert "$work/install.dmg" -format UDZO -imagekey zlib-level=9 -o "$output"
hdiutil verify "$output"
print -r -- "$output"
