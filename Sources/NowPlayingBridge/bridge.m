// Pont « now playing » : diffuse sur stdout, en JSON (une ligne par évènement),
// le média en cours de lecture sur le Mac, et exécute les commandes reçues sur
// stdin (lecture/pause, piste suivante...).
//
// Pourquoi une bibliothèque chargée dans /usr/bin/perl plutôt que du code dans
// l'app : depuis macOS 15.4, MediaRemote ne répond qu'aux process signés par
// Apple. Appelé depuis l'app, MRMediaRemoteGetNowPlayingInfo renvoie nil ;
// appelé depuis perl (binaire système), il renvoie les données. Mesuré sur
// macOS 27.0.1 avec scripts/fake-player.swift.
//
// MediaRemote est un framework privé : aucune garantie de stabilité. Tous les
// symboles sont résolus à l'exécution et leur absence est signalée à l'app au
// lieu de faire planter le pont.
//
// Le pont est entièrement piloté par évènements (notifications MediaRemote,
// lecture de stdin) : il ne consomme rien quand rien ne change.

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

// Valeurs de l'énumération MRCommand.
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

// Dernier message envoyé (sans les données de pochette), pour ne jamais
// envoyer deux fois de suite le même état.
static NSDictionary *lastSent;
static BOOL emitScheduled;
// Les quatre lectures MediaRemote sont asynchrones. Une réponse de la
// requête précédente ne doit jamais écraser une session plus récente.
static uint64_t revision;
// Numéro de la disparition de session en attente de confirmation, 0 s'il n'y
// en a pas. Un numéro plutôt qu'un booléen : si la session revient puis
// disparaît à nouveau, le minuteur de la première disparition ne doit pas
// confirmer la seconde avant son propre délai.
static uint64_t pendingIdle;
static uint64_t idleCounter;

// Délai avant d'annoncer qu'il n'y a plus de média. macOS retire puis rend la
// session d'un lecteur plusieurs fois par seconde dans certaines situations
// (mesuré : trous de 0,1 à 1 s avec un lecteur qui n'émet pas de son, et les
// lecteurs réels en ont entre deux pistes). Annoncés tels quels, ces trous
// feraient disparaître et réapparaître l'encoche à chaque fois.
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
    // stdout fermé : l'app n'existe plus, le pont n'a plus de raison d'être.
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
  // Un direct peut avoir une durée infinie ou une position indéterminée.
  // NSJSONSerialization lève une exception pour NaN et les infinis.
  return [value isKindOfClass:NSNumber.class] && isfinite([value doubleValue]) ? value : NSNull.null;
}

// N'écrit le message que s'il diffère du précédent : l'app n'est réveillée
// que par un changement réel.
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
    // WebKit peut masquer le titre et la pochette tout en publiant une
    // session pilotable. Sa pause reste accessible sans dévoiler la page.
    BOOL samePlayer = [lastSent[@"clientPID"] isEqual:@(pid)];
    if (pid > 0 && info.count && (playing || samePlayer)) {
      title = @"Média sans titre";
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

  // Instant auquel `elapsed` a été mesuré : l'app extrapole la position
  // à partir de là, sans jamais avoir à réinterroger le pont.
  NSDate *timestamp = info[@"kMRMediaRemoteNowPlayingInfoTimestamp"];
  message[@"timestamp"] = [timestamp isKindOfClass:NSDate.class]
      ? numberOrNull(@(timestamp.timeIntervalSince1970))
      : (id)NSNull.null;

  // Pour un site web, le client est un process WebKit : l'app à ouvrir
  // au clic est son parent (Safari, Chrome...).
  NSString *bundleID = nil;
  if (client) {
    if (clientParentBundleID) bundleID = clientParentBundleID(client);
    if (bundleID.length == 0) bundleID = clientBundleID(client);
  }
  message[@"bundleID"] = stringOrNull(bundleID);

  // Identifiant le plus fiable de l'app à ouvrir : le process
  // « responsable » de la source. Pour une page web, la source est un
  // process de rendu WebKit et son responsable est le navigateur ; le
  // nom du parent ci-dessus n'est pas toujours renseigné (mesuré : absent
  // juste après un changement de source).
  pid_t owner = (pid > 0 && responsiblePID) ? responsiblePID(pid) : pid;
  if (owner <= 0) owner = pid;
  message[@"pid"] = owner > 0 ? @(owner) : (id)NSNull.null;

  // L'app oublie la vignette dès qu'elle reçoit un autre morceau sans
  // image. Seul le message précédent permet donc d'omettre les octets.
  id previous = lastSent[@"artworkID"];
  NSData *artwork = info[@"kMRMediaRemoteNowPlayingInfoArtworkData"];
  NSString *artworkBase64 = nil;
  BOOL sameItem = [lastSent[@"clientPID"] isEqual:message[@"clientPID"]]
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
          // Une notification pendant la lecture peut concerner un autre
          // onglet. La prochaine requête prendra un instantané complet.
          if (request != revision || emitScheduled) return;
          publish(info, playing, client, pid);
        });
      });
    });
  });
}

