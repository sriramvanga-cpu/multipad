#!/bin/bash
# Builds, signs and zips Multipad into build.noindex/.
# With --install, also replaces the copy in /Applications and opens it.
set -euo pipefail
cd "$(dirname "$0")/.."

# The ending keeps Spotlight from listing these copies next to the installed one.
out=build.noindex
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

xcodebuild -project Multipad.xcodeproj -scheme Multipad -configuration Release \
    -destination platform=macOS,arch=arm64 -derivedDataPath "$out/DerivedData" CODE_SIGNING_ALLOWED=NO -quiet build

app=$out/Multipad.app
rm -rf "$app" "$out/Multipad.zip"
ditto "$out/DerivedData/Build/Products/Release/Multipad.app" "$app"

# Always signing with the same certificate lets a permission survive updates. Xcode refuses
# certificates that Apple didn't issue, so this happens afterwards.
identity=Multipad
if ! security find-identity -p codesigning | grep "\"$identity\"" >/dev/null; then
    echo "No \"$identity\" certificate on this Mac, so signing without one."
    identity=-
fi
codesign --force --options runtime --entitlements scripts/Multipad.entitlements --sign "$identity" "$app"
codesign --verify --strict "$app"
# Leaves out macOS's hidden attributes. Some unzip tools turn them into files, which breaks the signature.
ditto -c -k --keepParent --norsrc --noextattr "$app" "$out/Multipad.zip"
echo "Built $app and $out/Multipad.zip"

if [[ "${1:-}" == --install ]]; then
    if pkill -x Multipad; then sleep 1; fi
    rm -rf /Applications/Multipad.app
    ditto "$app" /Applications/Multipad.app
    open /Applications/Multipad.app
    echo "Installed and opened /Applications/Multipad.app"
fi
