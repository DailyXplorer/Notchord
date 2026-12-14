#!/usr/bin/env bash
# Construit dist/Notchord.app : l'exécutable SwiftPM, le pont « now playing »,
# les polices et le catalogue d'icônes, le tout signé.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="Notchord"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
FRAMEWORKS_DIR="$CONTENTS_DIR/Frameworks"
BRIDGE="$FRAMEWORKS_DIR/libNowPlayingBridge.dylib"

echo "Building $APP_NAME (release)..."
swift build --package-path "$ROOT_DIR" -c release

BIN_PATH="$(swift build --package-path "$ROOT_DIR" -c release --show-bin-path)"

rm -rf "$APP_BUNDLE"
mkdir -p "$CONTENTS_DIR/MacOS" "$RESOURCES_DIR/Fonts" "$FRAMEWORKS_DIR"

cp "$BIN_PATH/$APP_NAME" "$CONTENTS_DIR/MacOS/$APP_NAME"
cp "$ROOT_DIR/Support/Info.plist" "$CONTENTS_DIR/Info.plist"

# Le pont est une bibliothèque à part : elle n'est pas liée à l'app mais
# chargée par /usr/bin/perl (voir Sources/NowPlayingBridge/bridge.m). Binaire
# universel, car elle doit avoir l'architecture du perl du système.
xcrun clang -dynamiclib -O2 -fobjc-arc \
  -arch arm64 -arch x86_64 -mmacosx-version-min=14.0 \
  -framework Foundation \
  "$ROOT_DIR/Sources/NowPlayingBridge/bridge.m" -o "$BRIDGE"

# Polices variables et leurs licences (SIL OFL : la licence accompagne la police).
cp "$ROOT_DIR/Support/Fonts/"*.ttf "$RESOURCES_DIR/Fonts/"
cp -R "$ROOT_DIR/Support/Licenses" "$RESOURCES_DIR/Licenses"
cp "$ROOT_DIR/LICENSE" "$RESOURCES_DIR/Licenses/Notchord-MIT.txt"

# Icônes Phosphor (scripts/sync-phosphor-icons.py) et icône de l'app
# (scripts/make-app-icon.swift) : actool écrit Assets.car et AppIcon.icns.
asset_plist="$(mktemp -t notchord-assets-plist)"
trap 'rm -f "$asset_plist"' EXIT
xcrun actool "$ROOT_DIR/Support/Assets.xcassets" \
  --compile "$RESOURCES_DIR" \
  --app-icon AppIcon \
  --platform macosx \
  --minimum-deployment-target 14.0 \
  --output-partial-info-plist "$asset_plist" \
  --output-format human-readable-text >/dev/null

# Signature. L'app ne demande aucune autorisation système (ni Accessibilité,
# ni Automatisation), donc une signature ad hoc suffit à la faire tourner. Un
# certificat « Apple Development » est préféré s'il existe : l'identité de
# l'app reste alors la même d'un build à l'autre, ce qui garde son inscription
# « Ouvrir à la connexion ». NOTCHORD_SIGN_IDENTITY force une autre identité.
SIGN_IDENTITY="${NOTCHORD_SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/"Apple Development:/ && !found { print $2; found=1 }')}"
if [[ -z "$SIGN_IDENTITY" ]]; then
  echo "No \"Apple Development\" identity found: ad-hoc signing."
  SIGN_IDENTITY="-"
fi

# Pas d'horodatage sécurisé : il demande le réseau et ne sert qu'à la notarisation.
codesign --force --timestamp=none --sign "$SIGN_IDENTITY" "$BRIDGE"
codesign --force --options runtime --timestamp=none --sign "$SIGN_IDENTITY" "$APP_BUNDLE"
codesign --verify --strict "$APP_BUNDLE"

echo "Built bundle: $APP_BUNDLE"
