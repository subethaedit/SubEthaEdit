//  SEECollaboration.h
//  SubEthaEdit-iOS
//
//  Brings up the shared networking singletons the way AppController does on the
//  Mac and gives the Swift UI a small surface: connections, their announced
//  documents, and the documents that have been joined.

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@class SEEConnection, SEEiOSDocument, TCMMMSession, TCMMMUser;

/// Posted (coalesced) whenever connections, their announced documents or the
/// set of open documents change.
extern NSNotificationName const SEECollaborationDidChangeNotification;

@interface SEECollaboration : NSObject

@property (class, nonatomic, readonly) SEECollaboration *sharedInstance;

/// Sets up the local user and the BEEP profiles and starts Bonjour browsing.
- (void)start;

@property (nonatomic, readonly) TCMMMUser *me;
@property (nonatomic, copy) NSString *myName;
/// 0..100, as SubEthaEdit stores it.
@property (nonatomic, strong) NSNumber *myHue;

/// Connections from see:// URLs and to hosts found via Bonjour.
@property (nonatomic, readonly) NSArray<SEEConnection *> *connections;

/// Documents that have been joined, newest last.
@property (nonatomic, readonly) NSArray<SEEiOSDocument *> *documents;

/// Connects to the host of a see:// URL (or "host[:port]") and, if the URL
/// names a document, joins it once it is announced. Returns NO if the URL is not valid.
- (BOOL)openURL:(NSURL *)aURL;

/// Requests to join an announced document. Returns the already open document if any.
- (nullable SEEiOSDocument *)joinSession:(TCMMMSession *)aSession onConnection:(SEEConnection *)aConnection;

/// A see:// link to a joined document's host, in the form the Mac shares
/// (see://host:port/name?sessionID=…), or nil if the host's address is unknown.
- (nullable NSURL *)shareURLForDocument:(SEEiOSDocument *)aDocument;

/// Closes (leaves) and forgets a joined document.
- (void)closeDocument:(SEEiOSDocument *)aDocument;

/// Cancels or disconnects a connection, or removes it from the list when it is already disconnected.
- (void)removeConnection:(SEEConnection *)aConnection;

/// Reconnects a connection that came from a URL.
- (void)reconnect:(SEEConnection *)aConnection;

@end

NS_ASSUME_NONNULL_END
