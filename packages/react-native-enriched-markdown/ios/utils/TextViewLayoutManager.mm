#import "TextViewLayoutManager.h"
#import "BlockquoteBorder.h"
#import "CodeBackground.h"
#import "CodeBlockBackground.h"
#import "ENRMStreamingEffects.h"
#import "ENRMTextViewport.h"
#import "ListMarkerDrawer.h"
#import "ParagraphStyleUtils.h"
#import "RuntimeKeys.h"
#import "StyleConfig.h"
#import <objc/runtime.h>

// This class is set onto layout managers the text view already made (ENRMTextViewSetup), so it has
// no ivars of its own: their storage would lie past the instance. Its state is associated instead.
@implementation TextViewLayoutManager

#if !TARGET_OS_OSX
static char kGlyphColorKey;

- (void)drawGlyphsForGlyphRange:(NSRange)glyphRange atPoint:(CGPoint)origin color:(UIColor *)color
{
  objc_setAssociatedObject(self, &kGlyphColorKey, color, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  [self drawGlyphsForGlyphRange:glyphRange atPoint:origin];
  objc_setAssociatedObject(self, &kGlyphColorKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (void)showCGGlyphs:(const CGGlyph *)glyphs
           positions:(const CGPoint *)positions
               count:(NSInteger)glyphCount
                font:(UIFont *)font
          textMatrix:(CGAffineTransform)textMatrix
          attributes:(NSDictionary<NSAttributedStringKey, id> *)attributes
           inContext:(CGContextRef)context
{
  UIColor *glyphColor = objc_getAssociatedObject(self, &kGlyphColorKey);
  if (glyphColor != nil) {
    NSMutableDictionary<NSAttributedStringKey, id> *colored = [attributes mutableCopy];
    colored[NSForegroundColorAttributeName] = glyphColor;
    attributes = colored;
    CGContextSetFillColorWithColor(context, glyphColor.CGColor);
  }
  [super showCGGlyphs:glyphs
            positions:positions
                count:glyphCount
                 font:font
           textMatrix:textMatrix
           attributes:attributes
            inContext:context];
}

// A text view drawing its text itself (ENRMTextViewportView) hears of what to redraw from here too.
// Called while the text storage edits too: nothing here may generate glyphs.
- (void)invalidateDisplayForGlyphRange:(NSRange)glyphRange
{
  [super invalidateDisplayForGlyphRange:glyphRange];
  id textView =
      self.textContainers.count > 0 ? objc_getAssociatedObject(self.textContainers.firstObject, kTextViewKey) : nil;
  if ([textView conformsToProtocol:@protocol(ENRMTextViewportView)]) {
    [(id<ENRMTextViewportView>)textView setNeedsDisplayFromGlyphIndex:glyphRange.location];
  }
}

// TextKit doesn't pass every character range on as a glyph range (an attachment resized after its
// first draw), so the tiles hear of the range here too.
- (void)invalidateDisplayForCharacterRange:(NSRange)charRange
{
  [super invalidateDisplayForCharacterRange:charRange];
  id textView =
      self.textContainers.count > 0 ? objc_getAssociatedObject(self.textContainers.firstObject, kTextViewKey) : nil;
  if ([textView conformsToProtocol:@protocol(ENRMTextViewportView)]) {
    [(id<ENRMTextViewportView>)textView setNeedsDisplayFromCharacterIndex:charRange.location];
  }
}
#endif

// Set only while a streaming text draws its backgrounds: associated, since the class has no ivars.
static char kDrawingEffectsKey;
static char kDrawingTimeKey;

- (void)drawBackgroundForGlyphRange:(NSRange)glyphsToShow
                            atPoint:(CGPoint)origin
                            effects:(ENRMStreamingEffects *)effects
                               time:(CFTimeInterval)time
{
  objc_setAssociatedObject(self, &kDrawingEffectsKey, effects, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  objc_setAssociatedObject(self, &kDrawingTimeKey, @(time), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  [self drawBackgroundForGlyphRange:glyphsToShow atPoint:origin];
  objc_setAssociatedObject(self, &kDrawingEffectsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  objc_setAssociatedObject(self, &kDrawingTimeKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (CGFloat)visibilityOfCharactersInRange:(NSRange)range
{
  ENRMStreamingEffects *effects = objc_getAssociatedObject(self, &kDrawingEffectsKey);
  if (!effects) {
    return 1;
  }
  return [effects visibilityOfCharactersInRange:range
                                           time:[objc_getAssociatedObject(self, &kDrawingTimeKey) doubleValue]];
}

- (CGFloat)visibilityOfObjectAtIndex:(NSUInteger)index
{
  ENRMStreamingEffects *effects = objc_getAssociatedObject(self, &kDrawingEffectsKey);
  if (!effects) {
    return 1;
  }
  return [effects objectOpacityAtIndex:index time:[objc_getAssociatedObject(self, &kDrawingTimeKey) doubleValue]];
}

- (void)drawBackgroundForGlyphRange:(NSRange)glyphsToShow atPoint:(CGPoint)origin
{
  NSTextStorage *storage = self.textStorage;
  NSTextContainer *textContainer =
      storage.length > 0 ? [self textContainerForGlyphAtIndex:glyphsToShow.location effectiveRange:NULL] : nil;
  // Fetched into locals so they don't disappear mid-method if setConfig: is called on another thread.
  StyleConfig *config = self.config;
  void (^drawTextBackground)(CGPoint) =
      ^(CGPoint textOrigin) { [super drawBackgroundForGlyphRange:glyphsToShow atPoint:textOrigin]; };
  if (!textContainer || !config) {
    [self drawAtPoint:origin followingClampedLine:drawTextBackground];
    return;
  }

  CodeBackground *codeBg = [self getCodeBackgroundWithConfig:config];
  CodeBlockBackground *codeBlockBg = [self getCodeBlockBackgroundWithConfig:config];
  void (^drawCodeBackground)(CGPoint) = ^(CGPoint textOrigin) {
    [codeBg drawBackgroundsForGlyphRange:glyphsToShow
                           layoutManager:self
                           textContainer:textContainer
                                 atPoint:textOrigin];
  };
#if TARGET_OS_OSX
  // AppKit draws the selection in super's pass, so the code boxes go first to stay under it.
  [self drawAtPoint:origin followingClampedLine:drawCodeBackground];
  [codeBlockBg drawBackgroundsForGlyphRange:glyphsToShow layoutManager:self textContainer:textContainer atPoint:origin];
  [self drawAtPoint:origin followingClampedLine:drawTextBackground];
#else
  [self drawAtPoint:origin followingClampedLine:drawTextBackground];
  [self drawAtPoint:origin followingClampedLine:drawCodeBackground];
  [codeBlockBg drawBackgroundsForGlyphRange:glyphsToShow layoutManager:self textContainer:textContainer atPoint:origin];
#endif

  BlockquoteBorder *quoteBorder = [self getBlockquoteBorderWithConfig:config];
  [quoteBorder drawBordersForGlyphRange:glyphsToShow layoutManager:self textContainer:textContainer atPoint:origin];

  ListMarkerDrawer *markerDrawer = [self getListMarkerDrawerWithConfig:config];
  [markerDrawer drawMarkersForGlyphRange:glyphsToShow layoutManager:self textContainer:textContainer atPoint:origin];
}

#pragma mark - Line clamp ellipsis

/// How a clamp's last line looks with the "…" TextKit leaves out of it.
typedef struct {
  NSRange text;  // the characters kept before the "…"
  CGRect line;   // the line fragment
  CGFloat shift; // how far the kept text moves to keep the line's alignment
  CGFloat x;     // the left end of the "…"
  BOOL isRTL;    // the "…" is left of the text
  BOOL trimmed;  // the line lost characters to the "…"
} ENRMClampedLine;

/// The missing "…" and the line it ends, or nil when none is missing or it would leave no text on the line.
/// The line loses its last characters only when it doesn't hold them and the "…".
- (nullable NSAttributedString *)clampEllipsisForLine:(ENRMClampedLine *)clamped
{
  NSRange text;
  NSAttributedString *ellipsis = ENRMMissingClampEllipsis(self, &text);
  if (ellipsis == nil) {
    return nil;
  }

  NSTextStorage *storage = self.textStorage;
  NSString *string = storage.string;
  NSTextContainer *container = self.textContainers.firstObject;
  NSUInteger lineGlyph = [self glyphIndexForCharacterAtIndex:text.location];
  CGRect line = [self lineFragmentRectForGlyphAtIndex:lineGlyph effectiveRange:NULL];
  NSParagraphStyle *style = [storage attribute:NSParagraphStyleAttributeName atIndex:text.location effectiveRange:NULL];
  NSRange paragraph = [string paragraphRangeForRange:NSMakeRange(text.location, 0)];

  // TextKit gives a natural paragraph the direction of its first strong character.
  NSWritingDirection direction = style.baseWritingDirection;
  if (style == nil || direction == NSWritingDirectionNatural) {
    direction = ENRMFirstStrongDirection([string substringWithRange:paragraph]);
  }
  BOOL isRTL =
      direction == NSWritingDirectionNatural ? ENRMParagraphIsRTL(style) : direction == NSWritingDirectionRightToLeft;
  NSTextAlignment alignment = style != nil ? style.alignment : NSTextAlignmentNatural;
  if (alignment == NSTextAlignmentNatural || alignment == NSTextAlignmentJustified) {
    alignment = ENRMParagraphIsRTL(style) ? NSTextAlignmentRight : NSTextAlignmentLeft;
  }

  CGRect (^boxOf)(NSRange) = ^CGRect(NSRange range) {
    if (range.length == 0) {
      return CGRectMake(CGRectGetMinX(line) + [self locationForGlyphAtIndex:lineGlyph].x, 0, 0, 0);
    }
    NSRange glyphs = [self glyphRangeForCharacterRange:range actualCharacterRange:NULL];
    return [self boundingRectForGlyphRange:glyphs inTextContainer:container];
  };
  CGRect whole = boxOf(text);
  CGFloat head = text.location == paragraph.location ? style.firstLineHeadIndent : style.headIndent;
  CGFloat tail = -MIN(0, style.tailIndent);
  CGFloat left = MIN(CGRectGetMinX(whole), CGRectGetMinX(line) + container.lineFragmentPadding + (isRTL ? tail : head));
  CGFloat right =
      MAX(CGRectGetMaxX(whole), CGRectGetMaxX(line) - container.lineFragmentPadding - (isRTL ? head : tail));

  NSCharacterSet *visible = NSCharacterSet.whitespaceAndNewlineCharacterSet.invertedSet;
  CGRect box = whole;
  NSUInteger wholeLength = text.length;
  CGFloat ellipsisWidth = ceil(ellipsis.size.width);
  while (text.length > 0 && CGRectGetWidth(box) + ellipsisWidth > right - left + 0.01) {
    NSUInteger last = [string rangeOfComposedCharacterSequenceAtIndex:NSMaxRange(text) - 1].location;
    NSRange lastVisible = [string rangeOfCharacterFromSet:visible
                                                  options:NSBackwardsSearch
                                                    range:NSMakeRange(text.location, last - text.location)];
    if (lastVisible.location == NSNotFound) {
      return nil; // Nothing would be left of the line, such as an image as wide as the view.
    }
    text.length = NSMaxRange(lastVisible) - text.location;
    box = boxOf(text);
    ellipsis = ENRMClampEllipsisAfterText(storage, text);
    ellipsisWidth = ceil(ellipsis.size.width);
  }

  // The kept text and its "…" stand where the alignment puts them as one.
  CGFloat width = CGRectGetWidth(box) + ellipsisWidth;
  CGFloat start = CGRectGetMinX(whole);
  if (alignment == NSTextAlignmentRight) {
    start = CGRectGetMaxX(whole) - width;
  } else if (alignment == NSTextAlignmentCenter) {
    start = CGRectGetMidX(whole) - width / 2;
  }
  start = MAX(left, MIN(start, right - width));
  clamped->isRTL = isRTL;
  clamped->trimmed = text.length < wholeLength;
  CGFloat shift = start + (isRTL ? ellipsisWidth : 0) - CGRectGetMinX(box);
  clamped->text = text;
  clamped->line = line;
  clamped->shift = fabs(shift) < 0.01 ? 0 : shift;
  clamped->x = isRTL ? start : start + CGRectGetWidth(box);
  return ellipsis;
}

/// Runs `draw`, which draws behind the text, with the origin to draw at: once, or apart for the lines
/// above a clamp's last line and for that line when its text moves or loses characters to the "…".
- (void)drawAtPoint:(CGPoint)origin followingClampedLine:(void (^)(CGPoint origin))draw
{
  ENRMClampedLine clamped;
  CGContextRef context = UIGraphicsGetCurrentContext();
  NSAttributedString *ellipsis = context != NULL ? [self clampEllipsisForLine:&clamped] : nil;
  if (ellipsis == nil || (clamped.shift == 0 && !clamped.trimmed)) {
    draw(origin);
    return;
  }
  CGRect clip = CGContextGetClipBoundingBox(context);
  CGRect above, last, hidden;
  CGRectDivide(clip, &above, &last, MAX(0, origin.y + CGRectGetMinY(clamped.line) - CGRectGetMinY(clip)),
               CGRectMinYEdge);
  if (clamped.trimmed && clamped.isRTL) {
    CGFloat textStart = origin.x + clamped.x + ceil(ellipsis.size.width);
    CGRectDivide(last, &last, &hidden, MAX(0, CGRectGetMaxX(last) - textStart), CGRectMaxXEdge);
  } else if (clamped.trimmed) {
    CGRectDivide(last, &last, &hidden, MAX(0, origin.x + clamped.x - CGRectGetMinX(last)), CGRectMinXEdge);
  }
  CGContextSaveGState(context);
  CGContextClipToRect(context, above);
  draw(origin);
  CGContextRestoreGState(context);
  CGContextSaveGState(context);
  CGContextClipToRect(context, last);
  draw(CGPointMake(origin.x + clamped.shift, origin.y));
  CGContextRestoreGState(context);
}

// Draws the "…" TextKit leaves out of a clamp that cuts the text at a line break.
- (void)drawGlyphsForGlyphRange:(NSRange)glyphsToShow atPoint:(CGPoint)origin
{
  ENRMClampedLine clamped;
  NSAttributedString *ellipsis = [self clampEllipsisForLine:&clamped];
  if (ellipsis == nil) {
    [super drawGlyphsForGlyphRange:glyphsToShow atPoint:origin];
    return;
  }

  NSTextStorage *storage = self.textStorage;
  NSTextContainer *container = self.textContainers.firstObject;
  NSRange text = clamped.text;
  CGRect line = clamped.line;
  NSUInteger lineGlyph = [self glyphIndexForCharacterAtIndex:text.location];

  // The glyph the ellipsis follows. A line can be drawn in parts: the one with this glyph draws it.
  NSUInteger anchorCharacter = text.length > 0 ? NSMaxRange(text) - 1 : text.location;
  NSUInteger anchor = [self glyphIndexForCharacterAtIndex:anchorCharacter];
  NSRange above = NSIntersectionRange(glyphsToShow, NSMakeRange(0, lineGlyph));
  if (above.length > 0) {
    [super drawGlyphsForGlyphRange:above atPoint:origin];
  }
  NSRange kept =
      NSIntersectionRange(glyphsToShow, NSMakeRange(lineGlyph, text.length > 0 ? anchor + 1 - lineGlyph : 0));
  if (kept.length > 0) {
    [super drawGlyphsForGlyphRange:kept atPoint:CGPointMake(origin.x + clamped.shift, origin.y)];
  }
  if (!NSLocationInRange(anchor, glyphsToShow)) {
    return;
  }

  CGPoint location = [self locationForGlyphAtIndex:anchor];
  CGFloat baseline = CGRectGetMinY(line) + location.y;
  // An attachment sits on the bottom edge of its bounds, not on the baseline.
  NSTextAttachment *attachment = [storage attribute:NSAttachmentAttributeName
                                            atIndex:anchorCharacter
                                     effectiveRange:NULL];
  if (attachment != nil) {
    baseline += [attachment attachmentBoundsForTextContainer:container
                                        proposedLineFragment:line
                                               glyphPosition:location
                                              characterIndex:anchorCharacter]
                    .origin.y;
  }
#if !TARGET_OS_OSX
  UIColor *glyphColor = objc_getAssociatedObject(self, &kGlyphColorKey);
  if (glyphColor != nil) {
    NSMutableAttributedString *colored = [ellipsis mutableCopy];
    [colored addAttribute:NSForegroundColorAttributeName value:glyphColor range:NSMakeRange(0, colored.length)];
    ellipsis = colored;
  }
#endif
  // Without NSStringDrawingUsesLineFragmentOrigin the rect's origin is the baseline.
  [ellipsis drawWithRect:CGRectMake(origin.x + clamped.x, origin.y + baseline, ceil(ellipsis.size.width), 0)
                 options:0
                 context:nil];
}

#pragma mark - Decoration baseline correction

/// Returns the NSBaselineOffsetAttributeName value for the first character in
/// the given glyph range, or 0 when the attribute is absent.
///
/// applyBaselineOffset (ParagraphStyleUtils) shifts glyphs upward so text is
/// vertically centered within a line height larger than the font's natural
/// height.  TextKit 1 does not account for this shift when drawing underline
/// and strikethrough decorations — it draws them at the original, unshifted
/// baseline.  Reading the attribute here lets the draw overrides below
/// compensate by the same amount.
- (CGFloat)baselineShiftForGlyphRange:(NSRange)glyphRange
{
  NSTextStorage *storage = self.textStorage;
  if (!storage || storage.length == 0)
    return 0;

  NSUInteger charIndex = [self characterIndexForGlyphAtIndex:glyphRange.location];
  if (charIndex >= storage.length)
    return 0;

  NSNumber *offset = [storage attribute:NSBaselineOffsetAttributeName atIndex:charIndex effectiveRange:NULL];
  return offset ? offset.doubleValue : 0;
}

- (void)drawUnderlineForGlyphRange:(NSRange)glyphRange
                     underlineType:(NSUnderlineStyle)underlineVal
                    baselineOffset:(CGFloat)baselineOffset
                  lineFragmentRect:(CGRect)lineRect
            lineFragmentGlyphRange:(NSRange)lineGlyphRange
                   containerOrigin:(CGPoint)containerOrigin
{
  CGFloat shift = [self baselineShiftForGlyphRange:glyphRange];
  [super drawUnderlineForGlyphRange:glyphRange
                      underlineType:underlineVal
                     baselineOffset:baselineOffset + shift
                   lineFragmentRect:lineRect
             lineFragmentGlyphRange:lineGlyphRange
                    containerOrigin:containerOrigin];
}

- (void)drawStrikethroughForGlyphRange:(NSRange)glyphRange
                     strikethroughType:(NSUnderlineStyle)strikethroughVal
                        baselineOffset:(CGFloat)baselineOffset
                      lineFragmentRect:(CGRect)lineRect
                lineFragmentGlyphRange:(NSRange)lineGlyphRange
                       containerOrigin:(CGPoint)containerOrigin
{
  CGFloat shift = [self baselineShiftForGlyphRange:glyphRange];
  [super drawStrikethroughForGlyphRange:glyphRange
                      strikethroughType:strikethroughVal
                         baselineOffset:baselineOffset + shift
                       lineFragmentRect:lineRect
                 lineFragmentGlyphRange:lineGlyphRange
                        containerOrigin:containerOrigin];
}

#pragma mark - Safe Property Accessors

// We split these into explicit methods to avoid the 'code 257' pointer corruption
// that can happen with generic 'id' factory blocks.

- (CodeBackground *)getCodeBackgroundWithConfig:(StyleConfig *)config
{
  CodeBackground *obj = objc_getAssociatedObject(self, kCodeBackgroundKey);
  if (!obj) {
    obj = [[CodeBackground alloc] initWithConfig:config];
    objc_setAssociatedObject(self, kCodeBackgroundKey, obj, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  }
  return obj;
}

- (BlockquoteBorder *)getBlockquoteBorderWithConfig:(StyleConfig *)config
{
  BlockquoteBorder *obj = objc_getAssociatedObject(self, kBlockquoteBorderKey);
  if (!obj) {
    obj = [[BlockquoteBorder alloc] initWithConfig:config];
    objc_setAssociatedObject(self, kBlockquoteBorderKey, obj, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  }
  return obj;
}

- (ListMarkerDrawer *)getListMarkerDrawerWithConfig:(StyleConfig *)config
{
  ListMarkerDrawer *obj = objc_getAssociatedObject(self, kListMarkerDrawerKey);
  if (!obj) {
    obj = [[ListMarkerDrawer alloc] initWithConfig:config];
    objc_setAssociatedObject(self, kListMarkerDrawerKey, obj, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  }
  return obj;
}

- (CodeBlockBackground *)getCodeBlockBackgroundWithConfig:(StyleConfig *)config
{
  CodeBlockBackground *obj = objc_getAssociatedObject(self, kCodeBlockBackgroundKey);
  if (!obj) {
    obj = [[CodeBlockBackground alloc] initWithConfig:config];
    objc_setAssociatedObject(self, kCodeBlockBackgroundKey, obj, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  }
  return obj;
}

#pragma mark - Configuration

- (StyleConfig *)config
{
  return objc_getAssociatedObject(self, kStyleConfigKey);
}

- (void)setConfig:(StyleConfig *)config
{
  // We use the same key but clear dependencies first to ensure no stale pointers exist
  objc_setAssociatedObject(self, kCodeBackgroundKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  objc_setAssociatedObject(self, kCodeBlockBackgroundKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  objc_setAssociatedObject(self, kBlockquoteBorderKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  objc_setAssociatedObject(self, kListMarkerDrawerKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

  objc_setAssociatedObject(self, kStyleConfigKey, config, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

  // Force a full redraw
  [self invalidateDisplayForCharacterRange:NSMakeRange(0, self.textStorage.length)];
}

@end

/// Whether `layoutManager` adds a "…" to a clamp's last line and `y` is in that line or below it.
static BOOL ENRMGetClampedLine(NSLayoutManager *layoutManager, CGFloat y, ENRMClampedLine *clamped)
{
  return [layoutManager respondsToSelector:@selector(clampEllipsisForLine:)] &&
         [(TextViewLayoutManager *)layoutManager clampEllipsisForLine:clamped] != nil &&
         y >= CGRectGetMinY(clamped->line);
}

CGRect ENRMDrawnRect(NSLayoutManager *layoutManager, CGRect rect)
{
  ENRMClampedLine clamped;
  if (CGRectIsEmpty(rect) || !ENRMGetClampedLine(layoutManager, CGRectGetMidY(rect), &clamped) ||
      CGRectGetMinY(rect) < CGRectGetMinY(clamped.line) - 0.01) {
    return rect;
  }
  if (clamped.trimmed) {
    NSRange glyphs = [layoutManager glyphRangeForCharacterRange:clamped.text actualCharacterRange:NULL];
    CGRect kept = [layoutManager boundingRectForGlyphRange:glyphs
                                           inTextContainer:layoutManager.textContainers.firstObject];
    CGFloat left = MAX(CGRectGetMinX(rect), CGRectGetMinX(kept));
    CGFloat right = MIN(CGRectGetMaxX(rect), CGRectGetMaxX(kept));
    rect = CGRectMake(left, CGRectGetMinY(rect), MAX(0, right - left), CGRectGetHeight(rect));
  }
  return CGRectOffset(rect, clamped.shift, 0);
}

CGRect ENRMClampEllipsisRect(NSLayoutManager *layoutManager, NSRange characters)
{
  if (![layoutManager respondsToSelector:@selector(clampEllipsisForLine:)]) {
    return CGRectZero;
  }
  ENRMClampedLine clamped;
  NSAttributedString *ellipsis = [(TextViewLayoutManager *)layoutManager clampEllipsisForLine:&clamped];
  if (ellipsis == nil || characters.location < NSMaxRange(clamped.text)) {
    return CGRectZero;
  }
  return CGRectMake(clamped.x, CGRectGetMinY(clamped.line), ceil(ellipsis.size.width), CGRectGetHeight(clamped.line));
}

CGPoint ENRMLaidOutPoint(NSLayoutManager *layoutManager, CGPoint point)
{
  ENRMClampedLine clamped;
  return ENRMGetClampedLine(layoutManager, point.y, &clamped) ? CGPointMake(point.x - clamped.shift, point.y) : point;
}
