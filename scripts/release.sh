#!/usr/bin/env bash
#
# Builds, signs, packages and notarizes IconBrowser as a Developer ID .pkg.
#
# Usage:
#   ./scripts/release.sh [version]
#
# Version: first argument, otherwise $VERSION, otherwise MARKETING_VERSION from the project.
#
# Notarization credentials (one of):
#   - NOTARY_PROFILE      keychain profile from `xcrun notarytool store-credentials`
#                         (default: IconBrowser-notary, used locally)
#   - NOTARY_APPLE_ID + NOTARY_PASSWORD + NOTARY_TEAM_ID   (used in CI)
#
# Optional:
#   INSTALLER_IDENTITY    default "Developer ID Installer: McTwo (65739Z4H95)"
#   KEYCHAIN_PATH         keychain to search for signing identities (CI)
#   SKIP_NOTARIZE=1       build and sign only, without notarizing

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

PROJECT="IconBrowser.xcodeproj"
SCHEME="IconBrowser"
APP_NAME="IconBrowser"          # used for archive and pkg file names (no spaces)
APP_BUNDLE="Icon Browser.app"   # PRODUCT_NAME + .app
TEAM_ID="65739Z4H95"
PKG_IDENTIFIER="com.mvdbent.IconBrowser.pkg"
INSTALLER_IDENTITY="${INSTALLER_IDENTITY:-Developer ID Installer: McTwo (${TEAM_ID})}"
NOTARY_PROFILE="${NOTARY_PROFILE:-IconBrowser-notary}"

OUT_DIR="$ROOT_DIR/build/release"
ARCHIVE_PATH="$OUT_DIR/$APP_NAME.xcarchive"
EXPORT_PATH="$OUT_DIR/export"
APP_PATH="$EXPORT_PATH/$APP_BUNDLE"

log() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }

# --- Version -----------------------------------------------------------------
VERSION="${1:-${VERSION:-}}"
VERSION="${VERSION#v}"   # accept tags like v1.2.3
if [[ -z "$VERSION" ]]; then
    VERSION="$(xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration Release \
        -showBuildSettings 2>/dev/null | awk -F' = ' '/ MARKETING_VERSION = /{print $2; exit}')"
fi
[[ -n "$VERSION" ]] || { echo "Could not determine version" >&2; exit 1; }
BUILD_NUMBER="${BUILD_NUMBER:-$(date +%Y%m%d%H%M)}"

COMPONENT_PKG="$OUT_DIR/$APP_NAME-component.pkg"
FINAL_PKG="$OUT_DIR/$APP_NAME-$VERSION.pkg"

log "Releasing $APP_NAME $VERSION (build $BUILD_NUMBER)"
rm -rf "$OUT_DIR"
mkdir -p "$OUT_DIR"

EXTRA_SIGN_ARGS=()
if [[ -n "${KEYCHAIN_PATH:-}" ]]; then
    EXTRA_SIGN_ARGS+=(OTHER_CODE_SIGN_FLAGS="--keychain $KEYCHAIN_PATH")
fi

# --- Archive -----------------------------------------------------------------
log "Archiving"
xcodebuild archive \
    -project "$PROJECT" \
    -scheme "$SCHEME" \
    -configuration Release \
    -destination "generic/platform=macOS" \
    -archivePath "$ARCHIVE_PATH" \
    MARKETING_VERSION="$VERSION" \
    CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
    ${EXTRA_SIGN_ARGS[@]+"${EXTRA_SIGN_ARGS[@]}"} \
    | (command -v xcbeautify >/dev/null && xcbeautify || cat)

# --- Export ------------------------------------------------------------------
log "Exporting Developer ID app"
xcodebuild -exportArchive \
    -archivePath "$ARCHIVE_PATH" \
    -exportOptionsPlist "$ROOT_DIR/ExportOptions.plist" \
    -exportPath "$EXPORT_PATH"

