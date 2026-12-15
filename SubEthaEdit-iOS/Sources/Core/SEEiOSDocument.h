//  SEEiOSDocument.h
//  SubEthaEdit-iOS
//
//  The iOS counterpart of PlainTextDocument's session side: a joined (proxy)
//  document that applies remote operations to its text storage and turns local
//  edits and selection changes into operations for the TCMMMSession.

#import <UIKit/UIKit.h>
#import "TCMMMSession.h"
#import "SEEiOSTextStorage.h"

NS_ASSUME_NONNULL_BEGIN

@class TCMMMUser;

typedef NS_ENUM(NSInteger, SEEiOSDocumentState) {
    SEEiOSDocumentStateJoining = 0,         // join request sent, waiting for the host
    SEEiOSDocumentStateReceivingContent,    // host accepted, content is streaming in
    SEEiOSDocumentStateEditing,             // content received, live
    SEEiOSDocumentStateEnded,               // denied, kicked, closed or connection lost
};

extern NSNotificationName const SEEiOSDocumentDidOpenNotification;               // object: the document
extern NSNotificationName const SEEiOSDocumentStateDidChangeNotification;        // object: the document
extern NSNotificationName const SEEiOSDocumentParticipantsDidChangeNotification; // object: the document; also remote selections

extern NSString * const WrittenByUserIDAttributeName;
extern NSString * const ChangedByUserIDAttributeName;

/// The view that edits the document's text storage. The document asks it for
/// the local selection so it can be transformed across remote edits.
@protocol SEEiOSDocumentEditor <NSObject>
- (NSRange)selectedRangeForDocument;
- (void)setSelectedRangeFromDocument:(NSRange)aRange;
@end

@interface SEEiOSDocument : NSObject <SEEDocument, SEEiOSTextStorageEditObserver>

- (instancetype)initWithSession:(TCMMMSession *)aSession NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

@property (nonatomic, readonly) TCMMMSession *session;
@property (nonatomic, readonly) SEEiOSTextStorage *textStorage;
@property (nonatomic, readonly) SEEiOSDocumentState state;
@property (nonatomic, readonly, copy) NSString *displayName;
/// Why the document ended, suitable for display.
@property (nonatomic, readonly, copy, nullable) NSString *endReason;
@property (nonatomic, readonly, getter=isEditable) BOOL editable;
@property (nonatomic, readonly) double percentReceived;
@property (nonatomic, readonly) NSUInteger tabWidth;

/// Attributes (font, color) applied to all text. Authorship attributes are kept.
@property (nonatomic, copy) NSDictionary<NSAttributedStringKey, id> *baseAttributes;

@property (nonatomic, weak, nullable) id <SEEiOSDocumentEditor> editor;

/// Tell the session where the local selection is.
- (void)localSelectionDidChange:(NSRange)aRange;

/// While text is being composed with an input method, remote operations are
/// held back, like the Mac does for marked text.
- (void)setComposingText:(BOOL)isComposing;

/// Read/write participants other than me.
- (NSArray<TCMMMUser *> *)otherParticipants;
- (NSArray<TCMMMUser *> *)readOnlyParticipants;

/// The last known selection of a participant, or {NSNotFound, 0}.
- (NSRange)selectedRangeOfUser:(TCMMMUser *)aUser;

/// Leaves the session (or cancels the pending join).
- (void)close;

@end

NS_ASSUME_NONNULL_END
