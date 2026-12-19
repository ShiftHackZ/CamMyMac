#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

: "${DEVELOPMENT_TEAM:?Set DEVELOPMENT_TEAM to your Apple team ID}"
: "${NOTARY_PROFILE:?Set NOTARY_PROFILE to your notarytool Keychain profile name}"
command -v dmgbuild >/dev/null || { echo "Install dmgbuild as described in README.md." >&2; exit 1; }
identity=$(security find-identity -v -p codesigning |
    awk -F'"' -v team="($DEVELOPMENT_TEAM)" '$2 ~ /^Developer ID Application: / && index($2, team) {print $2; exit}')
[[ -n "$identity" ]] || { echo "No Developer ID Application identity for this team." >&2; exit 1; }
xcrun notarytool history -p "$NOTARY_PROFILE" >/dev/null

mkdir -p build dist
work=$(mktemp -d "$PWD/build/release.XXXXXXXX")
archive="$work/CamMyMac.xcarchive"
app="$work/export/CamMyMac.app"
info="$app/Contents/Info.plist"
echo "Release work directory: $work"

xcodebuild -quiet -project CamMyMac.xcodeproj -scheme CamMyMac -configuration Release \
    -destination 'generic/platform=macOS' -derivedDataPath "$PWD/build" -archivePath "$archive" \
    DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" -allowProvisioningUpdates archive
plutil -create xml1 "$work/export.plist"
plutil -insert method -string developer-id "$work/export.plist"
plutil -insert signingStyle -string automatic "$work/export.plist"
plutil -insert teamID -string "$DEVELOPMENT_TEAM" "$work/export.plist"
xcodebuild -exportArchive -archivePath "$archive" -exportPath "$work/export" \
    -exportOptionsPlist "$work/export.plist" -allowProvisioningUpdates

version=$(plutil -extract CFBundleShortVersionString raw "$info")
build=$(plutil -extract CFBundleVersion raw "$info")
identifier=$(plutil -extract CFBundleIdentifier raw "$info")
extension="$app/Contents/Library/SystemExtensions/$identifier.Camera.systemextension"
name="CamMyMac-$version-$build-arm64.dmg"
for bundle in "$app" "$extension"; do
    codesign --verify --strict --verbose=1 "$bundle"
    details=$(codesign -dvv "$bundle" 2>&1)
    grep -q '^Authority=Developer ID Application:' <<<"$details"
    grep -Fxq "TeamIdentifier=$DEVELOPMENT_TEAM" <<<"$details"
    grep -q 'flags=.*runtime' <<<"$details"
    grep -q '^Timestamp=' <<<"$details"
done

# Xcode automatically picks up files in synchronized source folders.
resources="$app/Contents/Resources"
diff -u <(printf '%s\n' Assets.car CamMyMac.icns Horizon.mp4 LICENSE) \
    <(cd "$resources" && LC_ALL=C ls -1A)
[[ ! -d "$extension/Contents/Resources" ]]
cmp Branding/Horizon.mp4 "$resources/Horizon.mp4"
cmp Branding/CamMyMac.icns "$resources/CamMyMac.icns"
cmp LICENSE "$resources/LICENSE"

notarize() {
    local file="$1" result="$1.notary.json"
    xcrun notarytool submit "$file" --keychain-profile "$NOTARY_PROFILE" --wait \
        --output-format json >"$result" || { cat "$result"; return 1; }
    cat "$result"
    [[ "$(plutil -extract status raw "$result")" == Accepted ]]
}

ditto -c -k --keepParent "$app" "$work/CamMyMac.zip"
notarize "$work/CamMyMac.zip"
xcrun stapler staple "$app"
xcrun stapler validate "$app"
spctl --assess --type execute --verbose=2 "$app"

dmg="$work/$name"
dmgbuild -s scripts/dmg.py -D "app=$app" CamMyMac "$dmg"
# Finder metadata added during packaging can break strict signature checks.
mount="$work/mounted"
mkdir "$mount"
hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$mount" "$dmg"
trap 'hdiutil detach -quiet "$mount"' EXIT
codesign --verify --deep --strict --verbose=1 "$mount/CamMyMac.app"
xcrun stapler validate "$mount/CamMyMac.app"
diff -qr "$app" "$mount/CamMyMac.app"
[[ "$(readlink "$mount/Applications")" == /Applications ]]
cmp Branding/Installer.png "$mount/.background.png"
cmp Branding/CamMyMac.icns "$mount/.VolumeIcon.icns"
hdiutil detach -quiet "$mount"
trap - EXIT
codesign --sign "$identity" --timestamp "$dmg"
notarize "$dmg"
xcrun stapler staple "$dmg"
xcrun stapler validate "$dmg"
codesign --verify --strict "$dmg"
spctl --assess --type open --context context:primary-signature --verbose=2 "$dmg"
hdiutil verify "$dmg"
mv "$dmg" "dist/$name"
shasum -a 256 "dist/$name"
