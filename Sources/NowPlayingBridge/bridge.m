// Publish one JSON event per line on stdout and read player commands from stdin.
//
// On macOS 27.0.1, MRMediaRemoteGetNowPlayingInfo returned nil in the app but supplied data when
// the same bridge ran inside /usr/bin/perl. We tested with scripts/fake-player.swift.
//
// MediaRemote is private. Resolve symbols at runtime and report missing requirements to the app.
//
// MediaRemote notifications and stdin drive the bridge without polling.

#import <CommonCrypto/CommonDigest.h>
#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <math.h>

typedef void (*MRRegisterFn)(dispatch_queue_t);
typedef void (*MRGetInfoFn)(dispatch_queue_t, void (^)(NSDictionary *));
typedef void (*MRGetIsPlayingFn)(dispatch_queue_t, void (^)(Boolean));
typedef void (*MRGetClientFn)(dispatch_queue_t, void (^)(id));
typedef void (*MRGetPIDFn)(dispatch_queue_t, void (^)(int));
typedef pid_t (*ResponsiblePIDFn)(pid_t);
typedef NSString *(*MRClientStringFn)(id);
typedef Boolean (*MRSendCommandFn)(uint32_t, NSDictionary *);
typedef void (*MRSetElapsedFn)(double);

// Raw MRCommand values.
enum { kPlay = 0, kPause = 1, kNextTrack = 4, kPreviousTrack = 5 };

static MRGetInfoFn getInfo;
static MRGetIsPlayingFn getIsPlaying;
static MRGetClientFn getClient;
static MRGetPIDFn getPID;
static ResponsiblePIDFn responsiblePID;
static MRClientStringFn clientBundleID;
static MRClientStringFn clientParentBundleID;
static MRSendCommandFn sendCommand;
static MRSetElapsedFn setElapsed;

// Keep the previous message without its image bytes to suppress duplicate updates.
static NSDictionary *lastSent;
static BOOL emitScheduled;
// All four MediaRemote reads are asynchronous. A late reply must never replace a newer session.
static uint64_t revision;
// Zero means no pending dismissal. A generation counter prevents an old timeout from confirming a
// second disappearance after the session briefly returns.
static uint64_t pendingIdle;
static uint64_t idleCounter;

// macOS can drop a session between tracks. We observed gaps of 0.1 to 1 second with a silent
// player. Wait before reporting idle to avoid flicker.
static const int64_t kIdleConfirmationDelayMs = 1500;

static void writeLine(NSDictionary *object) {
  NSData *json = [NSJSONSerialization dataWithJSONObject:object options:0 error:nil];
  if (!json) return;
  NSMutableData *line = [json mutableCopy];
  [line appendBytes:"\n" length:1];
  const char *bytes = line.bytes;
  size_t remaining = line.length;
  while (remaining > 0) {
    ssize_t written = write(STDOUT_FILENO, bytes, remaining);
    // The app closed its end of the pipe, so the bridge can exit.
    if (written <= 0) exit(0);
    bytes += written;
    remaining -= (size_t)written;
  }
}

static NSString *fingerprint(NSData *data) {
  unsigned char digest[CC_SHA256_DIGEST_LENGTH];
  CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
  NSMutableString *hex = [NSMutableString stringWithCapacity:16];
  for (int i = 0; i < 8; i++) [hex appendFormat:@"%02x", digest[i]];
  return hex;
}

static id stringOrNull(id value) {
  return [value isKindOfClass:NSString.class] ? value : NSNull.null;
}

static id numberOrNull(id value) {
  // Live streams can have unbounded durations or unknown positions. NSJSONSerialization rejects NaN
  // and infinity.
  return [value isKindOfClass:NSNumber.class] && isfinite([value doubleValue]) ? value : NSNull.null;
}

// Use only page identifiers. An artwork URL or a stream on a shared CDN says nothing about
// which site the user is listening to. Keep paths and query strings out of the pipe.
static NSString *website(NSDictionary *info) {
  for (NSString *key in @[@"kMRMediaRemoteNowPlayingInfoWebpageURL",
                          @"kMRMediaRemoteNowPlayingInfoExternalContentIdentifier"]) {
    id value = info[key];
    NSURL *url = [value isKindOfClass:NSURL.class] ? value :
        [value isKindOfClass:NSString.class] ? [NSURL URLWithString:value] : nil;
    if (([url.scheme.lowercaseString isEqual:@"https"] || [url.scheme.lowercaseString isEqual:@"http"])
        && url.host.length) return url.host.lowercaseString;
  }
  return nil;
}

// Wake the app only when the state changes.
static void sendIfChanged(NSMutableDictionary *message, NSString *artworkBase64) {
  if ([message isEqualToDictionary:lastSent]) return;
  lastSent = [message copy];
  if (artworkBase64) message[@"artwork"] = artworkBase64;
  writeLine(message);
}

static void confirmIdle(uint64_t disappearance) {
  if (pendingIdle != disappearance) return;
  pendingIdle = 0;
  sendIfChanged([@{@"type" : @"idle"} mutableCopy], nil);
}

