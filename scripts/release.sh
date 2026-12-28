#!/usr/bin/env bash
#
# Builds, signs and notarizes Icon Browser and produces the release files:
#   - IconBrowser-<version>.pkg   installer for new installs
#   - IconBrowser-<version>.dmg   disk image, also used by Sparkle for in-app updates
#   - appcast.xml                 Sparkle update feed (points to the .dmg of this release)
#   - *.sha256                    checksums
#
# Usage:
#   ./scripts/release.sh [version]
#
# Version: first argument, otherwise $VERSION, otherwise MARKETING_VERSION from the project.
# Build number (CFBundleVersion, compared by Sparkle): $BUILD_NUMBER, otherwise the number of
# commits on HEAD, so local and CI builds of the same commit get the same, increasing number.
#
# Notarization credentials (one of):
#   - NOTARY_PROFILE      keychain profile from `xcrun notarytool store-credentials`
#                         (default: IconBrowser-notary, used locally)
#   - NOTARY_APPLE_ID + NOTARY_PASSWORD + NOTARY_TEAM_ID   (used in CI)
#
# Sparkle EdDSA signing key (one of):
#   - the login keychain (created with Sparkle's `generate_keys`, used locally)
#   - SPARKLE_ED_PRIVATE_KEY  the exported private key (used in CI)
#
# Optional:
#   RELEASE_NOTES_FILE    Markdown shown in the update alert (default: ReleaseNotes/<version>.md)
#   GITHUB_REPOSITORY     owner/repo for download URLs (default: mvdbent/IconBrowser)
#   INSTALLER_IDENTITY    default "Developer ID Installer: McTwo (65739Z4H95)"
#   APP_IDENTITY          default "Developer ID Application: McTwo (65739Z4H95)"
#   KEYCHAIN_PATH         keychain to search for signing identities (CI)
#   SPARKLE_BIN           folder with Sparkle's sign_update (default: found in DerivedData)
#   SKIP_NOTARIZE=1       build and sign only, without notarizing

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

PROJECT="IconBrowser.xcodeproj"
SCHEME="IconBrowser"
APP_NAME="IconBrowser"          # used for archive, pkg and dmg file names (no spaces)
APP_BUNDLE="Icon Browser.app"   # PRODUCT_NAME + .app
VOLUME_NAME="Icon Browser"
TEAM_ID="65739Z4H95"
MIN_MACOS="14.0"
PKG_IDENTIFIER="com.mvdbent.IconBrowser.pkg"
INSTALLER_IDENTITY="${INSTALLER_IDENTITY:-Developer ID Installer: McTwo (${TEAM_ID})}"
APP_IDENTITY="${APP_IDENTITY:-Developer ID Application: McTwo (${TEAM_ID})}"
NOTARY_PROFILE="${NOTARY_PROFILE:-IconBrowser-notary}"
REPOSITORY="${GITHUB_REPOSITORY:-mvdbent/IconBrowser}"

# Final release files go to build/release. The app itself is built, exported and packaged in a
# temporary folder outside the repo: iCloud Drive (a synced ~/Documents) keeps adding Finder
# metadata to app bundles, which makes `codesign --strict` and notarization fail.
OUT_DIR="$ROOT_DIR/build/release"
WORK_DIR="$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/iconbrowser-release.XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT
ARCHIVE_PATH="$WORK_DIR/$APP_NAME.xcarchive"
EXPORT_PATH="$WORK_DIR/export"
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
BUILD_NUMBER="${BUILD_NUMBER:-$(git rev-list --count HEAD)}"

COMPONENT_PKG="$WORK_DIR/$APP_NAME-component.pkg"
FINAL_PKG="$OUT_DIR/$APP_NAME-$VERSION.pkg"
FINAL_DMG="$OUT_DIR/$APP_NAME-$VERSION.dmg"
APPCAST="$OUT_DIR/appcast.xml"
RELEASE_NOTES_FILE="${RELEASE_NOTES_FILE:-$ROOT_DIR/ReleaseNotes/$VERSION.md}"

log "Releasing $APP_NAME $VERSION (build $BUILD_NUMBER)"
rm -rf "$OUT_DIR"
mkdir -p "$OUT_DIR"

EXTRA_SIGN_ARGS=()
KEYCHAIN_ARGS=()
if [[ -n "${KEYCHAIN_PATH:-}" ]]; then
    EXTRA_SIGN_ARGS+=(OTHER_CODE_SIGN_FLAGS="--keychain $KEYCHAIN_PATH")
    KEYCHAIN_ARGS+=(--keychain "$KEYCHAIN_PATH")
