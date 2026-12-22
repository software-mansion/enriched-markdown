#pragma once

#import "ENRMUIKit.h"

NS_ASSUME_NONNULL_BEGIN

/// Draws a horizontal rule's line across the full line width. It is as tall as
/// the font's line box, so the caret beside it keeps its usual height.
@interface ENRMInputRuleAttachment : NSTextAttachment

+ (instancetype)attachmentWithColor:(nullable RCTUIColor *)color thickness:(CGFloat)thickness;

- (BOOL)drawsColor:(nullable RCTUIColor *)color thickness:(CGFloat)thickness;

@end

NS_ASSUME_NONNULL_END
