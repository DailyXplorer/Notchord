import CryptoKit
import Foundation
import Testing

@testable import Notchord

@MainActor
struct LithiumSiteTests {
  @Test func socketReceivesChangesOnlyFromTheExpectedProcess() async throws {
    let receiver = LithiumSiteReceiver()
    defer { receiver.stop() }
    let site = LithiumSite(host: "music.example.com", titleHash: Data(SHA256.hash(data: Data("Track".utf8))))
    let message = try JSONEncoder().encode(site)
    var changes = 0
    receiver.onChange = { changes += 1 }
    receiver.start(browserPID: getpid())
    try sendReport(message)
    for _ in 0..<100 where changes == 0 { try await Task.sleep(for: .milliseconds(10)) }
    #expect(receiver.site?.website(for: "Track") == "music.example.com")
    #expect(receiver.site?.website(for: "Voice message") == nil)
    try sendReport(Data("null".utf8))
    for _ in 0..<100 where changes == 1 { try await Task.sleep(for: .milliseconds(10)) }
    #expect(receiver.site == nil)
    #expect(changes == 2)

    receiver.start(browserPID: getpid() + 1)
    try sendReport(message, rejected: true)
    try await Task.sleep(for: .milliseconds(150))
    #expect(receiver.site == nil)
    #expect(changes == 2)
  }

  /// Act as the browser over the real socket so queue isolation and EOF handling are exercised.
  private func sendReport(_ data: Data, rejected: Bool = false) throws {
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    try #require(fd >= 0)
    defer { close(fd) }
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
    let path = "/tmp/notchord-\(getuid())-\(getpid()).sock"
    withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
    let connected = withUnsafePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t($0.pointee.sa_len)) }
    }
    try #require(connected == 0)
    var enabled: Int32 = 1
    _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &enabled, socklen_t(MemoryLayout.size(ofValue: enabled)))
    let sent = data.withUnsafeBytes { send(fd, $0.baseAddress, $0.count, 0) }
    if rejected && sent == -1 && (errno == EPIPE || errno == ECONNRESET) { return }
    try #require(sent == data.count)
    // Keep both process identities available until the receiver accepts the connection.
    _ = shutdown(fd, SHUT_WR)
    var wait = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
    #expect(poll(&wait, 1, 500) > 0)
  }
}
