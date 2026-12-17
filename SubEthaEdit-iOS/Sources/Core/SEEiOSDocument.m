//  SEEiOSDocument.m
//  SubEthaEdit-iOS
//
//  Session handling follows PlainTextDocument's "Session Interaction" section.

#import "SEEiOSDocument.h"
#import "TCMMillionMonkeys.h"
#import "TextOperation.h"
#import "SelectionOperation.h"

NSNotificationName const SEEiOSDocumentDidOpenNotification = @"SEEiOSDocumentDidOpenNotification";
NSNotificationName const SEEiOSDocumentStateDidChangeNotification = @"SEEiOSDocumentStateDidChangeNotification";
NSNotificationName const SEEiOSDocumentParticipantsDidChangeNotification = @"SEEiOSDocumentParticipantsDidChangeNotification";

@interface NSMutableAttributedString (SEEiOSAttributedStringAdditions)
- (void)setContentByDictionaryRepresentation:(NSDictionary *)aRepresentation;
@end

@interface NSAttributedString (SEEiOSAttributedStringAdditions)
- (NSDictionary *)dictionaryRepresentationUsingEncoding:(NSStringEncoding)anEncoding;
@end

@interface SEEiOSDocument ()
@property (nonatomic, readwrite) SEEiOSDocumentState state;
@property (nonatomic, readwrite, copy, nullable) NSString *endReason;
@end

@implementation SEEiOSDocument {
    BOOL _isRemotelyEditingTextStorage; // the change is someone else's
    BOOL _isApplyingOperation;          // the change came from the session and must not be sent back
    BOOL _isComposing;
    NSDictionary *_sessionInformation;
}

- (instancetype)initWithSession:(TCMMMSession *)aSession {
    self = [super init];
    if (self) {
        _session = aSession;
        _textStorage = [SEEiOSTextStorage new];
        _textStorage.editObserver = self;
        _baseAttributes = @{
            NSFontAttributeName : [UIFont monospacedSystemFontOfSize:15 weight:UIFontWeightRegular],
            NSForegroundColorAttributeName : [UIColor labelColor],
        };
        _tabWidth = 4;
        [[TCMMMPresenceManager sharedInstance] registerSession:aSession];
        [aSession setDocument:self];

        NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
        [center addObserver:self selector:@selector(sessionDidChange:) name:TCMMMSessionDidChangeNotification object:aSession];
        [center addObserver:self selector:@selector(participantsDidChange:) name:TCMMMSessionParticipantsDidChangeNotification object:aSession];
        [center addObserver:self selector:@selector(sessionDidChange:) name:TCMMMSessionClientStateDidChangeNotification object:aSession];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self leaveSession];
}

- (void)close {
    [self leaveSession];
    if (self.state != SEEiOSDocumentStateEnded) {
        self.endReason = nil;
        self.state = SEEiOSDocumentStateEnded;
    }
}

- (void)leaveSession {
    TCMMMSession *session = _session;
    if ([session document] == self) {
        [session setDocument:nil];
        TCMMMSessionClientState clientState = [session clientState];
        if (clientState == TCMMMSessionClientJoiningState) {
            [session cancelJoin];
        } else if (clientState == TCMMMSessionClientParticipantState) {
            [session leave];
        }
        [[TCMMMPresenceManager sharedInstance] unregisterSession:session];
    }
}

#pragma mark - Accessors

- (void)setState:(SEEiOSDocumentState)aState {
    if (_state != aState) {
        _state = aState;
        [self postStateDidChange];
    }
}

- (void)postStateDidChange {
    [[NSNotificationCenter defaultCenter] postNotificationName:SEEiOSDocumentStateDidChangeNotification object:self];
}

- (void)postParticipantsDidChange {
    // coalesce: remote selections can arrive with every keystroke
    [[NSNotificationQueue defaultQueue] enqueueNotification:[NSNotification notificationWithName:SEEiOSDocumentParticipantsDidChangeNotification object:self]
                                               postingStyle:NSPostASAP
                                               coalesceMask:NSNotificationCoalescingOnName | NSNotificationCoalescingOnSender
                                                   forModes:nil];
}

- (NSString *)displayName {
    NSString *filename = [_session filename];
    return filename.length ? filename : NSLocalizedString(@"Untitled", nil);
}

