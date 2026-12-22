#pragma once

#import "ENRMUIKit.h"

@class EnrichedMarkdownTextInput;

NS_ASSUME_NONNULL_BEGIN

extern NSString *const kENRMMarkdownPasteboardType;

@interface ENRMInputTextView : ENRMPlatformTextView
@property (nonatomic, weak, nullable) EnrichedMarkdownTextInput *markdownTextInput;
#if !TARGET_OS_OSX
- (void)performKeepingScrollPosition:(NS_NOESCAPE void (^)(void))changes;
#endif
@end

NS_ASSUME_NONNULL_END
