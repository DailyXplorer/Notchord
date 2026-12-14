#!/usr/bin/env python3
"""Importe les icônes Phosphor utilisées par l'app et génère leur mapping Swift.

Un seul manifeste pilote les deux sorties : une icône nommée dans le code a
donc toujours son asset dans Support/Assets.xcassets (compilé dans le bundle
par scripts/build-app.sh) et sa constante dans
Sources/Notchord/Theme/PhosphorIcons.swift.

Phosphor Icons est sous licence MIT (github.com/phosphor-icons/core).

Usage : python3 scripts/sync-phosphor-icons.py
"""
import json
import shutil
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CATALOG = ROOT / "Support" / "Assets.xcassets"
SWIFT_OUT = ROOT / "Sources" / "Notchord" / "Theme" / "PhosphorIcons.swift"

# Version épinglée : relancer le script redonne exactement les mêmes dessins.
PHOSPHOR_REF = "v2.0.8"
RAW_URL = "https://raw.githubusercontent.com/phosphor-icons/core/{ref}/assets/{weight}/{file}.svg"

# Constante Swift -> (icône Phosphor, graisse).
ICONS = {
    "play": ("play", "fill"),
    "pause": ("pause", "fill"),
    "skipBack": ("skip-back", "fill"),
    "skipForward": ("skip-forward", "fill"),
    "musicNotes": ("music-notes", "fill"),
}


def asset_name(icon: str, weight: str) -> str:
    return f"ph-{icon}" if weight == "regular" else f"ph-{icon}-{weight}"


def source_file(icon: str, weight: str) -> str:
    return icon if weight == "regular" else f"{icon}-{weight}"


def main() -> None:
    CATALOG.mkdir(parents=True, exist_ok=True)
    (CATALOG / "Contents.json").write_text(
        json.dumps({"info": {"author": "xcode", "version": 1}}, indent=2) + "\n"
    )
    # Les imagesets ph-* sont entièrement dérivés du manifeste : on repart de
    # zéro pour qu'une icône retirée du manifeste disparaisse aussi du catalogue.
    for stale in CATALOG.glob("ph-*.imageset"):
        shutil.rmtree(stale)

    for icon, weight in sorted(set(ICONS.values())):
        name = asset_name(icon, weight)
        imageset = CATALOG / f"{name}.imageset"
        imageset.mkdir()
        url = RAW_URL.format(ref=PHOSPHOR_REF, weight=weight, file=source_file(icon, weight))
        with urllib.request.urlopen(url, timeout=30) as response:
            (imageset / f"{name}.svg").write_bytes(response.read())
        contents = {
            "images": [{"filename": f"{name}.svg", "idiom": "universal"}],
            "info": {"author": "xcode", "version": 1},
            # Template : l'icône prend la couleur de premier plan de la vue.
            # Vecteur conservé : net à toute taille et sur tout écran.
            "properties": {
                "preserves-vector-representation": True,
                "template-rendering-intent": "template",
            },
        }
        (imageset / "Contents.json").write_text(json.dumps(contents, indent=2) + "\n")
        print(f"  {name}")

    lines = [
        "// Généré par scripts/sync-phosphor-icons.py. Ne pas modifier : changer le",
        "// manifeste du script et le relancer.",
        "",
        "import SwiftUI",
        "",
        "/// Icônes Phosphor de l'app, servies par le catalogue d'assets du bundle.",
        "enum PhosphorIcon: String {",
    ]
    for constant, (icon, weight) in ICONS.items():
        lines.append(f'  case {constant} = "{asset_name(icon, weight)}"')
    lines += [
        "",
        "  var image: Image { Image(rawValue, bundle: .main) }",
        "}",
        "",
    ]
    SWIFT_OUT.parent.mkdir(parents=True, exist_ok=True)
    SWIFT_OUT.write_text("\n".join(lines))
    print(f"Wrote {SWIFT_OUT.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