- (BOOL)isEditable {
    return self.state == SEEiOSDocumentStateEditing && [_session isEditable];
}

- (double)percentReceived {
    return [_session percentOfSessionReceived];
}

- (void)setBaseAttributes:(NSDictionary<NSAttributedStringKey, id> *)baseAttributes {
    _baseAttributes = [baseAttributes copy];
    NSRange wholeRange = NSMakeRange(0, _textStorage.length);
    if (wholeRange.length) {
        _isRemotelyEditingTextStorage = YES;
        [_textStorage addAttributes:_baseAttributes range:wholeRange];
        _isRemotelyEditingTextStorage = NO;
    }
}

- (void)sessionDidChange:(NSNotification *)aNotification {
    [self postStateDidChange];
}

- (void)participantsDidChange:(NSNotification *)aNotification {
    [self postParticipantsDidChange];
}

#pragma mark - Participants

- (NSArray<TCMMMUser *> *)participantsInGroup:(NSString *)aGroup {
    NSString *myUserID = [TCMMMUserManager myUserID];
    NSMutableArray *result = [NSMutableArray array];
    for (TCMMMUser *user in [[_session participants] objectForKey:aGroup]) {
        if (![[user userID] isEqualToString:myUserID]) {
            [result addObject:user];
        }
    }
    return result;
}

- (NSArray<TCMMMUser *> *)otherParticipants {
    return [self participantsInGroup:TCMMMSessionReadWriteGroupName];
}

- (NSArray<TCMMMUser *> *)readOnlyParticipants {
    return [self participantsInGroup:TCMMMSessionReadOnlyGroupName];
}

- (NSRange)selectedRangeOfUser:(TCMMMUser *)aUser {
    SelectionOperation *selectionOperation = [[aUser propertiesForSessionID:[_session sessionID]] objectForKey:@"SelectionOperation"];
    if (!selectionOperation) return NSMakeRange(NSNotFound, 0);
    NSRange range = [selectionOperation selectedRange];
    if (NSMaxRange(range) > _textStorage.length) return NSMakeRange(NSNotFound, 0);
    return range;
}

- (void)changeSelectionOfUserWithID:(NSString *)aUserID toRange:(NSRange)aRange {
    TCMMMUser *user = [[TCMMMUserManager sharedInstance] userForUserID:aUserID];
    NSMutableDictionary *properties = [user propertiesForSessionID:[_session sessionID]];
    if (properties) {
        SelectionOperation *selectionOperation = [properties objectForKey:@"SelectionOperation"];
        if (selectionOperation) {
            [selectionOperation setSelectedRange:aRange];
        } else {
            [properties setObject:[SelectionOperation selectionOperationWithRange:aRange userID:aUserID] forKey:@"SelectionOperation"];
        }
    }
    [self postParticipantsDidChange];
}

#pragma mark - Local editing

- (void)localSelectionDidChange:(NSRange)aRange {
    if (_isRemotelyEditingTextStorage || self.state != SEEiOSDocumentStateEditing) return;
    SelectionOperation *selectionOperation = [SelectionOperation selectionOperationWithRange:aRange userID:[TCMMMUserManager myUserID]];
    [_session documentDidApplyOperation:selectionOperation];
}

- (void)setComposingText:(BOOL)isComposing {
    if (isComposing == _isComposing) return;
    _isComposing = isComposing;
    if (isComposing) {
        [_session pauseProcessing];
    } else {
        [_session startProcessing];
    }
}

- (void)textStorage:(SEEiOSTextStorage *)aTextStorage willReplaceCharactersInRange:(NSRange)aRange withString:(NSString *)aString {
    [_session setLastReplacedAttributedString:[aTextStorage attributedSubstringFromRange:aRange]];
}

