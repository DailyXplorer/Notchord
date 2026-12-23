// Lab: facts about Foundation, ImageIO and Core Animation that the audit relies on.
import AppKit
import SwiftUI
import ImageIO
import UniformTypeIdentifiers

func ms(_ f: () -> Void) -> Double { let s = DispatchTime.now().uptimeNanoseconds; f(); return Double(DispatchTime.now().uptimeNanoseconds - s) / 1e6 }

@MainActor func run() {
  // Lone surrogate
  let lone = NSString(characters: [0x41, 0xD83D], length: 2)
  print("lone utf8-convertible:", lone.canBeConverted(to: String.Encoding.utf8.rawValue))
  let swiftLone = String(utf16CodeUnits: [0x41, 0xD83D], count: 2)
  _ = swiftLone
  // Cover cost
  for side in [600, 1500, 3000] {
    let space = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    var rng = SystemRandomNumberGenerator()
    for _ in 0..<4000 {
      ctx.setFillColor(red: .random(in: 0...1, using: &rng), green: .random(in: 0...1), blue: .random(in: 0...1), alpha: 0.5)
      ctx.fill(CGRect(x: .random(in: 0...CGFloat(side)), y: .random(in: 0...CGFloat(side)), width: CGFloat(side) / 9, height: CGFloat(side) / 11))
    }
    let img = ctx.makeImage()!
    for type in [UTType.jpeg, .png, .tiff] {
      let out = NSMutableData()
      let dest = CGImageDestinationCreateWithData(out, type.identifier as CFString, 1, nil)!
      CGImageDestinationAddImage(dest, img, nil); CGImageDestinationFinalize(dest)
      let line = Data("{\"type\":\"nowPlaying\",\"title\":\"x\",\"artwork\":\"\((out as Data).base64EncodedString())\"}".utf8)
      struct W: Decodable { var type: String; var title: String; var artwork: String }
      var data = Data()
      let j = ms { let w = try! JSONDecoder().decode(W.self, from: line); data = Data(base64Encoded: w.artwork)! }
      let t = ms {
        let s = CGImageSourceCreateWithData(data as CFData, nil)!
        _ = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 192] as CFDictionary)!
      }
      print(String(format: "cover %d %@ bytes=%d json+base64=%.1fms thumbnail=%.1fms", side, type.identifier, out.length, j, t))
    }
  }
  // Long titles
  for n in [100, 300, 600, 1000, 2000, 5000] {
    let text = String(repeating: "Wide title ", count: n / 11 + 1)
    var image: CGImage?
    let t = ms {
      let r = ImageRenderer(content: Text(text).font(.system(size: 15, weight: .semibold)).lineLimit(1).fixedSize())
      r.scale = 2
      image = r.cgImage
    }
    print("title \(n): image \(image?.width ?? -1)x\(image?.height ?? -1) in \(String(format: "%.0f", t))ms")
  }
  let multi = ImageRenderer(content: Text("First line\nSecond line").font(.system(size: 15)).lineLimit(1).fixedSize())
  print("multiline size", multi.cgImage.map { "\($0.width)x\($0.height)" } ?? "nil")
}
MainActor.assumeIsolated { run() }
