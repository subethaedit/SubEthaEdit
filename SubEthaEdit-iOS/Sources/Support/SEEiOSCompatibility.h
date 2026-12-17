//  SEEiOSCompatibility.h
//  SubEthaEdit-iOS
//
//  Small Foundation-on-macOS conveniences the shared sources rely on that are
//  not available on iOS.

#import <Foundation/Foundation.h>

@interface NSObject (SEEiOSCompatibility)
// -isEqualTo: comes from NSScriptWhoseTests on macOS only.
- (BOOL)isEqualTo:(id)anObject;
@end
