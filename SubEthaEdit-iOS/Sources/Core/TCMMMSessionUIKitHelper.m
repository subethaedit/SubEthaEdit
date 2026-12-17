//  TCMMMSessionUIKitHelper.m
//  SubEthaEdit-iOS

#import "TCMMMSessionUIKitHelper.h"
#import "SEEiOSDocument.h"
#import <AudioToolbox/AudioToolbox.h>

@implementation TCMMMSessionUIKitHelper

- (void)playSoundNamed:(NSString *)name {
}

- (void)playBeep {
}

- (void)addProxyDocumentWithSession:(TCMMMSession *)session {
    SEEiOSDocument *document = [[SEEiOSDocument alloc] initWithSession:session];
    [document showWindows];
}

@end
