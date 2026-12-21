import AppKit
import SwiftUI
import Testing

@testable import Notchord

@MainActor
struct TimeLabelTests {
  @Test(arguments: ["3:05", "-1:23:20", "-12:11:40"])
  func theLabelHasRoomForTheWholeTime(_ time: String) {
    let label = NSHostingView(rootView: TimeLabel(text: time, longest: time, alignment: .leading))
    let text = NSHostingView(
      rootView: Text(time).font(Typography.text(10.5, weight: 500)).monospacedDigit().fixedSize())
    #expect(label.fittingSize.width >= text.fittingSize.width)
  }
}
