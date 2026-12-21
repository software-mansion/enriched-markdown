#import "CodeBackground.h"
#import "ENRMUIKit.h"
#import "RenderContext.h"
#import "TextViewLayoutManager.h"

NSString *const CodeAttributeName = @"Code";

static const CGFloat kCodeBackgroundCornerRadius = 4.0;
static const CGFloat kCodeBackgroundBorderWidth = 0.5;
static const CGFloat kCodeBackgroundPaddingH = 2.0;

void ENRMEnumerateWholeRuns(NSAttributedString *text, NSString *name, NSRange range, void (^block)(NSRange run))
{
  NSRange all = NSMakeRange(0, text.length);
  [text enumerateAttribute:name
                   inRange:range
                   options:0
                usingBlock:^(id value, NSRange run, BOOL *stop) {
                  if (!value || run.length == 0)
                    return;
                  if (run.location == range.location || NSMaxRange(run) == NSMaxRange(range)) {
                    [text attribute:name atIndex:run.location longestEffectiveRange:&run inRange:all];
                  }
                  block(run);
                }];
}

@implementation CodeBackground {
  StyleConfig *_config;
}

- (instancetype)initWithConfig:(StyleConfig *)config
{
  self = [super init];
  if (self) {
    _config = config;
  }
  return self;
}

- (void)drawBackgroundsForGlyphRange:(NSRange)glyphsToShow
                       layoutManager:(NSLayoutManager *)layoutManager
                       textContainer:(NSTextContainer *)textContainer
                             atPoint:(CGPoint)origin
{
  RCTUIColor *backgroundColor = _config.codeBackgroundColor;
  if (!backgroundColor)
    return;

  NSTextStorage *textStorage = layoutManager.textStorage;
  NSRange charRange = [layoutManager characterRangeForGlyphRange:glyphsToShow actualGlyphRange:NULL];
  if (charRange.location == NSNotFound || charRange.length == 0)
    return;

  RCTUIColor *borderColor = _config.codeBorderColor;
  ENRMEnumerateWholeRuns(textStorage, CodeAttributeName, charRange, ^(NSRange range) {
    [self drawCodeBackgroundForRange:range
                       layoutManager:layoutManager
                       textContainer:textContainer
                             atPoint:origin
                     backgroundColor:backgroundColor
                         borderColor:borderColor];
  });
}

