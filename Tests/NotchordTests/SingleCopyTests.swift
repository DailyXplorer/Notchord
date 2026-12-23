import Foundation
import Testing

@testable import Notchord

@MainActor
struct SingleCopyTests {
  private let start = Date(timeIntervalSince1970: 1_000_000)

  /// Each copy looks at the others and quits if one of them started first.
  @Test func oneOfThreeCopiesStartedTogetherRemains() {
    let copies: [(date: Date?, pid: pid_t)] = [(start, 30), (start.addingTimeInterval(0.1), 10), (start, 20)]
    let remaining = copies.filter { this in
      !copies.contains { $0.pid != this.pid && AppDelegate.startedFirst($0, before: this) }
    }
    #expect(remaining.map(\.pid) == [20])
  }

  @Test func aCopyWithoutADateGivesWay() {
    #expect(AppDelegate.startedFirst((start, 10), before: (nil, 20)))
    #expect(AppDelegate.startedFirst((nil, 10), before: (start, 20)))
  }
}
