import AppKit
import ImageIO
import SwiftUI

/// Decode the cover once and reuse the thumbnail and its tint for both panel sizes.
struct Artwork {
  let id: String
  let image: CGImage
  let tint: Color

  /// The largest view needs 104 pixels at 2x. Keep some headroom without retaining a full-size
  /// image that can take several megabytes to decode.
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

  /// Brighten the average color so the bars stand out against the black panel.
  private static func tint(of image: CGImage) -> Color {
    var pixel = [UInt8](repeating: 0, count: 4)
    let drawn = pixel.withUnsafeMutableBytes { buffer -> Bool in
      guard
        let context = CGContext(
          data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return false }
      // Scaling to one pixel averages the image.
      context.interpolationQuality = .medium
      context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
      return true
    }
    guard drawn else { return .white }
    let average = NSColor(
      deviceRed: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255, blue: CGFloat(pixel[2]) / 255, alpha: 1)
    // Preserve the hue but reduce saturation. Deep colors can look dark even at full brightness.
    return Color(
      hue: average.hueComponent,
      saturation: min(0.55, average.saturationComponent),
      brightness: max(0.95, average.brightnessComponent))
  }
}
