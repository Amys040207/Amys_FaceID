#!/bin/sh
# Builds the downloadable app (Apple Silicon and Intel), its .dmg and the appcast that installed copies read to update themselves.
# Usage: tools/build_release.sh [output folder] [derived data folder] [notes.html]
# The certificate and the update key live in this Mac's keychains, not here. Keep them: with others, macOS would ask everyone
# for the permissions again, and installed copies would refuse the update.
set -e
cd "$(dirname "$0")/.."
OUT=${1:-build/release}; DD=${2:-build/release-derived}; NOTES=${3:-/dev/null}
FEED=${FEED:-https://github.com/Amys040207/Amys_FaceID/releases/latest/download/appcast.xml}
PUBLIC_KEY="Ob5pOvvEi8Qmb4KOFQcoZoCkjlD6Ju9577PmkgjKzfk="
KEYCHAIN="$HOME/Library/Keychains/Amys_FaceID-signing.keychain-db"
secret() { security find-generic-password -a Amys_FaceID -s "$1" -w; }
security unlock-keychain -p "$(secret 'Amys_FaceID signing keychain')" "$KEYCHAIN"
sign() { codesign --force --options runtime --timestamp=none --keychain "$KEYCHAIN" --sign Amys_FaceID "$@"; }
mkdir -p "$OUT"
xcodebuild -project Amys_FaceID.xcodeproj -scheme Amys_FaceID -configuration Release -derivedDataPath "$DD" \
  ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO DEVELOPMENT_TEAM= build -quiet
STAGE=$(mktemp -d); trap 'rm -rf "$STAGE"' EXIT; chmod 755 "$STAGE"
APP="$STAGE/Amys_FaceID.app"; PLIST="$APP/Contents/Info.plist"
ditto "$DD/Build/Products/Release/Amys_FaceID.app" "$APP"
strip -S -x "$APP/Contents/MacOS/Amys_FaceID"
# Only this build updates itself. One built in Xcode has another signature, and would lose its Keychain items if replaced.
plutil -insert SUFeedURL -string "$FEED" "$PLIST"
plutil -insert SUPublicEDKey -string "$PUBLIC_KEY" "$PLIST"
plutil -insert SUEnableAutomaticChecks -bool true "$PLIST"
plutil -insert SUScheduledCheckInterval -integer 14400 "$PLIST"
plutil -insert SUVerifyUpdateBeforeExtraction -bool true "$PLIST"
# Without a team, the app may only load Sparkle when library validation is off (see release.entitlements).
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
for part in "$SPARKLE"/Versions/B/XPCServices/*.xpc "$SPARKLE/Versions/B/Autoupdate" "$SPARKLE/Versions/B/Updater.app" "$SPARKLE"; do
  sign "$part"
done
sign --entitlements tools/release.entitlements "$APP"
codesign --verify --deep --strict "$APP"
ln -s /Applications "$STAGE/Applications"
VERSION=$(plutil -extract CFBundleShortVersionString raw "$PLIST")
BUILD=$(plutil -extract CFBundleVersion raw "$PLIST")
MINIMUM=$(plutil -extract LSMinimumSystemVersion raw "$PLIST")
DMG="$OUT/Amys_FaceID-$VERSION.dmg"
hdiutil create -quiet -ov -volname Amys_FaceID -srcfolder "$STAGE" -format UDZO "$DMG"
SIGNATURE=$(secret 'Amys_FaceID update key' | "$DD/SourcePackages/artifacts/sparkle/Sparkle/bin/sign_update" --ed-key-file - "$DMG")
cat > "$OUT/appcast.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Amys_FaceID</title>
    <item>
      <title>Amys_FaceID $VERSION</title>
      <pubDate>$(LC_ALL=C date +'%a, %d %b %Y %H:%M:%S %z')</pubDate>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$MINIMUM</sparkle:minimumSystemVersion>
      <description><![CDATA[$(cat "$NOTES")]]></description>
      <enclosure url="${DOWNLOAD:-https://github.com/Amys040207/Amys_FaceID/releases/download/v$VERSION}/Amys_FaceID-$VERSION.dmg" $SIGNATURE type="application/octet-stream"/>
    </item>
  </channel>
</rss>
XML
echo "$DMG"
