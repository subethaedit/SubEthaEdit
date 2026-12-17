//  SEEiOSAttributedStringAdditions.m
//  SubEthaEdit-iOS
//
//  The Foundation-only subset of NSMutableAttributedStringSEEAdditions that the
//  networking layer needs (session content and logging state serialization).
//  The Mac implementation pulls in OgreKit and the syntax highlighter, so it is
//  not shared. Keep these in sync with NSMutableAttributedStringSEEAdditions.m.

#import <Foundation/Foundation.h>

NSString * const WrittenByUserIDAttributeName = @"WrittenByUserID";
NSString * const ChangedByUserIDAttributeName = @"ChangedByUserID";

@interface NSMutableAttributedString (SEEiOSAttributedStringAdditions)
- (void)setContentByDictionaryRepresentation:(NSDictionary *)aRepresentation;
@end

@interface NSAttributedString (SEEiOSAttributedStringAdditions)
- (NSMutableDictionary *)mutableDictionaryRepresentation;
- (NSDictionary *)dictionaryRepresentation;
- (NSDictionary *)dictionaryRepresentationUsingEncoding:(NSStringEncoding)anEncoding;
@end

@implementation NSMutableAttributedString (SEEiOSAttributedStringAdditions)

- (void)setContentByDictionaryRepresentation:(NSDictionary *)aRepresentation {
    [self beginEditing];
    NSString *string = [aRepresentation objectForKey:@"String"];
    if (string && [string isKindOfClass:[NSString class]]) {
        [self replaceCharactersInRange:NSMakeRange(0, [self length]) withString:string];
        NSRange wholeRange = NSMakeRange(0, [self length]);
        NSDictionary *attributes = [aRepresentation objectForKey:@"Attributes"];
        if ([attributes isKindOfClass:[NSDictionary class]]) {
            for (NSString *attributeName in attributes) {
                NSArray *attributeArray = [attributes objectForKey:attributeName];
                if (![attributeArray isKindOfClass:[NSArray class]]) continue;
                for (NSDictionary *attributeRun in attributeArray) {
                    if (![attributeRun isKindOfClass:[NSDictionary class]]) continue;
                    id value = [attributeRun objectForKey:@"val"];
                    NSNumber *location = [attributeRun objectForKey:@"loc"];
                    NSNumber *length = [attributeRun objectForKey:@"len"];
                    if (value && [location isKindOfClass:[NSNumber class]] && [length isKindOfClass:[NSNumber class]]) {
                        NSRange attributeRange = NSIntersectionRange(NSMakeRange([location unsignedIntValue], [length unsignedIntValue]), wholeRange);
                        if (attributeRange.length > 0) {
                            [self addAttribute:attributeName value:value range:attributeRange];
                        }
                    }
                }
            }
        }
    }
    [self endEditing];
}

@end

@implementation NSAttributedString (SEEiOSAttributedStringAdditions)

- (NSMutableDictionary *)mutableDictionaryRepresentation {
    NSMutableDictionary *dictionary = [NSMutableDictionary dictionary];
    [dictionary setObject:[[self string] copy] forKey:@"String"];
    NSMutableDictionary *attributeDictionary = [NSMutableDictionary new];
    NSRange wholeRange = NSMakeRange(0, [self length]);
    if (wholeRange.length) {
        for (NSString *attributeName in @[WrittenByUserIDAttributeName, ChangedByUserIDAttributeName]) {
            NSMutableArray *attributeArray = [NSMutableArray new];
            NSRange searchRange = NSMakeRange(0, 0);
            while (NSMaxRange(searchRange) < wholeRange.length) {
                id value = [self attribute:attributeName atIndex:NSMaxRange(searchRange) longestEffectiveRange:&searchRange inRange:wholeRange];
                if (value) {
                    [attributeArray addObject:@{
                        @"val" : value,
                        @"loc" : [NSNumber numberWithUnsignedInt:(unsigned int)searchRange.location],
                        @"len" : [NSNumber numberWithUnsignedInt:(unsigned int)searchRange.length],
                    }];
                }
            }
            if ([attributeArray count]) {
                [attributeDictionary setObject:attributeArray forKey:attributeName];
            }
        }
    }
    if ([attributeDictionary count]) {
        [dictionary setObject:attributeDictionary forKey:@"Attributes"];
    }
    return dictionary;
}

- (NSDictionary *)dictionaryRepresentation {
    return [self mutableDictionaryRepresentation];
}

- (NSDictionary *)dictionaryRepresentationUsingEncoding:(NSStringEncoding)anEncoding {
    NSMutableDictionary *representation = [self mutableDictionaryRepresentation];
    [representation setObject:[NSNumber numberWithUnsignedInt:(unsigned int)anEncoding] forKey:@"Encoding"];
    return representation;
}

@end
