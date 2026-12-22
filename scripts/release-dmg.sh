#!/usr/bin/env bash
set -euo pipefail

# PrismDock Release Packaging, Signing, Notarization & DMG Script (YF Apps · Team 8A56WMQ4Z8)
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="PrismDock"
VERSION="${VERSION:-1.0.0}"
TEAM_ID="${TEAM_ID:-8A56WMQ4Z8}"
NOTARY_PROFILE="${NOTARY_PROFILE:-yfapps-notary}"
DIST_DIR="$ROOT_DIR/dist"
BUILD_DIR="$ROOT_DIR/build"
APP_PATH="$BUILD_DIR/Build/Products/Release/${APP_NAME}.app"
DMG_NAME="${APP_NAME}-${VERSION}.dmg"
DMG_PATH="$DIST_DIR/$DMG_NAME"
STAGE_DIR="$DIST_DIR/dmg-stage"

mkdir -p "$DIST_DIR"

# 1. Detect best available signing identity (prefer Developer ID Application for Team 8A56WMQ4Z8)
SIGN_IDENTITY="${SIGN_IDENTITY:-}"
IS_DEVELOPER_ID=0

if [[ -z "$SIGN_IDENTITY" ]]; then
  DEV_ID_LINE="$(security find-identity -v -p codesigning 2>/dev/null | grep "Developer ID Application" | grep "$TEAM_ID" | head -n 1 || true)"
  if [[ -z "$DEV_ID_LINE" ]]; then
    DEV_ID_LINE="$(security find-identity -v -p codesigning 2>/dev/null | grep "Developer ID Application" | head -n 1 || true)"
  fi
  if [[ -n "$DEV_ID_LINE" ]]; then
    SIGN_IDENTITY="$(echo "$DEV_ID_LINE" | sed -E 's/.*"([^"]+)".*/\1/')"
    IS_DEVELOPER_ID=1
  else
    SIGN_IDENTITY="-"
  fi
else
  if [[ "$SIGN_IDENTITY" == *"Developer ID Application"* ]]; then
    IS_DEVELOPER_ID=1
  fi
fi

echo "==> Building ${APP_NAME} v${VERSION} (Team: ${TEAM_ID})"
echo "==> Signing Identity: ${SIGN_IDENTITY} (Developer ID: ${IS_DEVELOPER_ID})"

cd "$ROOT_DIR"
xcodebuild \
  -project "${APP_NAME}.xcodeproj" \
  -scheme "${APP_NAME}" \
  -configuration Release \
  -derivedDataPath "$BUILD_DIR" \
  DEVELOPMENT_TEAM="$TEAM_ID" \
  CODE_SIGN_IDENTITY="$SIGN_IDENTITY" \
  ENABLE_HARDENED_RUNTIME=YES \
  OTHER_CODE_SIGN_FLAGS="--timestamp" \
  -quiet \
  build

# Re-sign explicitly with hardened runtime + entitlements
if [[ "$IS_DEVELOPER_ID" == "1" ]]; then
  echo "==> Deep-signing ${APP_NAME}.app with Developer ID & Hardened Runtime..."
  codesign --force --deep --options runtime --timestamp \
    --entitlements "$ROOT_DIR/Resources/PrismDock.entitlements" \
    --sign "$SIGN_IDENTITY" \
    "$APP_PATH"
else
  echo "==> Developer ID Application cert not found in keychain; signing ad-hoc with Hardened Runtime."
  codesign --force --deep --options runtime \
    --entitlements "$ROOT_DIR/Resources/PrismDock.entitlements" \
    --sign "-" \
    "$APP_PATH"
fi

codesign --verify --deep --strict --verbose=2 "$APP_PATH"

# 2. Assemble clean Drag-to-Applications DMG
echo "==> Packaging ${DMG_NAME}..."
rm -rf "$STAGE_DIR" "$DMG_PATH"
mkdir -p "$STAGE_DIR"
cp -R "$APP_PATH" "$STAGE_DIR/${APP_NAME}.app"
ln -s /Applications "$STAGE_DIR/Applications"

hdiutil create \
  -volname "${APP_NAME} ${VERSION}" \
  -srcfolder "$STAGE_DIR" \
  -ov \
  -format UDZO \
  -imagekey zlib-level=9 \
  "$DMG_PATH"

rm -rf "$STAGE_DIR"

# 3. Sign & Notarize DMG if Developer ID + notarytool profile are present
if [[ "$IS_DEVELOPER_ID" == "1" ]]; then
  echo "==> Signing DMG with Developer ID..."
  codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG_PATH"

  if xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1; then
    echo "==> Submitting ${DMG_NAME} for Apple Notarization (profile: ${NOTARY_PROFILE})..."
    xcrun notarytool submit "$DMG_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
    echo "==> Stapling notarization ticket to ${DMG_NAME}..."
    xcrun stapler staple "$DMG_PATH"
    xcrun stapler validate "$DMG_PATH"
    spctl -a -t open --context context:primary-signature -vv "$DMG_PATH"
    echo "==> SUCCESS: ${DMG_PATH} is signed, notarized, and stapled!"
  else
    echo "==> WARNING: Signed with Developer ID, but notarytool profile '${NOTARY_PROFILE}' not stored yet."
    echo "    Run once: xcrun notarytool store-credentials \"${NOTARY_PROFILE}\" --apple-id <EMAIL> --team-id ${TEAM_ID} --password <APP_SPECIFIC_PASSWORD>"
    echo "    Then re-run: ./scripts/release-dmg.sh"
  fi
else
  echo "==> NOTE: Built & packaged ${DMG_PATH}, but Apple Notarization requires a 'Developer ID Application' certificate for YF Apps (${TEAM_ID}) installed in Keychain."
fi

shasum -a 256 "$DMG_PATH" | tee "${DMG_PATH}.sha256"
ls -lh "$DMG_PATH"
