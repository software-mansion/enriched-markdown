#pragma once

#import "ENRMInputDecorationDrawer.h"
#import "ENRMInputFormatterStyle.h"
#import "ENRMUIKit.h"

NS_ASSUME_NONNULL_BEGIN

/// Draws an admonition: the background behind its lines, the bar at the start of
/// each line, and the icon and title above its first line.
@interface ENRMInputAdmonitionDrawer : NSObject <ENRMInputDecorationDrawer>

@property (nonatomic, strong, nullable) ENRMInputFormatterStyle *style;
/// The kind of the empty last line, which has no character to carry its block.
/// NSNotFound when that line is not an admonition line.
@property (nonatomic, assign) NSInteger trailingKind;
@property (nonatomic, assign) BOOL trailingStartsAdmonition;
@property (nonatomic, assign) BOOL trailingRTL;
@property (nonatomic, readonly) CGFloat trailingLineTopInset;

/// The header space above a line fragment: non-zero on the first fragment of an admonition's first line.
- (CGFloat)topInsetForLineWithCharacterRange:(NSRange)characters
                                   paragraph:(NSRange)paragraph
                                   inStorage:(NSTextStorage *)storage;

- (void)drawBackgroundForGlyphRange:(NSRange)glyphRange
                      layoutManager:(NSLayoutManager *)layoutManager
                            atPoint:(CGPoint)origin;

#if !TARGET_OS_OSX
- (void)showTrailingLineInTextView:(UITextView *)textView layoutManager:(NSLayoutManager *)layoutManager;
- (void)hideTrailingLine;
#endif

@end

NS_ASSUME_NONNULL_END
