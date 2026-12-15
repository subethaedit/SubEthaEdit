//  SEECollaboration.m
//  SubEthaEdit-iOS

#import "SEECollaboration.h"
#import "SEEiOSDocument.h"
#import "TCMMillionMonkeys.h"
#import "TCMBEEP.h"
#import "SEEConnection.h"
#import "SEEConnectionManager.h"
#import "HandshakeProfile.h"
#import "SessionProfile.h"
#import "GenericSASLProfile.h"
#import "TCMBEEPSASLProfile.h"
#import "PreferenceKeys.h"
#import "TextOperation.h"
#import "SelectionOperation.h"
#import "UserChangeOperation.h"

NSNotificationName const SEECollaborationDidChangeNotification = @"SEECollaborationDidChangeNotification";

static NSString * const SEEiOSUserImageSize = @"64";

@implementation SEECollaboration {
    NSMutableArray<SEEiOSDocument *> *_documents;
    BOOL _started;
}

+ (SEECollaboration *)sharedInstance {
    static SEECollaboration *sSharedInstance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sSharedInstance = [[SEECollaboration alloc] init];
    });
    return sSharedInstance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _documents = [NSMutableArray array];
    }
    return self;
}

#pragma mark - Setup

- (void)start {
    if (_started) return;
    _started = YES;

    [self setUpMe];

    // see -[AppController init]: without these, concurrent edits are not transformed against each other
    TCMMMTransformator *transformator = [TCMMMTransformator sharedInstance];
    [transformator registerTransformationTarget:[TextOperation class] selector:@selector(transformTextOperation:serverTextOperation:) forOperationId:[TextOperation operationID] andOperationID:[TextOperation operationID]];
    [transformator registerTransformationTarget:[SelectionOperation class] selector:@selector(transformOperation:serverOperation:) forOperationId:[SelectionOperation operationID] andOperationID:[TextOperation operationID]];
    // +initialize registers each operation class for decoding incoming messages
    [UserChangeOperation class];
    [TCMMMNoOperation class];

    // see -[AppController applicationWillFinishLaunching:] and -applicationDidFinishLaunching:
    [TCMBEEPChannel setClass:[HandshakeProfile class] forProfileURI:@"http://www.codingmonkeys.de/BEEP/SubEthaEditHandshake"];
    [TCMBEEPChannel setClass:[TCMMMStatusProfile class] forProfileURI:@"http://www.codingmonkeys.de/BEEP/TCMMMStatus"];
    [TCMBEEPChannel setClass:[SessionProfile class] forProfileURI:@"http://www.codingmonkeys.de/BEEP/SubEthaEditSession"];
    [TCMBEEPChannel setClass:[GenericSASLProfile class] forProfileURI:TCMBEEPSASLPLAINProfileURI];

    TCMMMBEEPSessionManager *sessionManager = [TCMMMBEEPSessionManager sharedInstance];
    TCMMMPresenceManager *presenceManager = [TCMMMPresenceManager sharedInstance];
    for (NSString *mode in @[kTCMMMBEEPSessionManagerDefaultMode, kTCMMMBEEPSessionManagerTLSMode]) {
        [sessionManager registerProfileURI:@"http://www.codingmonkeys.de/BEEP/SubEthaEditHandshake" forGreetingInMode:mode];
        [sessionManager registerProfileURI:@"http://www.codingmonkeys.de/BEEP/TCMMMStatus" forGreetingInMode:mode];
        [sessionManager registerProfileURI:@"http://www.codingmonkeys.de/BEEP/SubEthaEditSession" forGreetingInMode:mode];
    }

    [SEEConnectionManager sharedInstance];

    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    for (NSString *name in @[SEEConnectionStatusDidChangeNotification,
                             TCMMMBEEPSessionManagerDidAcceptSessionNotification,
                             TCMMMBEEPSessionManagerSessionDidEndNotification,
                             TCMMMPresenceManagerUserVisibilityDidChangeNotification,
                             TCMMMPresenceManagerUserSessionsDidChangeNotification,
                             TCMMMPresenceManagerAnnouncedSessionsDidChangeNotification,
                             TCMMMUserManagerUserDidChangeNotification,
                             TCMMMSessionClientStateDidChangeNotification]) {
        [center addObserver:self selector:@selector(somethingDidChange:) name:name object:nil];
    }
    [center addObserver:self selector:@selector(documentDidOpen:) name:SEEiOSDocumentDidOpenNotification object:nil];
    [center addObserver:self selector:@selector(sessionManagerIsReady:) name:TCMMMBEEPSessionManagerIsReadyNotification object:nil];

    [presenceManager startRendezvousBrowsing];
}

