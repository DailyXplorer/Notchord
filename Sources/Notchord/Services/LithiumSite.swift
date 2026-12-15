import AppKit
import CryptoKit

/// WebKit can use a single GPU process for several tabs. Accept a host only for the track
/// that Lithium identified, regardless of which tab is in front.
struct LithiumSite: Codable, Equatable, Sendable {
  static let browserID = "app.lithium.browser"
  let host: String
  let titleHash: Data

  func website(for title: String) -> String? {
    let title = title.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
    return Data(SHA256.hash(data: Data(title.utf8))) == titleHash ? host : nil
  }
}

/// Listen only while Lithium owns the system player. The notification requests a fresh
/// snapshot if Notchord starts after the music. No browsing metadata is broadcast.
@MainActor
final class LithiumSiteReceiver {
  private var listener: DispatchSourceRead?
  private var browserPID: pid_t?
  private var session = UUID()
  private let path = "/tmp/notchord-\(getuid())-\(getpid()).sock"
  private(set) var site: LithiumSite?
  var onChange: (() -> Void)?

  func start(browserPID pid: pid_t) {
    guard pid != browserPID else { return }
    stop()
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { return }
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
    withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
    let bound = withUnsafePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t($0.pointee.sa_len)) }
    }
    guard bound == 0 else { close(fd); return }
    guard chmod(path, 0o600) == 0, listen(fd, 4) == 0, fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else {
      close(fd)
      unlink(path)
      return
    }

    let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: DispatchQueue(label: "LithiumSite"))
    // Both handlers run on the socket queue. Avoid inheriting the caller's MainActor isolation.
    source.setCancelHandler { @Sendable in close(fd) }
    source.setEventHandler { @Sendable [weak self, session] in
      guard let data = Self.receive(fd, from: pid) else { return }
      DispatchQueue.main.async {
        // A queued reply can outlive a session even if Lithium keeps the same PID.
        guard let self, self.session == session else { return }
        let message: LithiumSite?
        // JSON null explicitly clears a site when its tab closes or a private tab takes over.
        do { message = try JSONDecoder().decode(LithiumSite?.self, from: data) }
        catch { return }
        guard self.site != message else { return }
        self.site = message
        self.onChange?()
      }
    }
    browserPID = pid
    listener = source
    source.resume()
    DistributedNotificationCenter.default().postNotificationName(
      .init("com.local.notchord.requestMediaSite"), object: nil, userInfo: nil, deliverImmediately: true)
  }

  func stop() {
    guard let listener else { return }
    session = UUID()
    browserPID = nil
    listener.cancel()
    self.listener = nil
    site = nil
    unlink(path)
  }

  nonisolated private static func receive(_ fd: Int32, from expected: pid_t) -> Data? {
    let client = accept(fd, nil, nil)
    guard client >= 0 else { return nil }
    defer { close(client) }
    var pid: pid_t = 0
    var size = socklen_t(MemoryLayout.size(ofValue: pid))
    var timeout = timeval(tv_sec: 0, tv_usec: 100_000)
    guard fcntl(client, F_SETFL, 0) == 0,
      getsockopt(client, SOL_LOCAL, LOCAL_PEERPID, &pid, &size) == 0, pid == expected,
      setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout.size(ofValue: timeout))) == 0
    else { return nil }
    // Each connection carries one short JSON document followed by EOF.
    var bytes = [UInt8](repeating: 0, count: 1024)
    let count = recv(client, &bytes, bytes.count, MSG_WAITALL)
    guard count > 0, count < bytes.count else { return nil }
    return Data(bytes.prefix(count))
  }
}
