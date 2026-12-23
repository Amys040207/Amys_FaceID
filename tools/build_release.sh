#!/bin/sh
# Builds the downloadable app: Apple Silicon and Intel, no developer account or personal details in the signature.
# Usage: tools/build_release.sh [output folder] [derived data folder]
set -e
cd "$(dirname "$0")/.."
OUT=${1:-build/release}; DD=${2:-build/release-derived}
mkdir -p "$OUT"
xcodebuild -project Amys_FaceID.xcodeproj -scheme Amys_FaceID -configuration Release -derivedDataPath "$DD" \
  ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO DEVELOPMENT_TEAM= build -quiet
STAGE=$(mktemp -d); chmod 755 "$STAGE"
ditto "$DD/Build/Products/Release/Amys_FaceID.app" "$STAGE/Amys_FaceID.app"
strip -S -x "$STAGE/Amys_FaceID.app/Contents/MacOS/Amys_FaceID"
# Without a team, the app may only load Sparkle when library validation is off (see release.entitlements).
SPARKLE="$STAGE/Amys_FaceID.app/Contents/Frameworks/Sparkle.framework"
if [ -d "$SPARKLE" ]; then
  for part in "$SPARKLE"/Versions/B/XPCServices/*.xpc "$SPARKLE/Versions/B/Autoupdate" "$SPARKLE/Versions/B/Updater.app" "$SPARKLE"; do
    codesign --force --options runtime --sign - "$part"
  done
fi
codesign --force --options runtime --entitlements tools/release.entitlements --sign - "$STAGE/Amys_FaceID.app"
codesign --verify --deep --strict "$STAGE/Amys_FaceID.app"
ln -s /Applications "$STAGE/Applications"
VERSION=$(plutil -extract CFBundleShortVersionString raw "$STAGE/Amys_FaceID.app/Contents/Info.plist")
hdiutil create -quiet -ov -volname Amys_FaceID -srcfolder "$STAGE" -format UDZO "$OUT/Amys_FaceID-$VERSION.dmg"
rm -rf "$STAGE"
echo "$OUT/Amys_FaceID-$VERSION.dmg"
