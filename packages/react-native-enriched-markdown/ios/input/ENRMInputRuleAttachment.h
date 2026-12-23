#pragma once

#import "ENRMUIKit.h"

NS_ASSUME_NONNULL_BEGIN

/// Takes a horizontal rule's line across the full line width and draws nothing:
/// ENRMInputRuleDrawer draws the line, as macOS never asks an attachment for its
/// image. It is as tall as the font's line box, so the caret beside it keeps its
/// usual height. A new color or thickness swaps the attachment, which redraws
/// the line.
@interface ENRMInputRuleAttachment : NSTextAttachment

+ (instancetype)attachmentWithColor:(nullable RCTUIColor *)color thickness:(CGFloat)thickness;

- (BOOL)drawsColor:(nullable RCTUIColor *)color thickness:(CGFloat)thickness;

@end

NS_ASSUME_NONNULL_END
