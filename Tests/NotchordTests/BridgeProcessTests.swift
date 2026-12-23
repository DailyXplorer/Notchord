import Foundation
import NotchordCore
import Testing

@testable import Notchord

/// Run a shell script in place of Perl.
@MainActor
struct BridgeProcessTests {
  private func run(_ script: String, shell: String = "/bin/sh", for seconds: Double) async throws -> [BridgeEvent] {
    let bridge = NowPlayingBridge { (shell, ["-c", script]) }
    var events: [BridgeEvent] = []
    bridge.onEvent = { events.append($0) }
    bridge.start()
    try await Task.sleep(for: .seconds(seconds))
    bridge.stop()
    return events
  }

  @Test func aBridgeThatQuitsAfterEachReportRestartsLessAndLessOften() async throws {
    let script = #"echo '{"type":"nowPlaying","title":"A"}'; sleep 0.2"#
    let reports = try await run(script, for: 5).filter { $0 != .idle }
    // Launches start after about 0, 1, 3, and 8 seconds.
    #expect(reports.count == 3)
  }

  @Test func aBridgeThatCannotStartIsRetried() async throws {
    let failures = try await run("", shell: "/not/installed", for: 2).filter { $0 != .idle }
    // Launches fail after about 0, 1, and 3 seconds.
    #expect(failures.count == 2)
  }

  @Test func theUsersPerlOptionsDoNotReachTheBridge() async throws {
    setenv("PERL5OPT", "-MNotInstalled", 1)
    defer { unsetenv("PERL5OPT") }
    let events = try await run(#"echo "{\"type\":\"failure\",\"reason\":\"$PERL5OPT$HOME\"}"; sleep 9"#, for: 1)
    #expect(events == [.failure(ProcessInfo.processInfo.environment["HOME"] ?? "")])
  }
}