fi

if [[ -n "${NOTARY_APPLE_ID:-}" ]]; then
    NOTARY_ARGS=(--apple-id "$NOTARY_APPLE_ID" --password "$NOTARY_PASSWORD" --team-id "${NOTARY_TEAM_ID:-$TEAM_ID}")
else
    NOTARY_ARGS=(--keychain-profile "$NOTARY_PROFILE")
fi

# Submits a file to Apple's notary service, waits, staples the ticket and validates it.
notarize() {
    local file="$1"
    log "Notarizing $(basename "$file") (this can take a few minutes)"
    local output submission_id status
    output="$(xcrun notarytool submit "$file" "${NOTARY_ARGS[@]}" --wait --output-format json)"
    echo "$output"
    submission_id="$(echo "$output" | plutil -extract id raw -o - - 2>/dev/null || true)"
    status="$(echo "$output" | plutil -extract status raw -o - - 2>/dev/null || true)"
    if [[ "$status" != "Accepted" ]]; then
        echo "Notarization of $(basename "$file") failed with status: ${status:-unknown}" >&2
        [[ -n "$submission_id" ]] && xcrun notarytool log "$submission_id" "${NOTARY_ARGS[@]}" >&2 || true
        exit 1
    fi
    xcrun stapler staple "$file"
    xcrun stapler validate "$file"
}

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

# Not part of the signature, but `codesign --strict` rejects Finder metadata on the bundle.
xattr -cr "$APP_PATH"

log "Verifying app signature"
codesign --verify --deep --strict --verbose=2 "$APP_PATH"
SIGN_INFO="$(codesign -dvv "$APP_PATH" 2>&1)"
echo "$SIGN_INFO" | grep -E "Authority=Developer ID Application|TeamIdentifier|flags"
echo "$SIGN_INFO" | grep -q "runtime" || { echo "Hardened runtime is not enabled" >&2; exit 1; }

# --- Package (.pkg) ----------------------------------------------------------
log "Building component package"
pkgbuild \
    --component "$APP_PATH" \
    --install-location /Applications \
    --identifier "$PKG_IDENTIFIER" \
    --version "$VERSION" \
    "$COMPONENT_PKG"

log "Building signed product archive"
productbuild \
    --package "$COMPONENT_PKG" \
    --identifier "$PKG_IDENTIFIER" \
    --version "$VERSION" \
    --sign "$INSTALLER_IDENTITY" --timestamp \
    ${KEYCHAIN_ARGS[@]+"${KEYCHAIN_ARGS[@]}"} \
    "$FINAL_PKG"
rm -f "$COMPONENT_PKG"
pkgutil --check-signature "$FINAL_PKG"

# --- Disk image (.dmg) -------------------------------------------------------
log "Building disk image"
DMG_STAGING="$WORK_DIR/dmg"
mkdir -p "$DMG_STAGING"
ditto "$APP_PATH" "$DMG_STAGING/$APP_BUNDLE"
ln -s /Applications "$DMG_STAGING/Applications"
hdiutil create -volname "$VOLUME_NAME" -srcfolder "$DMG_STAGING" -ov -format UDZO "$FINAL_DMG"
rm -rf "$DMG_STAGING"
codesign --sign "$APP_IDENTITY" --timestamp ${KEYCHAIN_ARGS[@]+"${KEYCHAIN_ARGS[@]}"} "$FINAL_DMG"
codesign --verify --verbose=2 "$FINAL_DMG"

# --- Notarize ----------------------------------------------------------------
if [[ "${SKIP_NOTARIZE:-0}" == "1" ]]; then
    log "Skipping notarization (SKIP_NOTARIZE=1)"
else
    notarize "$FINAL_PKG"
    notarize "$FINAL_DMG"

    log "Gatekeeper assessment"
    spctl --assess --type install --verbose=4 "$FINAL_PKG"
    spctl --assess --type open --context context:primary-signature --verbose=4 "$FINAL_DMG"
fi

# --- Sparkle appcast ---------------------------------------------------------
# Signed after stapling: Sparkle's signature covers the final bytes of the .dmg.
if [[ -z "${SPARKLE_BIN:-}" ]]; then
    SIGN_UPDATE="$(ls -t "$HOME"/Library/Developer/Xcode/DerivedData/IconBrowser-*/SourcePackages/artifacts/sparkle/Sparkle/bin/sign_update 2>/dev/null | head -1 || true)"
