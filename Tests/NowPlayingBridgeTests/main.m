// Exerce le vrai protocole du pont sans ouvrir MediaRemote ni piloter le Mac.
#import "../../Sources/NowPlayingBridge/bridge.m"

static NSDictionary *info;
static int player = 17;
static int commands;
static uint32_t lastCommand;
static void (^delayed)(NSDictionary *);

static void readInfo(dispatch_queue_t queue, void (^reply)(NSDictionary *)) {
  if (info) reply(info);
  else delayed = [reply copy];
}

static void readPlaying(dispatch_queue_t queue, void (^reply)(Boolean)) { reply(true); }
static void readClient(dispatch_queue_t queue, void (^reply)(id)) { reply(nil); }
static void readPID(dispatch_queue_t queue, void (^reply)(int)) { reply(player); }

static Boolean command(uint32_t name, NSDictionary *options) {
  lastCommand = name;
  commands++;
  return true;
}

static NSDictionary *song(NSString *title, BOOL cover) {
  NSMutableDictionary *result = [@{@"kMRMediaRemoteNowPlayingInfoTitle": title} mutableCopy];
  if (cover) result[@"kMRMediaRemoteNowPlayingInfoArtworkData"] = [@"cover" dataUsingEncoding:NSUTF8StringEncoding];
  return result;
}

static int failures;
static void check(BOOL condition, const char *description) {
  if (condition) return;
  fprintf(stderr, "Échec : %s\n", description);
  failures++;
}

int main(void) {
  @autoreleasepool {
    getInfo = readInfo;
    getIsPlaying = readPlaying;
    getClient = readClient;
    getPID = readPID;
    sendCommand = command;
    // Le test lit les lignes JSON que recevrait l'app, y compris les octets
    // de la couverture que le pont ne garde pas dans son dernier message.
    int output[2];
    if (pipe(output) || dup2(output[1], STDOUT_FILENO) < 0) return 2;
    close(output[1]);

    info = song(@"A", YES);
    emit();
    info = song(@"B", NO);
    emit();
    emit();
    info = song(@"B", YES);
    emit();
    player++;
    info = song(@"B", NO);
    emit();

    info = nil;
    emit();
    info = @{ @"kMRMediaRemoteNowPlayingInfoTitle": @"C",
              @"kMRMediaRemoteNowPlayingInfoDuration": @(INFINITY),
              @"kMRMediaRemoteNowPlayingInfoElapsedTime": @(NAN) };
    emit();
    delayed(song(@"retard", NO));

    handleCommand(@"18 pause");
    check(commands == 1 && lastCommand == kPause, "pause refusée au lecteur affiché");
    handleCommand(@"17 pause");
    check(commands == 1, "commande de l'ancien panneau");
    player++;
    handleCommand(@"18 pause");
    check(commands == 1, "commande adressée à un autre lecteur");
    info = song(@"", NO);
    emit();

    close(STDOUT_FILENO);
    NSData *data = [[[NSFileHandle alloc] initWithFileDescriptor:output[0] closeOnDealloc:YES] readDataToEndOfFile];
    NSString *json = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    NSMutableArray *titles = [NSMutableArray array];
    BOOL received = NO;
    for (NSString *line in [json componentsSeparatedByString:@"\n"]) {
      if (!line.length) continue;
      NSDictionary *event = [NSJSONSerialization JSONObjectWithData:[line dataUsingEncoding:NSUTF8StringEncoding]
                                                             options:0 error:nil];
      [titles addObject:event[@"title"] ?: @""];
      if ([event[@"title"] isEqual:@"C"]) {
        check([event[@"duration"] isEqual:NSNull.null] && [event[@"elapsed"] isEqual:NSNull.null],
              "durée indéterminée du direct");
      }
      if ([event[@"title"] isEqual:@"B"]) {
        if (event[@"artwork"]) {
          received = [event[@"artwork"] isEqual:@"Y292ZXI="];
        } else {
          check([event[@"artworkID"] isEqual:NSNull.null], "pochette d'un autre titre ou lecteur");
        }
      }
    }
    check([titles isEqual:@[@"A", @"B", @"B", @"B", @"C", @"Média sans titre"]],
          "titre manquant, dupliqué ou reçu en retard");
    check(received, "octets non renvoyés après une interruption");
    if (!failures) fprintf(stderr, "Pont validé.\n");
    return failures ? 1 : 0;
  }
}
