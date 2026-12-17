//  SEEiOSCompatibility.m
//  SubEthaEdit-iOS

#import "SEEiOSCompatibility.h"

@implementation NSObject (SEEiOSCompatibility)

- (BOOL)isEqualTo:(id)anObject {
    return [self isEqual:anObject];
}

@end
