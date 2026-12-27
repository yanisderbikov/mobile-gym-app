#!/bin/bash
# Builds a Release archive without an Apple certificate; the real signature is added by `xcodebuild -exportArchive`.
#
#   Tools/archive_for_store.sh <archive path> <version> <build number>
#
# An archive signed by Xcode on every CI run would create a new development certificate each time.
# A fully unsigned one loses the entitlements (Health, App Group), so they are put in with an ad-hoc signature.
set -euo pipefail

ARCHIVE="$1" VERSION="$2" BUILD="$3"
cd "$(dirname "$0")/.."

xcodebuild archive -project GYM.xcodeproj -scheme GYM -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$ARCHIVE" -quiet \
  CODE_SIGNING_ALLOWED=NO MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD"

APP="$ARCHIVE/Products/Applications/GYM.app"
# Nested bundles first: signing the app seals their contents.
codesign --force --sign - --entitlements Config/Widget.entitlements "$APP/PlugIns/GYMWidget.appex"
codesign --force --sign - --entitlements Config/Watch.entitlements "$APP/Watch/GYMWatch.app"
codesign --force --sign - --entitlements Config/GYM.entitlements "$APP"