static void publish(NSDictionary *info, Boolean playing, id client, int pid) {
  NSString *title = info[@"kMRMediaRemoteNowPlayingInfoTitle"];
  if (![title isKindOfClass:NSString.class] || title.length == 0) {
    // WebKit can hide the title and cover while still accepting commands. Keep pause available
    // without exposing page details.
    BOOL samePlayer = [lastSent[@"clientPID"] isEqual:@(pid)];
    if (pid > 0 && info.count && (playing || samePlayer)) {
      title = @"Untitled media";
    } else {
      if (pendingIdle == 0) {
        uint64_t disappearance = ++idleCounter;
        pendingIdle = disappearance;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, kIdleConfirmationDelayMs * NSEC_PER_MSEC),
                       dispatch_get_main_queue(), ^{ confirmIdle(disappearance); });
      }
      return;
    }
  }
  pendingIdle = 0;

  NSMutableDictionary *message = [NSMutableDictionary dictionary];
  message[@"type"] = @"nowPlaying";
  message[@"title"] = title;
  message[@"artist"] = stringOrNull(info[@"kMRMediaRemoteNowPlayingInfoArtist"]);
  message[@"album"] = stringOrNull(info[@"kMRMediaRemoteNowPlayingInfoAlbum"]);
  message[@"duration"] = numberOrNull(info[@"kMRMediaRemoteNowPlayingInfoDuration"]);
  message[@"elapsed"] = numberOrNull(info[@"kMRMediaRemoteNowPlayingInfoElapsedTime"]);
  message[@"rate"] = numberOrNull(info[@"kMRMediaRemoteNowPlayingInfoPlaybackRate"]);
  message[@"playing"] = @((BOOL)playing);
  message[@"clientPID"] = @(pid);

  // Timestamp the position so the app can extrapolate without querying the bridge again.
  NSDate *timestamp = info[@"kMRMediaRemoteNowPlayingInfoTimestamp"];
  message[@"timestamp"] = [timestamp isKindOfClass:NSDate.class]
      ? numberOrNull(@(timestamp.timeIntervalSince1970))
      : (id)NSNull.null;

  // For web playback the client can be a renderer. Open the browser that owns it.
  NSString *bundleID = nil;
  if (client) {
    if (clientParentBundleID) bundleID = clientParentBundleID(client);
    if (bundleID.length == 0) bundleID = clientBundleID(client);
  }
  message[@"bundleID"] = stringOrNull(bundleID);
  message[@"website"] = stringOrNull(website(info));

  // Prefer the responsible process ID. The browser's bundle identifier can be missing just after
  // the source changes.
  pid_t owner = (pid > 0 && responsiblePID) ? responsiblePID(pid) : pid;
  if (owner <= 0) owner = pid;
  message[@"pid"] = owner > 0 ? @(owner) : (id)NSNull.null;

  // The app discards its thumbnail when another track arrives without artwork. Only the immediately
  // preceding message can justify skipping the image bytes.
  id previous = lastSent[@"artworkID"];
  NSData *artwork = info[@"kMRMediaRemoteNowPlayingInfoArtworkData"];
  NSString *artworkBase64 = nil;
  BOOL sameItem = [lastSent[@"clientPID"] isEqual:message[@"clientPID"]]
      && [lastSent[@"website"] isEqual:message[@"website"]]
      && [lastSent[@"bundleID"] isEqual:message[@"bundleID"]]
      && [lastSent[@"pid"] isEqual:message[@"pid"]]
      && [lastSent[@"title"] isEqual:title]
      && [lastSent[@"artist"] isEqual:message[@"artist"]]
      && [lastSent[@"album"] isEqual:message[@"album"]];
  if ([artwork isKindOfClass:NSData.class] && artwork.length > 0) {
    NSString *artworkID = fingerprint(artwork);
    message[@"artworkID"] = artworkID;
    if (!sameItem || ![artworkID isEqual:previous]) artworkBase64 = [artwork base64EncodedStringWithOptions:0];
  } else {
    message[@"artworkID"] = sameItem ? previous : NSNull.null;
  }
  sendIfChanged(message, artworkBase64);
}

static void emit(void) {
  emitScheduled = NO;
  uint64_t request = ++revision;
  dispatch_queue_t main = dispatch_get_main_queue();
  getInfo(main, ^(NSDictionary *info) {
    getIsPlaying(main, ^(Boolean playing) {
      getClient(main, ^(id client) {
        getPID(main, ^(int pid) {
          // An update during a read can belong to a different tab. Request a fresh snapshot.
          if (request != revision || emitScheduled) return;
          publish(info, playing, client, pid);
        });
      });
    });
  });
}

// Coalesce the burst of title, artwork, and playback notifications on a track change.
static void scheduleEmit(void) {
  if (emitScheduled) return;
  emitScheduled = YES;
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
    emit();
  });
}

