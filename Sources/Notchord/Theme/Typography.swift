import CoreText
import SwiftUI

/// ATSApplicationFontsPath registers both variable fonts from the app bundle.
enum Typography {
  /// Libre Franklin for track titles.
  static func title(_ size: CGFloat, weight: CGFloat = 600) -> Font {
    font(family: "Libre Franklin", size: size, axes: [.weight: weight])
  }

  /// Hubot Sans defaults to its narrowest width of 75. Use 108 for body text.
  static func text(_ size: CGFloat, weight: CGFloat = 400) -> Font {
    font(family: "Hubot Sans", size: size, axes: [.weight: weight, .width: 108])
  }

  /// OpenType variation axes for weight and width.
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
    // Core Text falls back to a system font when running outside the app bundle.
    return Font(CTFontCreateWithFontDescriptor(descriptor, size, nil))
  }
}