- (void)drawCodeBackgroundForRange:(NSRange)range
                     layoutManager:(NSLayoutManager *)layoutManager
                     textContainer:(NSTextContainer *)textContainer
                           atPoint:(CGPoint)origin
                   backgroundColor:(RCTUIColor *)backgroundColor
                       borderColor:(RCTUIColor *)borderColor
{
  NSRange glyphRange = [layoutManager glyphRangeForCharacterRange:range actualCharacterRange:NULL];
  if (glyphRange.location == NSNotFound || glyphRange.length == 0)
    return;

  CGFloat referenceHeight = [self findReferenceHeightForRange:range textStorage:layoutManager.textStorage];
  BOOL rightToLeft = [self isRightToLeftAtIndex:range.location textStorage:layoutManager.textStorage];

  [layoutManager
      enumerateLineFragmentsForGlyphRange:glyphRange
                               usingBlock:^(CGRect rect, CGRect usedRect, NSTextContainer *tc, NSRange lineRange,
                                            BOOL *stop) {
                                 NSRange intersect = NSIntersectionRange(lineRange, glyphRange);
                                 if (intersect.length == 0)
                                   return;

                                 BOOL isFirst = (intersect.location == glyphRange.location);
                                 BOOL isLast = (NSMaxRange(intersect) == NSMaxRange(glyphRange));

                                 CGRect finalRect;
                                 if (isFirst || isLast) {
                                   // Precise bounds are only required for the start and end of the span
                                   CGRect textRect = [layoutManager boundingRectForGlyphRange:intersect
                                                                              inTextContainer:textContainer];
                                   finalRect = CGRectMake(textRect.origin.x + origin.x, textRect.origin.y + origin.y,
                                                          textRect.size.width, textRect.size.height);

                                   // For multi-line, extend the first line to the edge the run wraps from: the
                                   // right in left-to-right text, the left in right-to-left text.
                                   if (isFirst && !isLast) {
                                     if (rightToLeft) {
                                       CGFloat lineMinX = usedRect.origin.x + origin.x;
                                       finalRect.size.width += finalRect.origin.x - lineMinX;
                                       finalRect.origin.x = lineMinX;
                                     } else {
                                       finalRect.size.width =
                                           (usedRect.origin.x + usedRect.size.width + origin.x) - finalRect.origin.x;
                                     }
                                   }
                                 } else {
                                   // OPTIMIZATION: Middle lines use the usedRect of the fragment directly
                                   finalRect = CGRectMake(usedRect.origin.x + origin.x, usedRect.origin.y + origin.y,
                                                          usedRect.size.width, usedRect.size.height);
                                 }

                                 // Ensure consistent height and no gaps
                                 if (finalRect.size.height < referenceHeight) {
                                   finalRect.size.height = referenceHeight;
                                 }

                                 // The run starts on the right in right-to-left text, so its first fragment is
                                 // closed there and its last fragment on the left.
                                 BOOL closedLeft = rightToLeft ? isLast : isFirst;
                                 BOOL closedRight = rightToLeft ? isFirst : isLast;

                                 // Closed ends stand kCodeBackgroundPaddingH off the text, within the line.
                                 if (closedLeft) {
                                   CGFloat newX = MAX(origin.x, finalRect.origin.x - kCodeBackgroundPaddingH);
                                   finalRect.size.width += (finalRect.origin.x - newX);
                                   finalRect.origin.x = newX;
                                 }
                                 if (closedRight) {
                                   CGFloat maxX = origin.x + textContainer.size.width;
                                   CGFloat newMaxX = MIN(maxX, CGRectGetMaxX(finalRect) + kCodeBackgroundPaddingH);
                                   finalRect.size.width = MAX(0, newMaxX - finalRect.origin.x);
                                 }

                                 // A streaming effect's characters take their box with them.
                                 CGFloat visibility = 1;
                                 if ([layoutManager isKindOfClass:[TextViewLayoutManager class]]) {
                                   NSRange characters = [layoutManager characterRangeForGlyphRange:intersect
                                                                                  actualGlyphRange:NULL];
                                   visibility = [(TextViewLayoutManager *)layoutManager
                                       visibilityOfCharactersInRange:characters];
                                 }
                                 if (visibility <= 0) {
                                   return;
                                 }
                                 CGContextRef context = UIGraphicsGetCurrentContext();
                                 CGContextSaveGState(context);
                                 CGContextSetAlpha(context, visibility);
                                 [self drawBackgroundAndBorders:finalRect
                                                backgroundColor:backgroundColor
                                                    borderColor:borderColor
                                                     closedLeft:closedLeft
                                                    closedRight:closedRight];
                                 CGContextRestoreGState(context);
                               }];
}

#pragma mark - Drawing Logic

- (void)drawBackgroundAndBorders:(CGRect)rect
                 backgroundColor:(RCTUIColor *)backgroundColor
                     borderColor:(RCTUIColor *)borderColor
                      closedLeft:(BOOL)closedLeft
                     closedRight:(BOOL)closedRight
{
  UIBezierPath *path = [self pathForRect:rect closedLeft:closedLeft closedRight:closedRight];
  [backgroundColor setFill];
  [path fill];

  if (borderColor) {
    [borderColor setStroke];
    UIBezierPath *strokePath = (closedLeft && closedRight)
                                   ? path
                                   : [self openBorderPathForRect:rect closedLeft:closedLeft closedRight:closedRight];
    strokePath.lineWidth = kCodeBackgroundBorderWidth;
    BezierPathSetRoundStyle(strokePath);
    [strokePath stroke];
  }
}

- (UIBezierPath *)pathForRect:(CGRect)rect closedLeft:(BOOL)closedLeft closedRight:(BOOL)closedRight
{
#if !TARGET_OS_OSX
  UIRectCorner corners = 0;
  if (closedLeft)
    corners |= (UIRectCornerTopLeft | UIRectCornerBottomLeft);
  if (closedRight)
    corners |= (UIRectCornerTopRight | UIRectCornerBottomRight);

  return [UIBezierPath bezierPathWithRoundedRect:rect
                               byRoundingCorners:corners
                                     cornerRadii:CGSizeMake(kCodeBackgroundCornerRadius, kCodeBackgroundCornerRadius)];
#else
  // NSBezierPath doesn't support per-corner rounding — use uniform corner radius
  CGFloat cornerRadius = (closedLeft || closedRight) ? kCodeBackgroundCornerRadius : 0;
  return UIBezierPathWithRoundedRect(rect, cornerRadius);
#endif
}

