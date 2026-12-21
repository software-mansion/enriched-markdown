#pragma once

#import "ENRMInputDecorationDrawer.h"
#import "ENRMInputFormatterStyle.h"
#import "ENRMUIKit.h"

NS_ASSUME_NONNULL_BEGIN

/// Fills the bar at the start of a quote or admonition line.
void ENRMInputFillQuoteBar(CGRect lineRect, RCTUIColor *_Nullable color, CGFloat width,
                           NSTextContainer *_Nullable container, CGPoint origin, BOOL rtl);

/// Draws the bar at the start of each quote line.
@interface ENRMInputBlockquoteDrawer : NSObject <ENRMInputDecorationDrawer>

@property (nonatomic, strong, nullable) ENRMInputFormatterStyle *style;
/// Whether the empty last line is a quote line, which has no character to carry its block.
@property (nonatomic, assign) BOOL trailingQuote;
@property (nonatomic, assign) BOOL trailingQuoteRTL;

#if !TARGET_OS_OSX
- (void)showTrailingQuoteInTextView:(UITextView *)textView
                      textContainer:(NSTextContainer *)container
                           lineRect:(CGRect)lineRect;
- (void)hideTrailingQuote;
#endif

@end

NS_ASSUME_NONNULL_END
