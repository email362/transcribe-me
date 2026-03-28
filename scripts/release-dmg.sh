#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

PROJECT_PATH="TranscribeMe.xcodeproj"
SCHEME="TranscribeMe"
CONFIGURATION="Release"
DERIVED_DATA="build"
OUTPUT_DIR="dist"
INFO_PLIST="TranscribeMe/Resources/Info.plist"
APP_NAME="TranscribeMe"
VOLUME_NAME="TranscribeMe"
IDENTITY=""
NOTARY_PROFILE=""
KEEP_STAGING=0
SKIP_CLEAN=0

usage() {
  cat <<'EOF'
Usage: ./scripts/release-dmg.sh [options]

Build a macOS Release app bundle and package it into a DMG.

Default behavior:
  - Builds the app with xcodebuild
  - Creates a drag-to-Applications DMG
  - Does not sign or notarize unless you pass signing options

Important:
  Unsigned DMGs are fine for local testing, but customer distribution usually
  requires an Apple Developer account, a Developer ID Application certificate,
  and notarization.

Options:
  --project PATH           Xcode project path (default: TranscribeMe.xcodeproj)
  --scheme NAME            Xcode scheme (default: TranscribeMe)
  --configuration NAME     Build configuration (default: Release)
  --derived-data PATH      DerivedData path (default: build)
  --output-dir PATH        Output directory for the DMG (default: dist)
  --info-plist PATH        Info.plist used to read the version
  --app-name NAME          App bundle name (default: TranscribeMe)
  --volume-name NAME       DMG volume name (default: TranscribeMe)
  --identity NAME          Developer ID Application identity to sign with
  --notary-profile NAME    notarytool keychain profile for notarization
  --keep-staging           Keep the temporary DMG staging directory
  --skip-clean             Skip xcodebuild clean
  -h, --help               Show this help

Examples:
  ./scripts/release-dmg.sh
  ./scripts/release-dmg.sh \
    --identity "Developer ID Application: Your Name (TEAMID1234)" \
    --notary-profile "AC_NOTARY"
EOF
}

log() {
  printf '==> %s\n' "$1"
}

fail() {
  printf 'Error: %s\n' "$1" >&2
  exit 1
}

