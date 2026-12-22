#!/bin/bash
# Tests the app and builds it in build/. Without SIGN_ID, it is signed for this Mac only.
# --notarize also makes a disk image that Apple has checked. It needs SIGN_ID (a Developer ID)
# and NOTARY_PROFILE (a profile saved with `xcrun notarytool store-credentials`).
set -euo pipefail
cd "$(dirname "$0")"
number=$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' Info.plist)
name="Llynx for Skydive"
app="build/$name.app"
image="build/LlynxSkydive-$number.dmg"
case "${1:-}" in
  "") ;;
  --notarize)
    : "${SIGN_ID:?is needed to notarize}" "${NOTARY_PROFILE:?is needed to notarize}"
    if [[ -e "$image" ]]; then echo "$image already exists. Increase CFBundleVersion in Info.plist." >&2; exit 1; fi ;;
  *) echo "usage: bash package.sh [--notarize]" >&2; exit 2 ;;
esac

bash tests/Reader/run.sh
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/"
cp AppIcon.icns "$app/Contents/Resources/"
xcrun swiftc -O -warnings-as-errors -parse-as-library -target arm64-apple-macos15.0 *.swift -o "$app/Contents/MacOS/LlynxSkydive"
codesign --options runtime --timestamp --entitlements Entitlements.plist --sign "${SIGN_ID:--}" "$app"
codesign --verify --strict "$app"
echo "Built $app"
if [[ "${1:-}" != --notarize ]]; then exit 0; fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# Stapling fails unless Apple accepted what was submitted.
notarize() {
  xcrun notarytool submit "$1" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$2"
}
ditto -c -k --keepParent "$app" "$work/app.zip"
notarize "$work/app.zip" "$app"
mkdir "$work/image"
ditto "$app" "$work/image/$name.app"
cp README.md "$work/image/Start Here.txt"
ln -s /Applications "$work/image/Applications"
cp AppIcon.icns "$work/image/.VolumeIcon.icns"
# The open disk image shows the icon only if its volume is marked, which needs a writable copy.
hdiutil create -quiet -volname "$name" -format UDRW -srcfolder "$work/image" "$work/draft.dmg"
mkdir "$work/volume"
hdiutil attach -quiet -nobrowse -mountpoint "$work/volume" "$work/draft.dmg"
SetFile -a C "$work/volume"
hdiutil detach -quiet "$work/volume"
hdiutil convert -quiet "$work/draft.dmg" -format UDZO -o "$work/image.dmg"
codesign --timestamp --sign "$SIGN_ID" "$work/image.dmg"
notarize "$work/image.dmg" "$work/image.dmg"
spctl --assess --type open --context context:primary-signature --verbose "$work/image.dmg"
mv "$work/image.dmg" "$image"
shasum -a 256 "$image"
