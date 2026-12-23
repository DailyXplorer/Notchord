# Notchord

Control music and video from your Mac's notch. Hover over the notch to see what's playing, skip a track, or jump to a different part of a song.

<p align="center">
  <img src="docs/compact.png" width="48%" alt="Compact view while Ocean trip plays, with the cover on the left and blue bars on the right">
  <img src="docs/compact-paused.png" width="48%" alt="Compact view with dimmed artwork and still bars while Moonlight No. 1 is paused">
  <br>
  <img src="docs/expanded.png" width="48%" alt="Ocean trip by zero-project playing at 1:48, with the pause button visible">
  <img src="docs/expanded-paused.png" width="48%" alt="Moonlight No. 1 by zero-project paused at 2:52, with the play button visible">
</p>

Notchord shows the active player reported by macOS, including browser tabs and voice messages. The player stays at the physical notch while you swipe between desktops, and hides while an app is in full screen. If no display has a notch, it sits in the middle of the main display's menu bar.

## Install

You need macOS 14 or later. Download `Notchord.zip` from the [latest release](https://github.com/DailyXplorer/Notchord/releases/latest), open it, and move Notchord to the Applications folder.

Apple has not notarized the download, so macOS refuses to open it and suggests moving it to the Trash. If you trust this repository, run this command after each download, then open Notchord. It skips Apple's malware check for this app only.

```bash
xattr -dr com.apple.quarantine /Applications/Notchord.app
```

Start playing a song or video to see the panel. Notchord has no Dock or menu bar icon. To quit it, right-click the panel, or open Notchord again to get the same menu. Quit it before you replace it with a new version.

### Install from source

You need Xcode with Swift 6. Run this command from the repository root.

```bash
./scripts/install.sh
```

The script builds and signs Notchord, installs it in `/Applications`, and launches it.

To build without installing, run `./scripts/build-app.sh`. You'll find the app in `dist/Notchord.app`. Both scripts use an Apple Development certificate if one is available. Otherwise, they sign the app ad hoc. To force ad hoc signing, set `NOTCHORD_SIGN_IDENTITY=-` before the command.

To publish a release, set the version in [Info.plist](Support/Info.plist) and push a matching tag, such as `v1.0.0`, or publish a release with that tag on GitHub. GitHub Actions tests and builds the app for Apple silicon and Intel, then adds the download to the release.

## Controls

| Gesture | Result |
| --- | --- |
| Hover over the notch for 0.15 seconds | Show the title, progress bar, and playback controls |
| Move the pointer away | Collapse the panel |
| Click or drag the progress bar | Seek if the player reports a duration |
| Swipe left or right over the panel with two fingers | Play the next or previous track |
| Click the cover in the expanded panel | Open the source app |
| Right-click or Control-click the panel | Toggle **Hide in Full Screen** or **Open at Login**, or quit Notchord |
| Reopen Notchord in Finder or Spotlight | Open the same menu even when the panel is hidden |

A title that does not fit scrolls, unless it is as long as a whole post. If **Reduce motion** is on in System Settings, long titles are cut, the bars stay still, and the panel fades between its two sizes.

With VoiceOver, press the compact view to open the panel. The progress bar works as a slider, and the **Hide the playback controls** action closes the panel.

When you pause playback, the bars stop moving and the compact view dims. After one minute of continuous pause, the panel hides even if the pointer is over it. Only resumed playback can bring it back. A paused session reported when Notchord starts stays hidden.

## Privacy and player support

Notchord processes playback information on your Mac. It keeps no listening history and never downloads cover art. The bars reflect playback state without recording audio. If the player omits the cover, Notchord shows a music note.

Browsers such as Helium and Lithium work without an extension or a site identifier. Notchord does not inspect tabs. A player that omits the track title can appear as **Untitled media**.

Available controls depend on the player. If the active player changes just before a click, Notchord can ignore the command to avoid controlling the wrong app. Some web players report a pause while the track keeps advancing. Notchord compares positions for the same track and player. Without a confirming update within two seconds, it shows the track as paused.

Notchord uses MediaRemote, a private macOS framework. Notchord runs its Objective-C bridge in `/usr/bin/perl` and exchanges messages over two local pipes. A macOS update can break this integration. Reopen Notchord to check the menu for bridge errors.

To keep the player in place during desktop transitions, Notchord uses the private SkyLight framework to put its window on a separate layer. If the required functions are unavailable, the panel still appears on all desktops but may briefly disappear during a swipe. SkyLight also reports whether a desktop holds a full-screen app. Without that function, the panel stays visible in full screen.

## Tests

```bash
./scripts/test.sh
```

The test suite checks the Objective-C bridge with simulated player responses, then runs the Swift tests for playback, gestures, and controls. It leaves your active player alone. GitHub Actions runs the same script and builds the app for each pull request.

For manual testing, the [silent test player](scripts/fake-player.swift) publishes a Now Playing session to macOS. It can simulate large covers, brief session dropouts, and incorrect pause reports.

To check the Spaces animation, swipe slowly between two desktops during playback. Hold the gesture halfway, reverse it, then complete a swipe in each direction. The cover and playback bars should stay on either side of the camera while the desktops move underneath.

To record the panel animations, quit Notchord first. The recording includes the surrounding desktop. Check the video before sharing it.

```bash
NOTCHORD_CAPTURE=/tmp/notchord.mov swift test --filter NotchAnimationCapture
```

## Source layout

- [NotchordCore](Sources/NotchordCore) decodes bridge messages, tracks panel state, and detects playback.
- [Notchord](Sources/Notchord) contains the SwiftUI views, AppKit window, and bridge launcher.
- [NowPlayingBridge](Sources/NowPlayingBridge/bridge.m) receives playback notifications and sends player commands.

## Licenses and credits

The original code uses the [MIT license](LICENSE). The app bundles [Libre Franklin](Support/Licenses/LibreFranklin-OFL.txt) and [Hubot Sans](Support/Licenses/HubotSans-OFL.txt) under the SIL Open Font License 1.1 and [Phosphor Icons](Support/Licenses/Phosphor-MIT.txt) under the MIT license.

The screenshots show two tracks by zero-project. Notchord scales the covers and rounds their corners. Each pair of screenshots uses the same license as its cover.

| Track | Original artwork by zero-project | Screenshot license |
| --- | --- | --- |
| [Ocean trip](https://www.zero-project.gr/music/albums/e-world/) | [e-world](https://commons.wikimedia.org/wiki/File:Zero-project_-_e-world.jpg) | [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/) |
| [Moonlight No. 1](https://www.zero-project.gr/music/albums/untold-stories-of-a-dying-moon/) | [Untold stories of a dying moon](https://commons.wikimedia.org/wiki/File:Untold_stories_of_a_dying_moon_front_cover.jpg) | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) |