resolve_path() {
  local path="$1"

  if [[ "$path" = /* ]]; then
    printf '%s\n' "$path"
  else
    printf '%s\n' "$ROOT_DIR/$path"
  fi
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --project)
      PROJECT_PATH="$2"
      shift 2
      ;;
    --scheme)
      SCHEME="$2"
      shift 2
      ;;
    --configuration)
      CONFIGURATION="$2"
      shift 2
      ;;
    --derived-data)
      DERIVED_DATA="$2"
      shift 2
      ;;
    --output-dir)
      OUTPUT_DIR="$2"
      shift 2
      ;;
    --info-plist)
      INFO_PLIST="$2"
      shift 2
      ;;
    --app-name)
      APP_NAME="$2"
      shift 2
      ;;
    --volume-name)
      VOLUME_NAME="$2"
      shift 2
      ;;
    --identity)
      IDENTITY="$2"
      shift 2
      ;;
    --notary-profile)
      NOTARY_PROFILE="$2"
      shift 2
      ;;
    --keep-staging)
      KEEP_STAGING=1
      shift
      ;;
    --skip-clean)
      SKIP_CLEAN=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      fail "Unknown option: $1"
      ;;
  esac
done

if [[ -n "$NOTARY_PROFILE" && -z "$IDENTITY" ]]; then
  fail "--notary-profile requires --identity"
fi

PROJECT_PATH="$(resolve_path "$PROJECT_PATH")"
DERIVED_DATA="$(resolve_path "$DERIVED_DATA")"
OUTPUT_DIR="$(resolve_path "$OUTPUT_DIR")"
INFO_PLIST="$(resolve_path "$INFO_PLIST")"

[[ -e "$PROJECT_PATH" ]] || fail "Project not found at $PROJECT_PATH"
[[ -f "$INFO_PLIST" ]] || fail "Info.plist not found at $INFO_PLIST"

mkdir -p "$OUTPUT_DIR"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$INFO_PLIST" 2>/dev/null || true)"
if [[ -z "$VERSION" ]]; then
  VERSION="$(date '+%Y.%m.%d-%H%M%S')"
fi

SAFE_APP_NAME="${APP_NAME// /-}"
APP_PATH="$DERIVED_DATA/Build/Products/$CONFIGURATION/$APP_NAME.app"
DMG_PATH="$OUTPUT_DIR/$SAFE_APP_NAME-$VERSION.dmg"
STAGE_DIR="$OUTPUT_DIR/.dmg-stage-$SAFE_APP_NAME"
APP_ZIP="$OUTPUT_DIR/.notary-$SAFE_APP_NAME-$VERSION.zip"

cleanup() {
  rm -f "$APP_ZIP"
  if [[ "$KEEP_STAGING" -eq 0 ]]; then
    rm -rf "$STAGE_DIR"
  fi
}

trap cleanup EXIT

sign_path() {
  local path="$1"

  [[ -e "$path" ]] || return 0

  log "Signing $(basename "$path")"
  codesign --force --timestamp --options runtime --sign "$IDENTITY" "$path"
}

notarize_app() {
  log "Submitting app for notarization"
  rm -f "$APP_ZIP"
  ditto -c -k --keepParent "$APP_PATH" "$APP_ZIP"
  xcrun notarytool submit "$APP_ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$APP_PATH"
}

notarize_dmg() {
  log "Submitting DMG for notarization"
  xcrun notarytool submit "$DMG_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$DMG_PATH"
}

log "Building $APP_NAME $VERSION"

BUILD_ARGS=(
  -project "$PROJECT_PATH"
  -scheme "$SCHEME"
  -configuration "$CONFIGURATION"
  -derivedDataPath "$DERIVED_DATA"
)

if [[ "$SKIP_CLEAN" -eq 0 ]]; then
  xcodebuild "${BUILD_ARGS[@]}" clean build
else
  xcodebuild "${BUILD_ARGS[@]}" build
fi

[[ -d "$APP_PATH" ]] || fail "Built app not found at $APP_PATH"

if [[ -n "$IDENTITY" ]]; then
  sign_path "$APP_PATH/Contents/Resources/whisper-cli"
  sign_path "$APP_PATH"
  log "Verifying app signature"
  codesign --verify --deep --strict --verbose=2 "$APP_PATH"

  if [[ -n "$NOTARY_PROFILE" ]]; then
    notarize_app
  fi
fi

log "Preparing DMG staging folder"
rm -rf "$STAGE_DIR"
mkdir -p "$STAGE_DIR"
cp -R "$APP_PATH" "$STAGE_DIR/"
ln -s /Applications "$STAGE_DIR/Applications"

log "Creating DMG"
rm -f "$DMG_PATH"
hdiutil create -volname "$VOLUME_NAME" -srcfolder "$STAGE_DIR" -ov -format UDZO "$DMG_PATH"

if [[ -n "$IDENTITY" ]]; then
  log "Signing DMG"
  codesign --force --timestamp --sign "$IDENTITY" "$DMG_PATH"

  if [[ -n "$NOTARY_PROFILE" ]]; then
    notarize_dmg
    log "Verifying DMG with Gatekeeper"
    spctl --assess --type open --context context:primary-signature --verbose=4 "$DMG_PATH"
  fi
fi

printf '\nCreated DMG: %s\n' "$DMG_PATH"

if [[ -z "$IDENTITY" ]]; then
  printf 'Note: This DMG is unsigned. macOS will likely warn customers when they open it.\n'
elif [[ -z "$NOTARY_PROFILE" ]]; then
  printf 'Note: The DMG is signed but not notarized. macOS may still warn customers.\n'
else
  printf 'Note: The DMG is signed, notarized, and stapled.\n'
fi
