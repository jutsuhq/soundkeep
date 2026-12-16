#!/usr/bin/env bash
#
# Archive Soundkeep, export an App Store IPA and upload it to TestFlight.
#
# One-time setup:
#   1. App record in App Store Connect with bundle id app.soundkeep (share extension: app.soundkeep.share).
#   2. `asc` logged in with an API key of team 8LNR79SMU8 (asc auth status).
#   3. The "iPhone Distribution" identity in the keychain plus the "Soundkeep App Store" and
#      "Soundkeep Share App Store" profiles installed locally (asc profiles download).
#
# Usage:
#   scripts/release_testflight.sh                       # archive, export, upload
#   GROUP="Internal" scripts/release_testflight.sh      # also hand the build to a beta group
#   UPLOAD=0 scripts/release_testflight.sh              # stop after the IPA
#   BUILD_NUMBER=42 scripts/release_testflight.sh       # default: last build of this version + 1
#
# Build numbers count 1, 2, 3… within each MARKETING_VERSION in project.yml.
#
set -euo pipefail
cd "$(dirname "$0")/.."

BUNDLE_ID="app.soundkeep"
BUILD_DIR="build"
ARCHIVE_PATH="$BUILD_DIR/Soundkeep.xcarchive"
EXPORT_DIR="$BUILD_DIR/export"
APP_ID="${APP_ID:-$(asc apps list --bundle-id "$BUNDLE_ID" --output json | python3 -c 'import json,sys; d=json.load(sys.stdin); d=d.get("data",d); print(d[0]["id"] if d else "")')}"
[[ -n "$APP_ID" ]] || { echo "✗ No App Store Connect app with bundle id $BUNDLE_ID yet (see setup step 1)" >&2; exit 1; }
VERSION="$(sed -n 's/^ *MARKETING_VERSION: *//p' project.yml | head -1 | tr -d "\"'")"
if [[ -z "${BUILD_NUMBER:-}" ]]; then
	LAST="$(asc builds list --app "$APP_ID" --version "$VERSION" --platform IOS --processing-state all --paginate --output json \
		| python3 -c 'import json,sys; print(max([int(b["attributes"]["version"]) for b in json.load(sys.stdin)["data"] if b["attributes"]["version"].isdigit()], default=0))')"
	BUILD_NUMBER=$((LAST + 1))
fi

echo "▸ Regenerating project from project.yml"
xcodegen generate --quiet

# The app and the extension need different profiles, and xcodebuild can't set a build setting
# per target from the command line, so the profile name is looked up by bundle id in an xcconfig.
mkdir -p "$BUILD_DIR"
SIGN_XCCONFIG="$BUILD_DIR/sign.xcconfig"
cat > "$SIGN_XCCONFIG" <<'XC'
CODE_SIGN_STYLE = Manual
CODE_SIGN_IDENTITY = iPhone Distribution
SK_PROFILE_app_soundkeep = Soundkeep App Store
SK_PROFILE_app_soundkeep_share = Soundkeep Share App Store
PROVISIONING_PROFILE_SPECIFIER = $(SK_PROFILE_$(PRODUCT_BUNDLE_IDENTIFIER:identifier))
XC

echo "▸ Archiving $VERSION ($BUILD_NUMBER)"
rm -rf "$ARCHIVE_PATH" "$EXPORT_DIR"
xcodebuild archive \
	-project Soundkeep.xcodeproj \
	-scheme Soundkeep \
	-configuration Release \
	-destination "generic/platform=iOS" \
	-archivePath "$ARCHIVE_PATH" \
	-xcconfig "$SIGN_XCCONFIG" \
	-quiet \
	CURRENT_PROJECT_VERSION="$BUILD_NUMBER"

echo "▸ Exporting IPA"
xcodebuild -exportArchive \
	-archivePath "$ARCHIVE_PATH" \
	-exportPath "$EXPORT_DIR" \
	-exportOptionsPlist ExportOptions.plist \
	-quiet
IPA="$(find "$EXPORT_DIR" -maxdepth 1 -name '*.ipa' | head -1)"
echo "▸ IPA: $IPA"

[[ "${UPLOAD:-1}" == 1 ]] || exit 0

echo "▸ Uploading to TestFlight (app $APP_ID)"
if [[ -n "${GROUP:-}" ]]; then
	asc publish testflight --app "$APP_ID" --ipa "$IPA" --group "$GROUP" --wait
else
	asc builds upload --app "$APP_ID" --ipa "$IPA"
fi
echo "▸ Done. Build $BUILD_NUMBER appears in TestFlight after processing (5–15 min)."