- (void)textStorage:(SEEiOSTextStorage *)aTextStorage didReplaceCharactersInRange:(NSRange)aRange withString:(NSString *)aString {
    NSString *myUserID = [TCMMMUserManager myUserID];
    TextOperation *textOperation = [TextOperation textOperationWithAffectedCharRange:aRange replacementString:aString userID:myUserID];
    if (!_isApplyingOperation) {
        NSRange newRange = NSMakeRange(aRange.location, aString.length);
        if (newRange.length) {
            [aTextStorage addAttributes:_baseAttributes range:newRange];
            [aTextStorage addAttribute:WrittenByUserIDAttributeName value:myUserID range:newRange];
            [aTextStorage addAttribute:ChangedByUserIDAttributeName value:myUserID range:newRange];
        }
        [_session documentDidApplyOperation:textOperation];
    }

    // move the other participants' selections along with the text
    TCMMMTransformator *transformator = [TCMMMTransformator sharedInstance];
    NSString *sessionID = [_session sessionID];
    BOOL didChangeAParticipant = NO;
    for (TCMMMUser *user in [[_session participants] objectForKey:TCMMMSessionReadWriteGroupName]) {
        SelectionOperation *selectionOperation = [[user propertiesForSessionID:sessionID] objectForKey:@"SelectionOperation"];
        if (selectionOperation) {
            NSRange oldRange = [selectionOperation selectedRange];
            [transformator transformOperation:selectionOperation serverOperation:textOperation];
            if (!NSEqualRanges(oldRange, [selectionOperation selectedRange])) {
                didChangeAParticipant = YES;
            }
        }
    }
    if (didChangeAParticipant) {
        [self postParticipantsDidChange];
    }
}

#pragma mark - SEEDocument

- (NSDictionary *)sessionInformation {
    // only asked for when hosting, which the iOS client does not do
    return @{
        @"DocumentMode" : _sessionInformation[@"DocumentMode"] ?: @"SEEMode.Base",
        @"LineEnding" : _sessionInformation[@"LineEnding"] ?: @1,
        @"TabWidth" : @(_tabWidth),
        @"UseTabs" : _sessionInformation[@"UseTabs"] ?: @NO,
        @"WrapLines" : @YES,
        @"WrapMode" : @0,
    };
}

- (void)endWithReason:(NSString *)aReason {
    if (self.state == SEEiOSDocumentStateEnded) return;
    self.endReason = aReason;
    self.state = SEEiOSDocumentStateEnded;
}

- (void)sessionDidReceiveKick:(TCMMMSession *)aSession {
    [self endWithReason:NSLocalizedString(@"The host removed you from this document.", nil)];
}

- (void)sessionDidReceiveClose:(TCMMMSession *)aSession {
    [self endWithReason:NSLocalizedString(@"The host closed this document.", nil)];
}

- (void)sessionDidLoseConnection:(TCMMMSession *)aSession {
    [self endWithReason:NSLocalizedString(@"The connection to the host was lost.", nil)];
}

- (void)sessionDidAcceptJoinRequest:(TCMMMSession *)aSession {
    [self postStateDidChange];
}

- (void)sessionDidDenyJoinRequest:(TCMMMSession *)aSession {
    [self endWithReason:NSLocalizedString(@"The host declined your request to join.", nil)];
}

- (void)sessionDidCancelInvitation:(TCMMMSession *)aSession {
    [self endWithReason:NSLocalizedString(@"The invitation was cancelled.", nil)];
}

- (void)sessionDidLeave:(TCMMMSession *)aSession {
    [self endWithReason:NSLocalizedString(@"You left this document.", nil)];
}

- (void)session:(TCMMMSession *)aSession didReceiveSessionInformation:(NSDictionary *)aSessionInformation {
    _sessionInformation = [aSessionInformation copy];
    NSNumber *tabWidth = aSessionInformation[@"TabWidth"];
    if ([tabWidth isKindOfClass:[NSNumber class]] && tabWidth.integerValue > 0) {
        _tabWidth = tabWidth.unsignedIntegerValue;
    }
    self.state = SEEiOSDocumentStateReceivingContent;
}

- (void)session:(TCMMMSession *)aSession didReceiveContent:(NSDictionary *)aContent {
    _isApplyingOperation = YES;
    _isRemotelyEditingTextStorage = YES;
    [_textStorage beginEditing];
    [_textStorage setContentByDictionaryRepresentation:[aContent objectForKey:@"TextStorage"]];
    NSRange wholeRange = NSMakeRange(0, _textStorage.length);
    if (wholeRange.length) {
        [_textStorage addAttributes:_baseAttributes range:wholeRange];
    }
    [_textStorage endEditing];
    _isRemotelyEditingTextStorage = NO;
    _isApplyingOperation = NO;
    self.state = SEEiOSDocumentStateEditing;
}