# iCloud Drive / File Provider (e.g. a synced ~/Documents) can attach Finder metadata
# to the bundle. It is not part of the signature, but `codesign --strict` rejects it.
xattr -cr "$APP_PATH"

log "Verifying app signature"
codesign --verify --deep --strict --verbose=2 "$APP_PATH"
SIGN_INFO="$(codesign -dvv "$APP_PATH" 2>&1)"
echo "$SIGN_INFO" | grep -E "Authority=Developer ID Application|TeamIdentifier|flags"
echo "$SIGN_INFO" | grep -q "runtime" || { echo "Hardened runtime is not enabled" >&2; exit 1; }

# --- Package -----------------------------------------------------------------
log "Building component package"
pkgbuild \
    --component "$APP_PATH" \
    --install-location /Applications \
    --identifier "$PKG_IDENTIFIER" \
    --version "$VERSION" \
    "$COMPONENT_PKG"

log "Building signed product archive"
PRODUCT_SIGN_ARGS=(--sign "$INSTALLER_IDENTITY" --timestamp)
if [[ -n "${KEYCHAIN_PATH:-}" ]]; then
    PRODUCT_SIGN_ARGS+=(--keychain "$KEYCHAIN_PATH")
fi
productbuild \
    --package "$COMPONENT_PKG" \
    --identifier "$PKG_IDENTIFIER" \
    --version "$VERSION" \
    "${PRODUCT_SIGN_ARGS[@]}" \
    "$FINAL_PKG"
rm -f "$COMPONENT_PKG"
pkgutil --check-signature "$FINAL_PKG"

# --- Notarize ----------------------------------------------------------------
if [[ "${SKIP_NOTARIZE:-0}" == "1" ]]; then
    log "Skipping notarization (SKIP_NOTARIZE=1)"
else
    if [[ -n "${NOTARY_APPLE_ID:-}" ]]; then
        NOTARY_ARGS=(--apple-id "$NOTARY_APPLE_ID" --password "$NOTARY_PASSWORD" --team-id "${NOTARY_TEAM_ID:-$TEAM_ID}")
    else
        NOTARY_ARGS=(--keychain-profile "$NOTARY_PROFILE")
    fi

    log "Submitting to Apple notary service (this can take a few minutes)"
    SUBMIT_OUTPUT="$(xcrun notarytool submit "$FINAL_PKG" "${NOTARY_ARGS[@]}" --wait --output-format json)"
    echo "$SUBMIT_OUTPUT"
    SUBMISSION_ID="$(echo "$SUBMIT_OUTPUT" | plutil -extract id raw -o - - 2>/dev/null || true)"
    STATUS="$(echo "$SUBMIT_OUTPUT" | plutil -extract status raw -o - - 2>/dev/null || true)"

    if [[ "$STATUS" != "Accepted" ]]; then
        echo "Notarization failed with status: ${STATUS:-unknown}" >&2
        if [[ -n "$SUBMISSION_ID" ]]; then
            xcrun notarytool log "$SUBMISSION_ID" "${NOTARY_ARGS[@]}" >&2 || true
        fi
        exit 1
    fi

    log "Stapling ticket"
    xcrun stapler staple "$FINAL_PKG"
    xcrun stapler validate "$FINAL_PKG"

    log "Gatekeeper assessment"
    spctl --assess --type install --verbose=4 "$FINAL_PKG"
fi

# --- Checksum ----------------------------------------------------------------
( cd "$OUT_DIR" && shasum -a 256 "$(basename "$FINAL_PKG")" > "$(basename "$FINAL_PKG").sha256" )
log "Done: $FINAL_PKG"
cat "$FINAL_PKG.sha256"

# Expose the result to GitHub Actions
if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
    {
        echo "pkg_path=$FINAL_PKG"
        echo "version=$VERSION"
    } >> "$GITHUB_OUTPUT"
fi
