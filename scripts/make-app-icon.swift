// Dessine l'icône de l'app et écrit Support/Assets.xcassets/AppIcon.appiconset.
//
//     swift scripts/make-app-icon.swift
//
// L'icône est décrite ici plutôt que stockée comme un dessin : une encoche
// noire qui descend du bord haut, avec les barres de l'égaliseur dedans, sur
// la grille d'icône de macOS (carré arrondi de 824 px dans un canevas de 1024).
import AppKit
import SwiftUI

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let iconset = root.appendingPathComponent("Support/Assets.xcassets/AppIcon.appiconset")

let canvas: CGFloat = 1024
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let tileRadius: CGFloat = 185

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
  CGColor(
    srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
    blue: CGFloat(hex & 0xff) / 255, alpha: alpha)
}

/// Dessin maître, en 1024 px. Repère de Core Graphics : origine en bas à gauche.
func drawMaster(in context: CGContext) {
  let space = CGColorSpace(name: CGColorSpace.sRGB)!
  let tilePath = RoundedRectangle(cornerRadius: tileRadius, style: .continuous).path(in: tile).cgPath

  // Ombre portée de la grille macOS, sous le carré.
  context.saveGState()
  context.setShadow(offset: CGSize(width: 0, height: -10), blur: 22, color: color(0x000000, 0.3))
  context.addPath(tilePath)
  context.setFillColor(color(0x4a4ed6))
  context.fillPath()
  context.restoreGState()

  context.saveGState()
  context.addPath(tilePath)
  context.clip()

  // Fond : dégradé du bleu clair au violet profond, comme un fond d'écran.
  let background = CGGradient(
    colorsSpace: space, colors: [color(0x9db8ff), color(0x6a7cf5), color(0x3f37b8)] as CFArray,
    locations: [0, 0.5, 1])!
  context.drawLinearGradient(
    background, start: CGPoint(x: tile.midX, y: tile.maxY), end: CGPoint(x: tile.midX, y: tile.minY), options: [])
  // Halo doux en bas à gauche, pour que le fond ne soit pas plat.
  let glow = CGGradient(
    colorsSpace: space, colors: [color(0xc9a6ff, 0.55), color(0xc9a6ff, 0)] as CFArray, locations: [0, 1])!
  context.drawRadialGradient(
    glow, startCenter: CGPoint(x: tile.minX + 150, y: tile.minY + 120), startRadius: 0,
    endCenter: CGPoint(x: tile.minX + 150, y: tile.minY + 120), endRadius: 560, options: [])

  // Encoche : même silhouette que dans l'app, raccords concaves en haut.
  let notch = CGRect(x: tile.midX - 228, y: tile.maxY - 318, width: 456, height: 318)
  let ear: CGFloat = 38
  let corner: CGFloat = 96
  let path = CGMutablePath()
  path.move(to: CGPoint(x: notch.minX - ear, y: notch.maxY))
  path.addArc(tangent1End: CGPoint(x: notch.minX, y: notch.maxY), tangent2End: CGPoint(x: notch.minX, y: notch.maxY - ear), radius: ear)
  path.addArc(tangent1End: CGPoint(x: notch.minX, y: notch.minY), tangent2End: CGPoint(x: notch.minX + corner, y: notch.minY), radius: corner)
  path.addArc(tangent1End: CGPoint(x: notch.maxX, y: notch.minY), tangent2End: CGPoint(x: notch.maxX, y: notch.minY + corner), radius: corner)
  path.addArc(tangent1End: CGPoint(x: notch.maxX, y: notch.maxY), tangent2End: CGPoint(x: notch.maxX + ear, y: notch.maxY), radius: ear)
  path.closeSubpath()
  context.saveGState()
  context.setShadow(offset: CGSize(width: 0, height: -14), blur: 36, color: color(0x1a1466, 0.45))
  context.addPath(path)
  context.setFillColor(color(0x000000))
  context.fillPath()
  context.restoreGState()

  // Égaliseur : quatre barres aux bouts ronds, centrées dans l'encoche.
  let heights: [CGFloat] = [84, 164, 118, 62]
  let barWidth: CGFloat = 44
  let gap: CGFloat = 30
  let total = CGFloat(heights.count) * barWidth + CGFloat(heights.count - 1) * gap
  let centerY = notch.minY + notch.height / 2 - 6
  let bars = CGGradient(colorsSpace: space, colors: [color(0xffffff), color(0xbfd0ff)] as CFArray, locations: [0, 1])!
  for (index, height) in heights.enumerated() {
    let x = notch.midX - total / 2 + CGFloat(index) * (barWidth + gap)
    let bar = CGRect(x: x, y: centerY - height / 2, width: barWidth, height: height)
    context.saveGState()
    context.addPath(CGPath(roundedRect: bar, cornerWidth: barWidth / 2, cornerHeight: barWidth / 2, transform: nil))
    context.clip()
    context.drawLinearGradient(
      bars, start: CGPoint(x: bar.midX, y: bar.maxY), end: CGPoint(x: bar.midX, y: bar.minY), options: [])
    context.restoreGState()
  }
  context.restoreGState()

  // Liseré clair en haut du carré : le relief des icônes macOS.
  context.saveGState()
  context.addPath(tilePath)
  context.clip()
  context.addPath(RoundedRectangle(cornerRadius: tileRadius, style: .continuous).path(in: tile.insetBy(dx: 2, dy: 2)).cgPath)
  context.setStrokeColor(color(0xffffff, 0.22))
  context.setLineWidth(4)
  context.strokePath()
  context.restoreGState()
}

func makeContext(_ pixels: Int) -> CGContext {
  CGContext(
    data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
}

func png(_ image: CGImage) -> Data {
  NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
}

let master = makeContext(Int(canvas))
drawMaster(in: master)
let masterImage = master.makeImage()!

try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

// Tailles attendues par macOS : chaque taille en points, en 1x et en 2x.
var images: [[String: String]] = []
for points in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let pixels = points * scale
    let context = makeContext(pixels)
    context.interpolationQuality = .high
    context.draw(masterImage, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
    let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
    try png(context.makeImage()!).write(to: iconset.appendingPathComponent(name))
    images.append(["filename": name, "idiom": "mac", "scale": "\(scale)x", "size": "\(points)x\(points)"])
  }
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
  .write(to: iconset.appendingPathComponent("Contents.json"))
print("Wrote \(images.count) images to \(iconset.path)")
