#pragma once
#import "ENRMUIKit.h"

NS_ASSUME_NONNULL_BEGIN

@class StyleConfig;
@class ENRMStreamingEffects;

@interface TextViewLayoutManager : NSLayoutManager

@property (nonatomic, strong) StyleConfig *config;
/// Draws the backgrounds with what sits behind characters (inline code boxes, list markers) fading
/// with `effects` at `time`. No ivars: this class is set onto layout managers UIKit already made.
- (void)drawBackgroundForGlyphRange:(NSRange)glyphsToShow
                            atPoint:(CGPoint)origin
                            effects:(nullable ENRMStreamingEffects *)effects
                               time:(CFTimeInterval)time;

/// How much of the characters in `range` shows, on average: 1 unless they are animating.
- (CGFloat)visibilityOfCharactersInRange:(NSRange)range;
- (CGFloat)visibilityOfObjectAtIndex:(NSUInteger)index;

#if !TARGET_OS_OSX
/// Draws the glyphs in `color` instead of their own (a streaming effect).
- (void)drawGlyphsForGlyphRange:(NSRange)glyphRange atPoint:(CGPoint)origin color:(UIColor *)color;
#endif

@end

#ifdef __cplusplus
extern "C" {
#endif

/// Where `rect`, as TextKit laid it out in the container, is drawn: a clamp's last line can move or lose
/// characters to its "…". Only a rect within that line changes.
CGRect ENRMDrawnRect(NSLayoutManager *layoutManager, CGRect rect);
/// The "…" added to a clamp, as high as its line, when all of `characters` come after the text it follows;
/// CGRectZero otherwise.
CGRect ENRMClampEllipsisRect(NSLayoutManager *layoutManager, NSRange characters);
/// Where TextKit laid out what is drawn at `point` of the container.
CGPoint ENRMLaidOutPoint(NSLayoutManager *layoutManager, CGPoint point);

#ifdef __cplusplus
}
#endif

NS_ASSUME_NONNULL_END