- (NSString *)preparedDisplayName {
    return self.displayName;
}

- (void)invalidateLayoutForRange:(NSRange)aRange {
    [self postParticipantsDidChange];
}

- (NSDictionary *)textStorageDictionaryRepresentation {
    return [_textStorage dictionaryRepresentationUsingEncoding:NSUTF8StringEncoding];
}

- (void)updateProxyWindow {
    [self postStateDidChange];
}

- (void)showWindows {
    [[NSNotificationCenter defaultCenter] postNotificationName:SEEiOSDocumentDidOpenNotification object:self];
}

- (NSSet *)userIDsOfContributors {
    NSMutableSet *result = [NSMutableSet set];
    NSRange attributeRange = NSMakeRange(0, 0);
    while (NSMaxRange(attributeRange) < _textStorage.length) {
        id userID = [_textStorage attribute:WrittenByUserIDAttributeName atIndex:NSMaxRange(attributeRange) effectiveRange:&attributeRange];
        if (userID) [result addObject:userID];
    }
    return result;
}

- (NSSet *)allUserIDs {
    NSMutableSet *result = [[self userIDsOfContributors] mutableCopy];
    [result unionSet:[[_session loggingState] participantIDs]];
    return result;
}

- (void)sendInitialUserStateViaMMState:(TCMMMState *)aState {
    NSString *sessionID = [_session sessionID];
    for (TCMMMUser *user in [[_session participants] objectForKey:TCMMMSessionReadWriteGroupName]) {
        SelectionOperation *selectionOperation = [[user propertiesForSessionID:sessionID] objectForKey:@"SelectionOperation"];
        if (selectionOperation) {
            [aState handleOperation:selectionOperation];
        }
    }
    NSRange selectedRange = self.editor ? [self.editor selectedRangeForDocument] : NSMakeRange(0, 0);
    [aState handleOperation:[SelectionOperation selectionOperationWithRange:selectedRange userID:[TCMMMUserManager myUserID]]];
}

- (BOOL)isReceivingContent {
    return self.state == SEEiOSDocumentStateReceivingContent;
}

- (void)validateEditability {
    [self postStateDidChange];
}

- (BOOL)handleOperation:(TCMMMOperation *)aOperation {
    if ([[aOperation operationID] isEqualToString:[TextOperation operationID]]) {
        TextOperation *operation = (TextOperation *)aOperation;
        if (NSMaxRange([operation affectedCharRange]) > _textStorage.length) {
            NSLog(@"User tried to change text outside the document bounds:%@ %@", operation, [[TCMMMUserManager sharedInstance] userForUserID:[operation userID]]);
            return NO;
        }

        _isApplyingOperation = YES;
        _isRemotelyEditingTextStorage = ![[aOperation userID] isEqualToString:[TCMMMUserManager myUserID]];
        id <SEEiOSDocumentEditor> editor = self.editor;
        SelectionOperation *mySelection = nil;
        if (_isRemotelyEditingTextStorage && editor) {
            mySelection = [SelectionOperation selectionOperationWithRange:[editor selectedRangeForDocument] userID:@"doesn't matter"];
        }

        NSRange newRange = NSMakeRange([operation affectedCharRange].location, [[operation replacementString] length]);
        [_textStorage beginEditing];
        [_textStorage replaceCharactersInRange:[operation affectedCharRange] withString:[operation replacementString]];
        if (newRange.length) {
            [_textStorage addAttributes:_baseAttributes range:newRange];
            [_textStorage addAttribute:WrittenByUserIDAttributeName value:[operation userID] range:newRange];
            [_textStorage addAttribute:ChangedByUserIDAttributeName value:[operation userID] range:newRange];
        }
        [_textStorage endEditing];

        if (mySelection) {
            [[TCMMMTransformator sharedInstance] transformOperation:mySelection serverOperation:aOperation];
            [editor setSelectedRangeFromDocument:[mySelection selectedRange]];
        }
        _isRemotelyEditingTextStorage = NO;
        _isApplyingOperation = NO;
    } else if ([[aOperation operationID] isEqualToString:[SelectionOperation operationID]]) {
        [self changeSelectionOfUserWithID:[aOperation userID] toRange:[(SelectionOperation *)aOperation selectedRange]];
    }
    return YES;
}

@end
