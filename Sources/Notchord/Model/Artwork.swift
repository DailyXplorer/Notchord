import AppKit
import ImageIO
import SwiftUI

/// Pochette prête à afficher : une vignette décodée une seule fois, et la
/// couleur qu'elle donne à l'égaliseur.
struct Artwork {
  let id: String
  let image: CGImage
  let tint: Color

  /// Côté de la vignette, en pixels. La plus grande pochette affichée fait
  /// 52 pt, soit 104 px en Retina : 192 px laisse de la marge sans garder en
  /// mémoire l'image d'origine (souvent 600 px et plus, plusieurs Mo décodés).
  private static let thumbnailPixelSize = 192

  init?(id: String, data: Data) {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: Self.thumbnailPixelSize,
    ]
    guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
    self.id = id
    self.image = image
    self.tint = Self.tint(of: image)
  }

  /// Couleur moyenne de l'image, éclaircie pour rester lisible sur le noir de
  /// l'encoche même quand la pochette est sombre.
  private static func tint(of image: CGImage) -> Color {
    var pixel = [UInt8](repeating: 0, count: 4)
    let drawn = pixel.withUnsafeMutableBytes { buffer -> Bool in
      guard
        let context = CGContext(
          data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return false }
      // Réduire toute l'image dans un pixel en fait la moyenne.
      context.interpolationQuality = .medium
      context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
      return true
    }
    guard drawn else { return .white }
    let average = NSColor(
      deviceRed: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255, blue: CGFloat(pixel[2]) / 255, alpha: 1)
    // Teinte conservée, mais pastel : une couleur saturée (un bleu profond,
    // par exemple) reste sombre à l'œil sur du noir, même à pleine luminosité.
    return Color(
      hue: average.hueComponent,
      saturation: min(0.55, average.saturationComponent),
      brightness: max(0.95, average.brightnessComponent))
  }
}
