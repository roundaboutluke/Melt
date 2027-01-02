#!/bin/zsh
#
# Signs a build of Melt, and packs it along with the feed for its updater.
#
#     Scripts/package-release.sh <Melt.app> <directory of Sparkle's tools> <output directory>
#
# RELEASE_KEYS has to contain the output of:
#
#     tar -cf - certificate.p12 password sparkle.key | gzip | base64
#
# - certificate.p12: A self-signed certificate for code signing. macOS ties
#   permissions to it, so they'd have to be granted again if it changed.
# - password: The password of that file.
# - sparkle.key: The private part of SUPublicEDKey in Info.plist. Without it,
#   Melt can't update itself to new versions anymore.

set -euo pipefail
umask 077

repository=https://github.com/roundaboutluke/Melt
root=${0:A:h:h}
source_app=${1:A}
sparkle=${2:A}
output=${3:A}

if [[ -z ${RELEASE_KEYS:-} ]]; then
    echo "error: RELEASE_KEYS is missing. See Scripts/package-release.sh." >&2
    exit 1
fi

work=$(mktemp -d)
keychain=$work/release.keychain-db
trap 'security delete-keychain "$keychain" 2>/dev/null || true; rm -rf "$work"' EXIT
mkdir "$work/keys"
base64 -d <<< "$RELEASE_KEYS" | tar -xzf - -C "$work/keys"
unset RELEASE_KEYS

app=$work/Melt.app
ditto "$source_app" "$app"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")

# MARK: Release notes

mkdir -p "$output"
notes=$output/Melt-$version.md
awk -v title="## $version" '/^## / { found = ($0 == title); next } found' "$root/CHANGELOG.md" > "$notes"
if ! grep -q '[^[:space:]]' "$notes"; then
    echo "error: CHANGELOG.md has no section for $version." >&2
    exit 1
fi

# MARK: Code signing

password=$(<"$work/keys/password")
security create-keychain -p "$password" "$keychain"
security unlock-keychain -p "$password" "$keychain"
security import "$work/keys/certificate.p12" -k "$keychain" -P "$password" -T /usr/bin/codesign > /dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$keychain" > /dev/null
identity=$(security find-identity -p codesigning "$keychain" | awk '/^ +1\)/ { print $2; exit }')

# The hardened runtime keeps other processes from loading code into Melt, and
# using its permissions that way. But it only allows frameworks by Apple or of
# the same team, and there is no team without a developer account.
cat > "$work/entitlements.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>com.apple.security.cs.disable-library-validation</key>
	<true/>
</dict>
</plist>
PLIST

sign() {
    codesign --force --sign "$identity" --keychain "$keychain" --options runtime --timestamp=none "$@"
}
framework=$app/Contents/Frameworks/Sparkle.framework
for item in XPCServices/Downloader.xpc XPCServices/Installer.xpc Updater.app Autoupdate; do
    sign --preserve-metadata=entitlements "$framework/Versions/B/$item"
done
sign "$framework"
sign --entitlements "$work/entitlements.plist" "$app"
codesign --verify --deep --strict "$app"

# MARK: Archive and feed

archive=$output/Melt-$version.zip
ditto -c -k --sequesterRsrc --keepParent "$app" "$archive"
chmod 644 "$archive" "$notes"

# This also fails if the key doesn't match the one in Info.plist.
"$sparkle/generate_appcast" --ed-key-file - \
    --download-url-prefix "$repository/releases/download/$version/" \
    --link "$repository/releases" \
    --embed-release-notes \
    -o "$output/appcast.xml" \
    "$output" < "$work/keys/sparkle.key"
grep -q 'sparkle:edSignature' "$output/appcast.xml"
chmod 644 "$output/appcast.xml"
echo "Packed Melt $version"
