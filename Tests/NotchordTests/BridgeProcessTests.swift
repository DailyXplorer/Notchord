import Foundation
import NotchordCore
import Testing

@testable import Notchord

/// Run a shell script in place of Perl.
@MainActor
struct BridgeProcessTests {
  private func run(_ script: String, for seconds: Double) async throws -> [BridgeEvent] {
    let bridge = NowPlayingBridge { ("/bin/sh", ["-c", script]) }
    var events: [BridgeEvent] = []
    bridge.onEvent = { events.append($0) }
    bridge.start()
    try await Task.sleep(for: .seconds(seconds))
    bridge.stop()
    return events
  }

  @Test func aBridgeThatQuitsAfterEachReportRestartsLessAndLessOften() async throws {
    let reports = try await run(#"echo '{"type":"nowPlaying","title":"A"}'"#, for: 5).filter { $0 != .idle }
    // Launches start after about 0, 1, 3, and 7 seconds.
    #expect(reports.count == 3)
  }

  @Test func theUsersPerlOptionsDoNotReachTheBridge() async throws {
    setenv("PERL5OPT", "-MNotInstalled", 1)
    defer { unsetenv("PERL5OPT") }
    let events = try await run(#"echo "{\"type\":\"failure\",\"reason\":\"$PERL5OPT$HOME\"}"; sleep 9"#, for: 1)
    #expect(events == [.failure(ProcessInfo.processInfo.environment["HOME"] ?? "")])
  }
}