- (void)sessionManagerIsReady:(NSNotification *)aNotification {
    // The Mac only accepts Bonjour connections from peers whose service it can
    // see, and an invisible peer without documents does not publish one. So,
    // like the Mac by default, be visible; the client announces no documents.
    // listen first so the service is published with the listening port (see -[AppController sessionManagerIsReady:])
    [[TCMMMBEEPSessionManager sharedInstance] validateListener];
    [[TCMMMPresenceManager sharedInstance] setVisible:YES];
}

- (void)setUpMe {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    // see -[AppController registerDefaults]
    [defaults registerDefaults:@{@"port" : @(SUBETHAEDIT_DEFAULT_PORT)}];

    NSString *userID = [defaults stringForKey:@"UserID"];
    if (!userID) {
        userID = [NSString UUIDString];
        [defaults setObject:userID forKey:@"UserID"];
    }

    if (![defaults objectForKey:MyColorHuePreferenceKey]) {
        // the same palette AppController picks from
        int colorHues[] = {0, 3300/360, 6600/360, 10900/360, 18000/360, 22800/360, 26400/360, 31700/360};
        [defaults setObject:@((float)colorHues[arc4random_uniform(8)]) forKey:MyColorHuePreferenceKey];
    }

    NSString *name = [defaults stringForKey:MyNamePreferenceKey];
    if (name.length == 0) {
        name = [UIDevice currentDevice].name;
    }

    TCMMMUser *me = [TCMMMUser new];
    [me setUserID:userID];
    [me setName:name];
    [[me properties] setObject:@"" forKey:@"Email"];
    [[me properties] setObject:@"" forKey:@"AIM"];
    [me setUserHue:[defaults objectForKey:MyColorHuePreferenceKey]];
    [self updateImageOfUser:me];
    [[TCMMMUserManager sharedInstance] setMe:me];
}

- (void)updateImageOfUser:(TCMMMUser *)aUser {
    // an initials avatar in the user's color, like the Mac's default image
    CGFloat side = [SEEiOSUserImageSize doubleValue];
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 2.0;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side, side) format:format];
    UIColor *color = [UIColor colorWithHue:[[aUser userHue] doubleValue] / 100.0 saturation:0.6 brightness:0.85 alpha:1.0];
    NSString *initials = [self initialsOfName:[aUser name]];
    NSData *pngData = [renderer PNGDataWithActions:^(UIGraphicsImageRendererContext *context) {
        [color setFill];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(0, 0, side, side)] fill];
        NSDictionary *attributes = @{
            NSFontAttributeName : [UIFont systemFontOfSize:side * 0.4 weight:UIFontWeightSemibold],
            NSForegroundColorAttributeName : [UIColor whiteColor],
        };
        CGSize size = [initials sizeWithAttributes:attributes];
        [initials drawAtPoint:CGPointMake((side - size.width) / 2.0, (side - size.height) / 2.0) withAttributes:attributes];
    }];
    [[aUser properties] setObject:pngData forKey:TCMMMUserPropertyKeyImageAsPNGData];
}

- (NSString *)initialsOfName:(NSString *)aName {
    NSMutableString *result = [NSMutableString string];
    for (NSString *word in [aName componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]) {
        if (word.length && result.length < 2) {
            [result appendString:[[word substringToIndex:[word rangeOfComposedCharacterSequenceAtIndex:0].length] uppercaseString]];
        }
    }
    return result;
}

#pragma mark - Me

- (TCMMMUser *)me {
    return [TCMMMUserManager me];
}

- (NSString *)myName {
    return [[self me] name];
}