- (UIBezierPath *)openBorderPathForRect:(CGRect)rect closedLeft:(BOOL)closedLeft closedRight:(BOOL)closedRight
{
  UIBezierPath *path = [UIBezierPath bezierPath];
  CGFloat r = kCodeBackgroundCornerRadius;
  CGFloat inset = kCodeBackgroundBorderWidth / 2.0;
  CGRect insetRect = CGRectInset(rect, inset, inset);

  if (closedLeft) {
    [path moveToPoint:CGPointMake(CGRectGetMaxX(rect), insetRect.origin.y)];
    BezierPathAddLine(path, CGPointMake(insetRect.origin.x + r, insetRect.origin.y));
    BezierPathAddQuadCurve(path, CGPointMake(insetRect.origin.x, insetRect.origin.y + r),
                           CGPointMake(insetRect.origin.x, insetRect.origin.y));
    BezierPathAddLine(path, CGPointMake(insetRect.origin.x, CGRectGetMaxY(insetRect) - r));
    BezierPathAddQuadCurve(path, CGPointMake(insetRect.origin.x + r, CGRectGetMaxY(insetRect)),
                           CGPointMake(insetRect.origin.x, CGRectGetMaxY(insetRect)));
    BezierPathAddLine(path, CGPointMake(CGRectGetMaxX(rect), CGRectGetMaxY(insetRect)));
  } else if (closedRight) {
    [path moveToPoint:CGPointMake(rect.origin.x, insetRect.origin.y)];
    BezierPathAddLine(path, CGPointMake(CGRectGetMaxX(insetRect) - r, insetRect.origin.y));
    BezierPathAddQuadCurve(path, CGPointMake(CGRectGetMaxX(insetRect), insetRect.origin.y + r),
                           CGPointMake(CGRectGetMaxX(insetRect), insetRect.origin.y));
    BezierPathAddLine(path, CGPointMake(CGRectGetMaxX(insetRect), CGRectGetMaxY(insetRect) - r));
    BezierPathAddQuadCurve(path, CGPointMake(CGRectGetMaxX(insetRect) - r, CGRectGetMaxY(insetRect)),
                           CGPointMake(CGRectGetMaxX(insetRect), CGRectGetMaxY(insetRect)));
    BezierPathAddLine(path, CGPointMake(rect.origin.x, CGRectGetMaxY(insetRect)));
  } else {
    [path moveToPoint:CGPointMake(rect.origin.x, insetRect.origin.y)];
    BezierPathAddLine(path, CGPointMake(CGRectGetMaxX(rect), insetRect.origin.y));
    [path moveToPoint:CGPointMake(rect.origin.x, CGRectGetMaxY(insetRect))];
    BezierPathAddLine(path, CGPointMake(CGRectGetMaxX(rect), CGRectGetMaxY(insetRect)));
  }
  return path;
}

#pragma mark - Helpers

- (BOOL)isRightToLeftAtIndex:(NSUInteger)index textStorage:(NSTextStorage *)textStorage
{
  if (index >= textStorage.length) {
    return NO;
  }
  NSParagraphStyle *style = [textStorage attribute:NSParagraphStyleAttributeName atIndex:index effectiveRange:NULL];
  NSWritingDirection direction = style ? style.baseWritingDirection : NSWritingDirectionNatural;
  if (direction == NSWritingDirectionNatural) {
    direction = [NSParagraphStyle defaultWritingDirectionForLanguage:nil];
  }
  return direction == NSWritingDirectionRightToLeft;
}

- (CGFloat)findReferenceHeightForRange:(NSRange)range textStorage:(NSTextStorage *)textStorage
{
  if (range.location == NSNotFound || range.length == 0 || !textStorage) {
    return [_config paragraphFontSize] * 1.2;
  }
  NSNumber *lineHeightValue = [textStorage attribute:@"BlockLineHeight" atIndex:range.location effectiveRange:NULL];
  return lineHeightValue ? [lineHeightValue doubleValue] : ([_config paragraphFontSize] * 1.2);
}

@end