// MediaRemote envoie des rafales de notifications à chaque changement de piste
// (infos, puis pochette, puis état de lecture). On les fusionne en un message.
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
  // La commande système vise le lecteur actif. Pendant la grâce de fermeture
  // ou un changement d'onglet, ce lecteur peut différer de celui du panneau.
  NSRange separator = [line rangeOfString:@" "];
  if (separator.location == NSNotFound) return;
  int target = [line substringToIndex:separator.location].intValue;
  if (target <= 0 || pendingIdle || [lastSent[@"clientPID"] intValue] != target) return;
  NSString *command = [line substringFromIndex:NSMaxRange(separator)];
  getPID(dispatch_get_main_queue(), ^(int active) {
    if (active == target && !pendingIdle && [lastSent[@"clientPID"] intValue] == target) {
      performCommand(command);
    }
    // Certains lecteurs n'envoient aucune notification après un clic.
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
    // Fin de stdin : l'app a quitté (ou planté). Le pont s'arrête avec elle
    // pour ne jamais laisser de process orphelin.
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

// Point d'entrée, installé comme XSUB par le lanceur perl. Ne retourne jamais :
// perl ne sert que de process hôte.
void notchord_bridge_main(void) {
  @autoreleasepool {
    void *lib = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
    MRRegisterFn registerForNotifications = lib ? dlsym(lib, "MRMediaRemoteRegisterForNowPlayingNotifications") : NULL;
    getInfo = lib ? dlsym(lib, "MRMediaRemoteGetNowPlayingInfo") : NULL;
    getIsPlaying = lib ? dlsym(lib, "MRMediaRemoteGetNowPlayingApplicationIsPlaying") : NULL;
    getClient = lib ? dlsym(lib, "MRMediaRemoteGetNowPlayingClient") : NULL;
    getPID = lib ? dlsym(lib, "MRMediaRemoteGetNowPlayingApplicationPID") : NULL;
    // Fonction privée de libsystem, facultative : sans elle on garde le PID brut.
    responsiblePID = dlsym(RTLD_DEFAULT, "responsibility_get_pid_responsible_for_pid");
    clientBundleID = lib ? dlsym(lib, "MRNowPlayingClientGetBundleIdentifier") : NULL;
    clientParentBundleID = lib ? dlsym(lib, "MRNowPlayingClientGetParentAppBundleIdentifier") : NULL;
    sendCommand = lib ? dlsym(lib, "MRMediaRemoteSendCommand") : NULL;
    setElapsed = lib ? dlsym(lib, "MRMediaRemoteSetElapsedTime") : NULL;

    // clientParentBundleID est facultatif (seul le clic « ouvrir l'app » en
    // dépend pour les sources web) ; le reste est indispensable.
    if (!registerForNotifications || !getInfo || !getIsPlaying || !getClient || !getPID || !clientBundleID || !sendCommand || !setElapsed) {
      writeLine(@{@"type" : @"failure", @"reason" : @"MediaRemote indisponible sur cette version de macOS"});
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
