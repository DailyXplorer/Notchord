#!/usr/bin/env bash
# Package and sign the Swift executable, Now Playing bridge, fonts, and icons in dist/Notchord.app.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="Notchord"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
FRAMEWORKS_DIR="$CONTENTS_DIR/Frameworks"
BRIDGE="$FRAMEWORKS_DIR/libNowPlayingBridge.dylib"

# Build for this Mac only, unless NOTCHORD_ARCHS lists other architectures.
build=(swift build --package-path "$ROOT_DIR" -c release)
for arch in ${NOTCHORD_ARCHS:-}; do build+=(--arch "$arch"); done

echo "Building $APP_NAME (release)..."
"${build[@]}"
BIN_PATH="$("${build[@]}" --show-bin-path)"

rm -rf "$APP_BUNDLE"
mkdir -p "$CONTENTS_DIR/MacOS" "$RESOURCES_DIR/Fonts" "$FRAMEWORKS_DIR"

cp "$BIN_PATH/$APP_NAME" "$CONTENTS_DIR/MacOS/$APP_NAME"
cp "$ROOT_DIR/Support/Info.plist" "$CONTENTS_DIR/Info.plist"

# The system Perl interpreter loads the bridge separately. Build both architectures so the library
# matches the host process.
xcrun clang -dynamiclib -O2 -fobjc-arc \
  -arch arm64 -arch x86_64 -mmacosx-version-min=14.0 \
  -framework Foundation \
  "$ROOT_DIR/Sources/NowPlayingBridge/bridge.m" -o "$BRIDGE"

# Ship each variable font with its SIL Open Font License.
cp "$ROOT_DIR/Support/Fonts/"*.ttf "$RESOURCES_DIR/Fonts/"
cp -R "$ROOT_DIR/Support/Licenses" "$RESOURCES_DIR/Licenses"
cp "$ROOT_DIR/LICENSE" "$RESOURCES_DIR/Licenses/Notchord-MIT.txt"

# Compile the Phosphor icons and the app icon into Assets.car and AppIcon.icns.
asset_plist="$(mktemp "${TMPDIR:-/tmp}/notchord-assets-plist.XXXXXX")"
trap 'rm -f "$asset_plist"' EXIT
xcrun actool "$ROOT_DIR/Support/Assets.xcassets" \
  --compile "$RESOURCES_DIR" \
  --app-icon AppIcon \
  --platform macosx \
  --minimum-deployment-target 14.0 \
  --output-partial-info-plist "$asset_plist" \
  --output-format human-readable-text >/dev/null

# Prefer an Apple Development identity to keep the login item registered across builds. Fall back to
# ad hoc signing unless NOTCHORD_SIGN_IDENTITY specifies an identity.
SIGN_IDENTITY="${NOTCHORD_SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/"Apple Development:/ && !found { print $2; found=1 }')}"
if [[ -z "$SIGN_IDENTITY" ]]; then
  echo "No \"Apple Development\" identity found: ad-hoc signing."
  SIGN_IDENTITY="-"
fi

# Skip the network timestamp for local builds.
codesign --force --timestamp=none --sign "$SIGN_IDENTITY" "$BRIDGE"
codesign --force --options runtime --timestamp=none --sign "$SIGN_IDENTITY" "$APP_BUNDLE"
codesign --verify --strict "$APP_BUNDLE"

echo "Built bundle: $APP_BUNDLE"
