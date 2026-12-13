#!/usr/bin/env bash
# Builds an unsigned .ipa for sideloading (AltStore / Sideloadly / TrollStore re-sign it).
#
# Usage:  ./scripts/build-ipa.sh [output-dir]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="${1:-$ROOT/build}"
BUILD_DIR="$ROOT/build"
ARCHIVE="$BUILD_DIR/MoRead.xcarchive"
APP_NAME="MoRead"

cd "$ROOT"

echo "==> Generating Xcode project"
if ! command -v xcodegen >/dev/null 2>&1; then
  echo "xcodegen not found; install it with: brew install xcodegen" >&2
  exit 1
fi
xcodegen generate --spec project.yml

echo "==> Resolving Swift packages"
xcodebuild -resolvePackageDependencies \
  -project "$APP_NAME.xcodeproj" \
  -scheme "$APP_NAME" \
  -clonedSourcePackagesDirPath "$BUILD_DIR/SourcePackages"

echo "==> Archiving (Release, no code signing)"
rm -rf "$ARCHIVE"
xcodebuild archive \
  -project "$APP_NAME.xcodeproj" \
  -scheme "$APP_NAME" \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath "$ARCHIVE" \
  -clonedSourcePackagesDirPath "$BUILD_DIR/SourcePackages" \
  -derivedDataPath "$BUILD_DIR/DerivedData" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGN_ENTITLEMENTS="" \
  ENABLE_BITCODE=NO

APP_PATH="$ARCHIVE/Products/Applications/$APP_NAME.app"
if [ ! -d "$APP_PATH" ]; then
  echo "Archive succeeded but $APP_PATH is missing" >&2
  exit 1
fi

echo "==> Packaging unsigned ipa"
mkdir -p "$OUT_DIR"
STAGE="$BUILD_DIR/ipa-stage"
rm -rf "$STAGE"
mkdir -p "$STAGE/Payload"
cp -R "$APP_PATH" "$STAGE/Payload/"
( cd "$STAGE" && zip -qry "$OUT_DIR/$APP_NAME.ipa" Payload )

echo "==> Done: $OUT_DIR/$APP_NAME.ipa"
ls -lh "$OUT_DIR/$APP_NAME.ipa"