else
    SIGN_UPDATE="$SPARKLE_BIN/sign_update"
fi
[[ -x "${SIGN_UPDATE:-}" ]] || { echo "Sparkle's sign_update not found; set SPARKLE_BIN" >&2; exit 1; }

log "Signing disk image for Sparkle"
if [[ -n "${SPARKLE_ED_PRIVATE_KEY:-}" ]]; then
    KEY_FILE="$WORK_DIR/sparkle_private_key"   # removed with WORK_DIR on exit
    printf '%s' "$SPARKLE_ED_PRIVATE_KEY" > "$KEY_FILE"
    SPARKLE_SIGNATURE="$("$SIGN_UPDATE" --ed-key-file "$KEY_FILE" "$FINAL_DMG")"
else
    SPARKLE_SIGNATURE="$("$SIGN_UPDATE" "$FINAL_DMG")"   # key from the login keychain
fi
echo "$SPARKLE_SIGNATURE"

log "Writing appcast.xml"
DMG_URL="https://github.com/$REPOSITORY/releases/download/v$VERSION/$(basename "$FINAL_DMG")"
RELEASE_URL="https://github.com/$REPOSITORY/releases/tag/v$VERSION"
python3 - "$APPCAST" "$VERSION" "$BUILD_NUMBER" "$MIN_MACOS" "$DMG_URL" "$RELEASE_URL" \
    "$SPARKLE_SIGNATURE" "$RELEASE_NOTES_FILE" <<'PY'
import html, os, re, sys
from email.utils import formatdate

out, version, build, min_os, dmg_url, release_url, signature, notes_file = sys.argv[1:]
attrs = dict(re.findall(r'([\w:]+)="([^"]*)"', signature))  # sparkle:edSignature, length

def markdown_to_html(text):
    """Small Markdown subset for release notes: headings, bullet lists, paragraphs, **bold**."""
    parts, in_list = [], False
    for line in text.splitlines():
        line = line.rstrip()
        content = re.sub(r"^\s*(?:[-*]\s+|#+\s*)", "", line).strip()   # drop bullet/heading marker
        inline = re.sub(r"\*\*(.+?)\*\*", r"<b>\1</b>", html.escape(content))
        if re.match(r"^\s*[-*] ", line):
            if not in_list:
                parts.append("<ul>"); in_list = True
            parts.append(f"<li>{inline}</li>")
            continue
        if in_list:
            parts.append("</ul>"); in_list = False
        if not line:
            continue
        parts.append(f"<h3>{inline}</h3>" if line.startswith("#") else f"<p>{inline}</p>")
    if in_list:
        parts.append("</ul>")
    return "\n".join(parts)

if os.path.isfile(notes_file):
    with open(notes_file, encoding="utf-8") as f:
        notes = markdown_to_html(f.read())
else:
    notes = f'<p>See the <a href="{html.escape(release_url)}">release page</a> for details.</p>'

xml = f"""<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Icon Browser</title>
    <item>
      <title>Version {html.escape(version)}</title>
      <pubDate>{formatdate(usegmt=True)}</pubDate>
      <sparkle:version>{html.escape(build)}</sparkle:version>
      <sparkle:shortVersionString>{html.escape(version)}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>{html.escape(min_os)}</sparkle:minimumSystemVersion>
      <sparkle:fullReleaseNotesLink>{html.escape(release_url)}</sparkle:fullReleaseNotesLink>
      <description><![CDATA[{notes}]]></description>
      <enclosure url="{html.escape(dmg_url)}"
                 type="application/x-apple-diskimage"
                 sparkle:edSignature="{html.escape(attrs['sparkle:edSignature'])}"
                 length="{html.escape(attrs['length'])}" />
    </item>
  </channel>
</rss>
"""
with open(out, "w", encoding="utf-8") as f:
    f.write(xml)
PY
xmllint --noout "$APPCAST"

# --- Checksums ---------------------------------------------------------------
(
    cd "$OUT_DIR"
    for file in "$(basename "$FINAL_PKG")" "$(basename "$FINAL_DMG")"; do
        shasum -a 256 "$file" > "$file.sha256"
        cat "$file.sha256"
    done
)
log "Done: $OUT_DIR"

# Expose the results to GitHub Actions
if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
    {
        echo "pkg_path=$FINAL_PKG"
        echo "dmg_path=$FINAL_DMG"
        echo "appcast_path=$APPCAST"
        echo "version=$VERSION"
    } >> "$GITHUB_OUTPUT"
fi
