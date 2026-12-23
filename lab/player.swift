// Lab player with hostile metadata: player <mode> [seconds]
import AppKit
import MediaPlayer
let mode = CommandLine.arguments[1]
let seconds = Double(CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "10")!
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let c = MPNowPlayingInfoCenter.default()
let cc = MPRemoteCommandCenter.shared()
for x in [cc.playCommand, cc.pauseCommand, cc.nextTrackCommand, cc.previousTrackCommand] { x.addTarget { e in print("got", e.command == cc.nextTrackCommand ? "next" : "other"); fflush(stdout); return .success } }
func art(_ side: CGFloat) -> MPMediaItemArtwork {
  let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { r in
    NSGradient(starting: .systemPink, ending: .systemBlue)?.draw(in: r, angle: 40); return true }
  return MPMediaItemArtwork(boundsSize: image.size) { _ in image }
}
var title: String = "Plain"
var side: CGFloat = 600
switch mode {
case "surrogate": title = NSString(characters: [0x43, 0x75, 0x74, 0x20, 0xD83D], length: 5) as String
case "long": title = String(repeating: "Wide title ", count: 300)
case "multiline": title = "First line of a post\nSecond line of the post\n\nThird"
case "arabic": title = "هذه هي البداية ثم يأتي عنوان طويل جدا للأغنية لا يتسع له المكان المخصص للعنوان وهذه هي النهاية"
case "mixed": title = "البداية أغنية طويلة جدا لا يتسع لها المكان (Official Video) النهاية"
case "newline": title = "\n"
case "indented": title = "\n      Song name\n    "
case "arabic-english": title = "عمرو دياب - Tamally Maak (Official Music Video) [HD Remastered]"
case "english-arabic": title = "Fairuz - نسم علينا الهوى من مفرق الوادي يا هوا"
case "big": side = 3000
default: break
}
let begin = Date()
func publish(_ t: String) {
  c.nowPlayingInfo = [MPMediaItemPropertyTitle: t, MPMediaItemPropertyArtist: "Artist", MPMediaItemPropertyPlaybackDuration: 200.0,
    MPNowPlayingInfoPropertyElapsedPlaybackTime: Date().timeIntervalSince(begin), MPNowPlayingInfoPropertyPlaybackRate: 1.0]
    .merging(mode == "storm" ? [:] : [MPMediaItemPropertyArtwork: art(side)]) { a, _ in a }
  c.playbackState = .playing
}
publish("Before")
if mode == "storm" {
  Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { _ in publish(Date().timeIntervalSince(begin) > 4 ? "After" : "Before") }
} else {
  DispatchQueue.main.asyncAfter(deadline: .now() + 2) { publish(title) }
}
DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { exit(0) }
app.run()
