//  SEEiOSTextStorage.h
//  SubEthaEdit-iOS
//
//  NSTextStorage that reports every primitive character replacement, mirroring
//  the willReplace/didReplace delegate hooks of FullTextStorage on the Mac.

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@class SEEiOSTextStorage;

@protocol SEEiOSTextStorageEditObserver <NSObject>
- (void)textStorage:(SEEiOSTextStorage *)aTextStorage willReplaceCharactersInRange:(NSRange)aRange withString:(NSString *)aString;
- (void)textStorage:(SEEiOSTextStorage *)aTextStorage didReplaceCharactersInRange:(NSRange)aRange withString:(NSString *)aString;
@end

@interface SEEiOSTextStorage : NSTextStorage
@property (nonatomic, weak, nullable) id <SEEiOSTextStorageEditObserver> editObserver;
@end

NS_ASSUME_NONNULL_END
