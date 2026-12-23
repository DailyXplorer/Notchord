// Lab: which side does SwiftUI start a title from, and does Core Text agree?
import AppKit
import CoreText
import SwiftUI
func bytes(_ i: CGImage) -> (Int, Data) { (i.width, i.dataProvider!.data! as Data) }
@MainActor func picture(_ s: String) -> CGImage {
  let r = ImageRenderer(content: Text(s).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).lineLimit(1).fixedSize()); r.scale = 1
  return r.cgImage!
}
@MainActor func main() {
  let titles = ["Fairuz - نسم علينا الهوى من مفرق الوادي يا هوا", "عمرو دياب - Tamally Maak (Official Music Video) [HD Remastered]", "(Official) عنوان طويل", "123 عنوان (Live)", "🎵 عنوان - Live",
    "עומר אדם - Song Name In English Here For A Long Time", "هذه هي البداية ثم يأتي عنوان", "Song (Live) [HD]", "(Live) Song [HD]"]
  var bad = 0
  for t in titles {
    let ct = CTLineGetOffsetForStringIndex(CTLineCreateWithAttributedString(NSAttributedString(string: t)), 0, nil) > 0
    let plain = bytes(picture(t)), left = bytes(picture("\u{2066}" + t + "\u{2069}")), right = bytes(picture("\u{2067}" + t + "\u{2069}"))
    let swiftUI = plain == right && plain == left ? "same" : plain == right ? "right" : plain == left ? "left" : "neither"
    let agree = swiftUI == "same" || swiftUI == (ct ? "right" : "left"); if !agree { bad += 1 }
    print(agree ? "ok  " : "FAIL", "SwiftUI=\(swiftUI) CoreText=\(ct ? "right" : "left") widths \(plain.0) \(left.0) \(right.0)  \(t)")
  }
  exit(Int32(bad))
}
MainActor.assumeIsolated { main() }
