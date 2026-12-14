import CoreText
import SwiftUI

/// Les deux familles de l'app : Libre Franklin pour les titres, Hubot Sans
/// pour le texte. Ce sont des polices variables, livrées dans le bundle
/// (Support/Fonts) et enregistrées par `ATSApplicationFontsPath`.
enum Typography {
  /// Titres : Libre Franklin.
  static func title(_ size: CGFloat, weight: CGFloat = 600) -> Font {
    font(family: "Libre Franklin", size: size, axes: [.weight: weight])
  }

  /// Texte courant : Hubot Sans. Sa largeur par défaut est la plus condensée
  /// de l'axe (75) ; 108 lui redonne des proportions de texte normales.
  static func text(_ size: CGFloat, weight: CGFloat = 400) -> Font {
    font(family: "Hubot Sans", size: size, axes: [.weight: weight, .width: 108])
  }

  /// Identifiants OpenType des axes de variation ('wght', 'wdth').
  private enum Axis: Int {
    case weight = 0x7767_6874
    case width = 0x7764_7468
  }

  private static func font(family: String, size: CGFloat, axes: [Axis: CGFloat]) -> Font {
    let variations = Dictionary(uniqueKeysWithValues: axes.map { (NSNumber(value: $0.key.rawValue), NSNumber(value: Double($0.value))) })
    let descriptor = CTFontDescriptorCreateWithAttributes(
      [
        kCTFontFamilyNameAttribute: family,
        kCTFontVariationAttribute: variations,
      ] as CFDictionary)
    // Si la famille manque (app lancée hors de son bundle), CoreText retombe
    // seul sur une police système : le texte reste lisible.
    return Font(CTFontCreateWithFontDescriptor(descriptor, size, nil))
  }
}
