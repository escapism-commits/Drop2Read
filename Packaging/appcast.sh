#!/bin/zsh
# Sign an already finalized release image. No private key leaves the Keychain.
set -euo pipefail
(( $# == 3 )) || { print -u2 "Usage: zsh Packaging/appcast.sh Drop2Read.app installer.dmg appcast.xml"; exit 2; }
app="${1:A}"
dmg="${2:A}"
output="${3:a}"
cd -- "${0:A:h:h}"
account=local.sendtokindle.Drop2Read
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
[[ ! -e "$output" && -f "$dmg" && "$output" == *.xml ]]
info="$app/Contents/Info.plist"
version=$(plutil -extract CFBundleShortVersionString raw "$info")
build=$(plutil -extract CFBundleVersion raw "$info")
[[ "$version" =~ '^[0-9]+\.[0-9]+\.[0-9]+$' && "$build" == <-> ]]
[[ "${dmg:t}" == "Drop2Read-$version-$build.dmg" ]]
[[ "$(plutil -extract CFBundleIdentifier raw "$info")" == local.sendtokindle ]]
[[ "$(plutil -extract SUPublicEDKey raw "$info")" == "$(<Packaging/Sparkle.pub)" ]]
[[ "$(plutil -extract SUFeedURL raw "$info")" == https://escapism-commits.github.io/Drop2Read/appcast.xml ]]
codesign --verify --deep --strict --all-architectures "$app"
hdiutil verify -quiet "$dmg"
zsh Packaging/sparkle.sh "$work"
"$work/bin/generate_keys" --account "$account" -p | cmp - Packaging/Sparkle.pub
signer="$work/bin/sign_update"
signature=$("$signer" --account "$account" -p "$dmg")
"$signer" --account "$account" --verify "$dmg" "$signature"
url="https://github.com/escapism-commits/Drop2Read/releases/download/v$version/${dmg:t}"
cat > "$work/appcast.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Drop2Read</title>
    <link>https://escapism-commits.github.io/Drop2Read/</link>
    <description>Stable updates for Drop2Read on macOS</description>
    <sparkle:bundleIdentifier>local.sendtokindle</sparkle:bundleIdentifier>
    <item>
      <title>Drop2Read $version</title>
      <sparkle:version>$build</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$(plutil -extract LSMinimumSystemVersion raw "$info")</sparkle:minimumSystemVersion>
      <enclosure url="$url" length="$(stat -f %z "$dmg")" type="application/octet-stream" sparkle:edSignature="$signature"/>
    </item>
  </channel>
</rss>
XML
"$signer" --account "$account" "$work/appcast.xml"
"$signer" --account "$account" --verify "$work/appcast.xml"
cp "$work/appcast.xml" "$output"
