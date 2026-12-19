#!/bin/bash
set -euo pipefail

# Only operate on the installed CamMyMac host and the current user's data.
app=/Applications/CamMyMac.app
id=com.shifthackz.MacCam
info="$app/Contents/Info.plist"
fail() { echo "$*" >&2; exit 1; }
[[ $EUID != 0 && "$HOME" == /* && "$HOME" != / ]] || fail "Run as the signed-in user without sudo."
[[ -d "$app" && ! -L "$app" ]] || fail "Expected an installed CamMyMac.app in /Applications."
[[ "$(plutil -extract CFBundleIdentifier raw "$info")" == "$id" ]] || fail "Unexpected app identifier."
[[ "$(plutil -extract CamMyMacPurgeSupported raw "$info" 2>/dev/null)" == true ]] ||
    fail "Update CamMyMac and its extension to build 7 or later first."
codesign --verify --strict --deep -R="anchor apple generic and identifier \"$id\"" "$app"
team=$(codesign -dv "$app" 2>&1 | sed -n 's/^TeamIdentifier=//p')
[[ "$team" =~ ^[A-Z0-9]{10}$ ]] || fail "Missing Apple team identifier."
[[ -w /Applications ]] || fail "This account must be able to remove apps from /Applications."
if pgrep -x CamMyMac >/dev/null; then
    fail "Choose Quit in CamMyMac first. Close camera clients before removal."
fi

# macOS matches the embedded extension's version as well as its ID for removal.
active_versions() {
    awk -v team="$team" -v id="$id.Camera" '
        $1 == "*" && $2 == "*" && $3 == team && $4 == id {print $5}
        $1 == "*" && $2 == team && $3 == id {print $4}'
}
extension="$app/Contents/Library/SystemExtensions/$id.Camera.systemextension/Contents/Info.plist"
version=$(plutil -extract CFBundleShortVersionString raw "$extension")
build=$(plutil -extract CFBundleVersion raw "$extension")
active=$(systemextensionsctl list | active_versions)
[[ -z "$active" || "$active" == "($version/$build)" ]] ||
    fail "Camera $active differs from the installed app ($version/$build). Finish the extension upgrade before purging."

echo "Confirm removal in CamMyMac. Approve extension removal if macOS prompts."
"$app/Contents/MacOS/CamMyMac" --purge
tccutil reset All "$id"
extensions=$(systemextensionsctl list)
active=$(active_versions <<<"$extensions")
[[ -z "$active" ]] || fail "Camera extension $active still active. Restart macOS and retry removal."
if awk -v team="$team" -v id="$id.Camera" '
    $1 == team && $2 == id && /waiting to uninstall on reboot/ {pending=1}
    END {exit !pending}' <<<"$extensions"; then
    echo "Camera extension stopped. macOS will delete the retired extension files at the next restart."
fi
if pgrep -x CamMyMac >/dev/null; then
    fail "CamMyMac was reopened during removal. Quit and retry."
fi

library="$HOME/Library"
for path in "$library/Caches/$id" "$library/Preferences/$id.plist" \
    "$library/Saved Application State/$id.savedState" "$library/HTTPStorages/$id"; do
    rm -rf -- "$path"
done
for path in "$library/Application Scripts/$id" "$library/Application Scripts/$team.$id"; do
    # Preserve any automation the user wrote.
    rmdir "$path" 2>/dev/null || true
done

# macOS protects sandbox directories even from the same user's shell.
# The signed app has already removed its data from inside the sandbox.
for path in "$library/Containers/$id" "$library/Group Containers/$team.$id"; do
    if [[ -d "$path" && ! -L "$path" ]]; then
        if ls -A "$path/Library" >/dev/null 2>&1 || ls -A "$path/Data/Library" >/dev/null 2>&1; then
            rm -rf -- "$path"
        else
            echo "macOS retained a protected container: $path" >&2
        fi
    fi
done
[[ ! -e "$library/Containers/$id/Data/Library/Application Support/MacCam" ]] ||
    fail "Managed media still present. Retry removal before deleting the app."
rm -rf -- "$app"
echo "CamMyMac removed."
