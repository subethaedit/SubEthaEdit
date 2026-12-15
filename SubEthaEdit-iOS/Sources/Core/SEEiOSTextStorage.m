//  SEEiOSTextStorage.m
//  SubEthaEdit-iOS

#import "SEEiOSTextStorage.h"

@implementation SEEiOSTextStorage {
    NSMutableAttributedString *_contents;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _contents = [NSMutableAttributedString new];
    }
    return self;
}

- (NSString *)string {
    return [_contents string];
}

- (NSDictionary<NSAttributedStringKey, id> *)attributesAtIndex:(NSUInteger)location effectiveRange:(NSRangePointer)range {
    return [_contents attributesAtIndex:location effectiveRange:range];
}

- (void)replaceCharactersInRange:(NSRange)range withString:(NSString *)str {
    id <SEEiOSTextStorageEditObserver> observer = self.editObserver;
    [observer textStorage:self willReplaceCharactersInRange:range withString:str];
    [self beginEditing];
    [_contents replaceCharactersInRange:range withString:str];
    [self edited:NSTextStorageEditedCharacters | NSTextStorageEditedAttributes range:range changeInLength:(NSInteger)str.length - (NSInteger)range.length];
    [self endEditing];
    [observer textStorage:self didReplaceCharactersInRange:range withString:str];
}

- (void)setAttributes:(NSDictionary<NSAttributedStringKey, id> *)attrs range:(NSRange)range {
    [self beginEditing];
    [_contents setAttributes:attrs range:range];
    [self edited:NSTextStorageEditedAttributes range:range changeInLength:0];
    [self endEditing];
}

@end
