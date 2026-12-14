#!/usr/bin/env bash
# Construit l'app puis l'installe dans /Applications et la lance.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILT="$ROOT_DIR/dist/Notchord.app"
INSTALLED="/Applications/Notchord.app"

# Une application homonyme ne doit jamais être supprimée ou arrêtée.
if [[ -e "$INSTALLED" || -L "$INSTALLED" ]]; then
  identifier="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$INSTALLED/Contents/Info.plist" 2>/dev/null || true)"
  if [[ -L "$INSTALLED" || "$identifier" != "com.local.notchord" ]]; then
    echo "Installation refusée. Une autre application occupe $INSTALLED." >&2
    exit 1
  fi
fi

"$ROOT_DIR/scripts/build-app.sh"

# Copier et vérifier avant de toucher à la version installée. Les renommages
# restent sur le volume de destination, même si les sources sont sur un autre.
stage="$(mktemp -d "/Applications/.notchord.XXXXXXXX")"
cleanup() {
  if [[ -d "$stage/previous" && ! -e "$INSTALLED" ]]; then
    mv "$stage/previous" "$INSTALLED" || return
  fi
  rm -rf "$stage"
}
trap cleanup EXIT
ditto "$BUILT" "$stage/Notchord.app"
codesign --verify --deep --strict "$stage/Notchord.app"

if [[ -d "$INSTALLED" ]]; then
  executable="$INSTALLED/Contents/MacOS/Notchord"
  while read -r pid path; do
    if [[ "$path" == "$executable" ]]; then
      kill "$pid" 2>/dev/null || true
      for _ in {1..20}; do
        kill -0 "$pid" 2>/dev/null || break
        sleep 0.1
      done
      if kill -0 "$pid" 2>/dev/null; then
        echo "Notchord ne s'est pas arrêté. Installation annulée." >&2
        exit 1
      fi
    fi
  done < <(ps -ax -o pid=,comm=)
  mv "$INSTALLED" "$stage/previous"
fi
mv "$stage/Notchord.app" "$INSTALLED"
if ! open "$INSTALLED"; then
  mv "$INSTALLED" "$stage/Notchord.app"
  exit 1
fi

# Garder une seule copie pour Spotlight et l'ouverture à la connexion.
rm -rf "$BUILT"
echo "Installed and launched: $INSTALLED"
