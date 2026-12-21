import Foundation
import Testing

@testable import Notchord

@MainActor
struct CommandPipeTests {
  /// Without protection, the signal ends the whole test process.
  @Test func writingToABridgeThatQuitThrows() throws {
    let pipe = NowPlayingBridge.commandPipe()
    try pipe.fileHandleForReading.close()
    #expect(throws: (any Error).self) { try pipe.fileHandleForWriting.write(contentsOf: Data("17 pause\n".utf8)) }
  }
}