- (void)setMyName:(NSString *)aName {
    NSString *name = [aName stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (name.length == 0 || [name isEqualToString:[self myName]]) return;
    [[NSUserDefaults standardUserDefaults] setObject:name forKey:MyNamePreferenceKey];
    TCMMMUser *me = [self me];
    [me setName:name];
    [self updateImageOfUser:me];
    [me updateChangeCount];
    [TCMMMUserManager didChangeMe];
}

- (NSNumber *)myHue {
    return [[self me] userHue];
}

- (void)setMyHue:(NSNumber *)aHue {
    [[NSUserDefaults standardUserDefaults] setObject:aHue forKey:MyColorHuePreferenceKey];
    TCMMMUser *me = [self me];
    [me setUserHue:aHue];
    [self updateImageOfUser:me];
    [me updateChangeCount];
    [TCMMMUserManager didChangeMe];
}

#pragma mark - Connections

- (NSArray<SEEConnection *> *)connections {
    return [[[SEEConnectionManager sharedInstance] entries] copy];
}

- (BOOL)openURL:(NSURL *)aURL {
    NSURL *url = aURL;
    if (![[url scheme] isEqualToString:@"see"]) {
        url = [TCMMMBEEPSessionManager urlForAddress:[aURL absoluteString]];
    }
    if (url == nil || [url host] == nil) return NO;
    [[SEEConnectionManager sharedInstance] connectToURL:url];
    [self postDidChange];
    return YES;
}

- (void)removeConnection:(SEEConnection *)aConnection {
    if ([[aConnection connectionStatus] isEqualToString:ConnectionStatusNoConnection]) {
        SEEConnectionManager *manager = [SEEConnectionManager sharedInstance];
        [manager willChangeValueForKey:@"entries"];
        [[manager entries] removeObject:aConnection];
        [manager didChangeValueForKey:@"entries"];
    } else {
        [aConnection cancel];
    }
    [self postDidChange];
}

- (void)reconnect:(SEEConnection *)aConnection {
    [aConnection connect];
    [self postDidChange];
}

#pragma mark - Documents

- (NSArray<SEEiOSDocument *> *)documents {
    return [_documents copy];
}

- (SEEiOSDocument *)joinSession:(TCMMMSession *)aSession onConnection:(SEEConnection *)aConnection {
    id document = [aSession document];
    if ([document isKindOfClass:[SEEiOSDocument class]]) {
        return document;
    }
    [aSession joinUsingBEEPSession:[aConnection BEEPSession]];
    document = [aSession document];
    return [document isKindOfClass:[SEEiOSDocument class]] ? document : nil;
}

- (void)documentDidOpen:(NSNotification *)aNotification {
    SEEiOSDocument *document = [aNotification object];
    if (![_documents containsObject:document]) {
        [_documents addObject:document];
        [self postDidChange];
    }
}

- (NSURL *)shareURLForDocument:(SEEiOSDocument *)aDocument {
    TCMMMSession *session = [aDocument session];
    NSString *hostID = [session hostID];
    if (hostID == nil) return nil;

    NSURLComponents *components = [NSURLComponents new];
    components.scheme = @"see";

    // 1. The address we were given for the host, if we connected via a URL.
    for (SEEConnection *connection in [self connections]) {
        NSURL *url = [connection URL];
        if ([[connection userID] isEqualToString:hostID] && [url host]) {
            NSURLComponents *given = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
            components.percentEncodedHost = given.percentEncodedHost;
            components.port = given.port;
            break;
        }
    }
    // 2. The host's Bonjour name, which works for anyone on the same network.
    if (components.host == nil) {
        NSDictionary *status = [[TCMMMPresenceManager sharedInstance] statusOfUserID:hostID];
        for (NSNetService *service in [status objectForKey:@"NetServices"]) {
            NSString *hostName = [service hostName];
            if ([hostName length] && [service port] > 0) {
                if ([hostName hasSuffix:@"."]) hostName = [hostName substringToIndex:[hostName length] - 1];
                components.host = hostName;
                components.port = @([service port]);
                break;
            }
        }
    }
    // 3. The address of the connection we have to the host.
    if (components.host == nil) {
        NSData *addressData = [[[TCMMMBEEPSessionManager sharedInstance] sessionForUserID:hostID] peerAddressData];
        NSString *address = addressData ? [NSString stringWithAddressData:addressData] : nil;
        if (address == nil || [address hasPrefix:@"no address"]) return nil;
        // An IPv6 zone ("[fe80::1%en0]") has to be percent-encoded in a URL.
        NSString *encoded = [address stringByReplacingOccurrencesOfString:@"%" withString:@"%25"];
        NSURLComponents *peer = [NSURLComponents componentsWithString:[@"see://" stringByAppendingString:encoded]];
        if (peer.percentEncodedHost == nil) return nil;
        components.percentEncodedHost = peer.percentEncodedHost;
        components.port = peer.port;
    }

    NSString *filename = [session filename];
    if ([filename length]) {
        components.path = [@"/" stringByAppendingString:filename];
    }
    components.queryItems = @[[NSURLQueryItem queryItemWithName:@"sessionID" value:[session sessionID]]];
    return [components URL];
}

- (void)closeDocument:(SEEiOSDocument *)aDocument {
    [aDocument close];
    [_documents removeObject:aDocument];
    [self postDidChange];
}

#pragma mark - Change notification

- (void)somethingDidChange:(NSNotification *)aNotification {
    [self postDidChange];
}

- (void)postDidChange {
    [[NSNotificationQueue defaultQueue] enqueueNotification:[NSNotification notificationWithName:SEECollaborationDidChangeNotification object:self]
                                               postingStyle:NSPostASAP
                                               coalesceMask:NSNotificationCoalescingOnName
                                                   forModes:nil];
}

@end