static void performCommand(NSString *line) {
  NSArray<NSString *> *parts = [line componentsSeparatedByString:@" "];
  NSString *name = parts.firstObject;
  if ([name isEqualToString:@"play"]) {
    sendCommand(kPlay, nil);
  } else if ([name isEqualToString:@"pause"]) {
    sendCommand(kPause, nil);
  } else if ([name isEqualToString:@"next"]) {
    sendCommand(kNextTrack, nil);
  } else if ([name isEqualToString:@"previous"]) {
    sendCommand(kPreviousTrack, nil);
  } else if ([name isEqualToString:@"seek"] && parts.count == 2) {
    double position = parts[1].doubleValue;
    if (isfinite(position)) setElapsed(MAX(0, position));
  }
}

static void handleCommand(NSString *line) {
  // The allowed sources or the browser's site changed. Send a complete snapshot, including
  // artwork that may have been discarded while the player was hidden.
  if ([line isEqualToString:@"refresh"]) {
    lastSent = nil;
    scheduleEmit();
    return;
  }
  // The system targets the active player. During a tab switch or dismissal delay, that player may
  // differ from the one on screen.
  NSRange separator = [line rangeOfString:@" "];
  if (separator.location == NSNotFound) return;
  int target = [line substringToIndex:separator.location].intValue;
  if (target <= 0 || pendingIdle || [lastSent[@"clientPID"] intValue] != target) return;
  NSString *command = [line substringFromIndex:NSMaxRange(separator)];
  getPID(dispatch_get_main_queue(), ^(int active) {
    if (active == target && !pendingIdle && [lastSent[@"clientPID"] intValue] == target) {
      performCommand(command);
    }
    // Some players send no notification after a command.
    scheduleEmit();
  });
}

static void listenForCommands(void) {
  static dispatch_source_t source;
  static NSMutableData *pending;
  pending = [NSMutableData data];
  source = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, STDIN_FILENO, 0, dispatch_get_main_queue());
  dispatch_source_set_event_handler(source, ^{
    char buffer[1024];
    ssize_t count = read(STDIN_FILENO, buffer, sizeof buffer);
    // EOF on stdin means the app exited or crashed. Exit with it to avoid an orphan process.
    if (count <= 0) exit(0);
    [pending appendBytes:buffer length:(NSUInteger)count];
    while (YES) {
      NSRange newline = [pending rangeOfData:[NSData dataWithBytes:"\n" length:1]
                                     options:0
                                       range:NSMakeRange(0, pending.length)];
      if (newline.location == NSNotFound) break;
      NSData *lineData = [pending subdataWithRange:NSMakeRange(0, newline.location)];
      [pending replaceBytesInRange:NSMakeRange(0, newline.location + 1) withBytes:NULL length:0];
      NSString *line = [[NSString alloc] initWithData:lineData encoding:NSUTF8StringEncoding];
      if (line.length > 0) handleCommand(line);
    }
  });
  dispatch_resume(source);
}

// The Perl launcher installs this entry point as an XSUB. It never returns.
void notchord_bridge_main(void) {
  @autoreleasepool {
    void *lib = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
    MRRegisterFn registerForNotifications = lib ? dlsym(lib, "MRMediaRemoteRegisterForNowPlayingNotifications") : NULL;
    getInfo = lib ? dlsym(lib, "MRMediaRemoteGetNowPlayingInfo") : NULL;
    getIsPlaying = lib ? dlsym(lib, "MRMediaRemoteGetNowPlayingApplicationIsPlaying") : NULL;
    getClient = lib ? dlsym(lib, "MRMediaRemoteGetNowPlayingClient") : NULL;
    getPID = lib ? dlsym(lib, "MRMediaRemoteGetNowPlayingApplicationPID") : NULL;
    // This private libsystem function is optional. Fall back to the original process ID.
    responsiblePID = dlsym(RTLD_DEFAULT, "responsibility_get_pid_responsible_for_pid");
    clientBundleID = lib ? dlsym(lib, "MRNowPlayingClientGetBundleIdentifier") : NULL;
    clientParentBundleID = lib ? dlsym(lib, "MRNowPlayingClientGetParentAppBundleIdentifier") : NULL;
    sendCommand = lib ? dlsym(lib, "MRMediaRemoteSendCommand") : NULL;
    setElapsed = lib ? dlsym(lib, "MRMediaRemoteSetElapsedTime") : NULL;

    // Only opening the browser needs clientParentBundleID. All other symbols checked below are
    // required.
    if (!registerForNotifications || !getInfo || !getIsPlaying || !getClient || !getPID || !clientBundleID || !sendCommand || !setElapsed) {
      writeLine(@{@"type" : @"failure", @"reason" : @"MediaRemote is unavailable on this version of macOS"});
      exit(2);
    }

    registerForNotifications(dispatch_get_main_queue());
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSString *name in @[
           @"kMRMediaRemoteNowPlayingInfoDidChangeNotification",
           @"kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification",
           @"kMRMediaRemoteNowPlayingApplicationDidChangeNotification",
         ]) {
      [center addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        scheduleEmit();
      }];
    }

    listenForCommands();
    scheduleEmit();
    [NSRunLoop.mainRunLoop run];
  }
}
