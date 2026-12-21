#import "ENRMInputAdmonitionDrawer.h"
#import "ENRMAdmonitionIcons.h"
#import "ENRMInputBlockType.h"
#import "ParagraphStyleUtils.h"

static const CGFloat kENRMInputAdmonitionTitleGapRatio = 0.4;

#if !TARGET_OS_OSX

@interface ENRMInputAdmonitionDrawer ()
- (void)drawTrailingLine;
@end

@interface ENRMInputTrailingAdmonitionView : UIView
@property (nonatomic, weak) ENRMInputAdmonitionDrawer *drawer;
@end

@implementation ENRMInputTrailingAdmonitionView

- (void)drawRect:(CGRect)rect
{
  [_drawer drawTrailingLine];
}

@end

#endif

@implementation ENRMInputAdmonitionDrawer {
#if !TARGET_OS_OSX
  ENRMInputTrailingAdmonitionView *_trailingView;
  __weak NSTextContainer *_trailingContainer;
  CGPoint _trailingOrigin;
  CGFloat _trailingBoxTop;
  CGRect _trailingLineRect;
#endif
}

- (instancetype)init
{
  if (self = [super init]) {
    _trailingKind = NSNotFound;
  }
  return self;
}

- (CGFloat)trailingLineTopInset
{
  return _trailingKind != NSNotFound && _trailingStartsAdmonition ? _style.admonitionHeaderHeight : 0;
}

- (BOOL)lineAt:(NSUInteger)lineStart startsAdmonitionOfKind:(NSInteger)kind inStorage:(NSTextStorage *)storage
{
  if (lineStart == 0) {
    return YES;
  }
  NSUInteger previous = [storage.string paragraphRangeForRange:NSMakeRange(lineStart - 1, 0)].location;
  return ENRMInputAdmonitionKindAtIndex(storage, previous) != kind;
}

- (CGFloat)topInsetForLineWithCharacterRange:(NSRange)characters
                                   paragraph:(NSRange)paragraph
                                   inStorage:(NSTextStorage *)storage
{
  if (characters.location != paragraph.location) {
    return 0;
  }
  NSInteger kind = ENRMInputAdmonitionKindAtIndex(storage, paragraph.location);
  if (kind == NSNotFound || ![self lineAt:paragraph.location startsAdmonitionOfKind:kind inStorage:storage]) {
    return 0;
  }
  return _style.admonitionHeaderHeight;
}

- (NSRange)rangeOfAdmonitionAroundLineAt:(NSUInteger)lineStart kind:(NSInteger)kind inStorage:(NSTextStorage *)storage
{
  NSString *string = storage.string;
  NSUInteger start = lineStart;
  while (![self lineAt:start startsAdmonitionOfKind:kind inStorage:storage]) {
    start = [string paragraphRangeForRange:NSMakeRange(start - 1, 0)].location;
  }
  NSUInteger end = NSMaxRange([string paragraphRangeForRange:NSMakeRange(lineStart, 0)]);
  while (end < string.length && ENRMInputAdmonitionKindAtIndex(storage, end) == kind) {
    end = NSMaxRange([string paragraphRangeForRange:NSMakeRange(end, 0)]);
  }
  return NSMakeRange(start, end - start);
}

#pragma mark - Drawing

- (void)fillBackgroundFromTop:(CGFloat)top
                     toBottom:(CGFloat)bottom
                         kind:(NSInteger)kind
                    container:(nullable NSTextContainer *)container
                       origin:(CGPoint)origin
{
  RCTUIColor *color = [_style admonitionBackgroundColorForKind:kind];
  CGContextRef ctx = UIGraphicsGetCurrentContext();
  if (!ctx || !container || color == nil || bottom <= top) {
    return;
  }
  CGFloat padding = container.lineFragmentPadding;
  CGContextSaveGState(ctx);
  [color setFill];
  CGContextFillRect(ctx,
                    CGRectMake(origin.x + padding, origin.y + top, container.size.width - 2 * padding, bottom - top));
  CGContextRestoreGState(ctx);
}

- (void)fillBarForLineRect:(CGRect)lineRect
                      kind:(NSInteger)kind
                 container:(nullable NSTextContainer *)container
                    origin:(CGPoint)origin
                       rtl:(BOOL)rtl
{
  CGFloat width = _style.blockquoteBorderWidth;
  RCTUIColor *color = [_style admonitionColorForKind:kind];
  CGContextRef ctx = UIGraphicsGetCurrentContext();
  if (!ctx || width <= 0 || color == nil) {
    return;
  }
  CGFloat padding = container ? container.lineFragmentPadding : 0;
  CGFloat x = rtl && container ? origin.x + container.size.width - padding - width : origin.x + padding;
  CGContextSaveGState(ctx);
  CGContextSetShouldAntialias(ctx, NO);
  [color setFill];
  CGContextFillRect(ctx, CGRectMake(x, origin.y + lineRect.origin.y, width, lineRect.size.height));
  CGContextRestoreGState(ctx);
}

- (void)drawHeaderForLineRect:(CGRect)lineRect
                         kind:(NSInteger)kind
                    container:(nullable NSTextContainer *)container
                       origin:(CGPoint)origin
                          rtl:(BOOL)rtl
{
  RCTUIColor *tint = [_style admonitionColorForKind:kind] ?: _style.baseTextColor;
  CGContextRef ctx = UIGraphicsGetCurrentContext();
  if (!ctx || !container || tint == nil) {
    return;
  }
  CGFloat padding = container.lineFragmentPadding;
  CGFloat left = origin.x + padding;
  CGFloat right = origin.x + container.size.width - padding;
  CGFloat indent = _style.blockquoteBorderWidth + _style.blockquoteGapWidth;
  CGFloat iconSize = _style.admonitionIconSize;
  CGFloat lineHeight = _style.admonitionHeaderLineHeight;
  CGFloat top = origin.y + lineRect.origin.y;
  CGFloat iconX = rtl ? right - indent - iconSize : left + indent;

  CGPathRef iconPath = ENRMAdmonitionIconPath(ENRMInputAdmonitionTypeName(kind));
  if (iconPath) {
    CGFloat scale = iconSize / ENRMAdmonitionIconViewBox;
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx, iconX, top + (lineHeight - iconSize) / 2);
    CGContextScaleCTM(ctx, scale, scale);
    CGContextAddPath(ctx, iconPath);
    [tint setFill];
    CGContextFillPath(ctx);
    CGContextRestoreGState(ctx);
  }

  NSString *title = [_style admonitionTitleForKind:kind];
  CGFloat titleGap = round(kENRMInputAdmonitionTitleGapRatio * iconSize);
  CGFloat titleLeft = rtl ? left : iconX + iconSize + titleGap;
  CGFloat titleRight = rtl ? iconX - titleGap : right;
  if (title.length == 0 || titleRight <= titleLeft) {
    return;
  }
  NSWritingDirection titleDirection = ENRMFirstStrongDirection(title);
  NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
  paragraph.lineBreakMode = NSLineBreakByTruncatingTail;
  paragraph.baseWritingDirection = titleDirection != NSWritingDirectionNatural
                                       ? titleDirection
                                       : (rtl ? NSWritingDirectionRightToLeft : NSWritingDirectionLeftToRight);
  paragraph.alignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
  NSAttributedString *attributed =
      [[NSAttributedString alloc] initWithString:title
                                      attributes:@{
                                        NSFontAttributeName : [_style fontForTraits:UIFontDescriptorTraitBold],
                                        NSForegroundColorAttributeName : tint,
                                        NSParagraphStyleAttributeName : paragraph,
                                      }];
  CGFloat titleHeight = [attributed size].height;
  [attributed drawWithRect:CGRectMake(titleLeft, top + (lineHeight - titleHeight) / 2, titleRight - titleLeft,
                                      ceil(titleHeight))
                   options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingTruncatesLastVisibleLine
                   context:nil];
}

- (void)drawBackgroundForGlyphRange:(NSRange)glyphRange
                      layoutManager:(NSLayoutManager *)layoutManager
                            atPoint:(CGPoint)origin
{
  NSTextStorage *storage = layoutManager.textStorage;
  NSUInteger length = storage.length;
  if (length == 0 || glyphRange.length == 0) {
    return;
  }
  NSString *string = storage.string;
  NSRange characters = [layoutManager characterRangeForGlyphRange:glyphRange actualGlyphRange:NULL];
  BOOL hasTrailingLine = _trailingKind != NSNotFound && [string characterAtIndex:length - 1] == '\n' &&
                         layoutManager.extraLineFragmentTextContainer != nil;

  NSUInteger position = [string paragraphRangeForRange:NSMakeRange(characters.location, 0)].location;
  NSUInteger end = MIN(NSMaxRange(characters), length);
  while (position < end) {
    NSRange line = [string paragraphRangeForRange:NSMakeRange(position, 0)];
    NSInteger kind = ENRMInputAdmonitionKindAtIndex(storage, line.location);
    if (kind == NSNotFound) {
      position = NSMaxRange(line);
      continue;
    }
    NSRange admonition = [self rangeOfAdmonitionAroundLineAt:line.location kind:kind inStorage:storage];
    NSRange glyphs = [layoutManager glyphRangeForCharacterRange:admonition actualCharacterRange:NULL];
    CGRect first = [layoutManager lineFragmentRectForGlyphAtIndex:glyphs.location effectiveRange:NULL];
    CGRect last = [layoutManager lineFragmentRectForGlyphAtIndex:NSMaxRange(glyphs) - 1 effectiveRange:NULL];
    NSTextContainer *container = [layoutManager textContainerForGlyphAtIndex:glyphs.location effectiveRange:NULL];
    CGFloat bottom = CGRectGetMaxY(last);
    position = NSMaxRange(admonition);
    if (hasTrailingLine && !_trailingStartsAdmonition && NSMaxRange(admonition) == length) {
#if TARGET_OS_OSX
      bottom = CGRectGetMaxY(layoutManager.extraLineFragmentRect);
#else
      continue;
#endif
    }
    [self fillBackgroundFromTop:CGRectGetMinY(first) toBottom:bottom kind:kind container:container origin:origin];
  }

#if TARGET_OS_OSX
  if (hasTrailingLine && _trailingStartsAdmonition && NSMaxRange(characters) >= length) {
    CGRect trailingRect = layoutManager.extraLineFragmentRect;
    [self fillBackgroundFromTop:CGRectGetMinY(trailingRect)
                       toBottom:CGRectGetMaxY(trailingRect)
                           kind:_trailingKind
                      container:layoutManager.extraLineFragmentTextContainer
                         origin:origin];
  }
#endif
}

#pragma mark - ENRMInputDecorationDrawer

- (void)drawDecorationsForGlyphRange:(NSRange)glyphRange
                       layoutManager:(NSLayoutManager *)layoutManager
                             atPoint:(CGPoint)origin
{
  NSTextStorage *storage = layoutManager.textStorage;
  NSUInteger length = storage.length;
  [layoutManager
      enumerateLineFragmentsForGlyphRange:glyphRange
                               usingBlock:^(CGRect rect, CGRect usedRect, NSTextContainer *container,
                                            NSRange fragmentGlyphRange, __unused BOOL *stop) {
                                 NSUInteger charIndex =
                                     [layoutManager characterIndexForGlyphAtIndex:fragmentGlyphRange.location];
                                 NSInteger kind = ENRMInputAdmonitionKindAtIndex(storage, charIndex);
                                 if (kind == NSNotFound) {
                                   return;
                                 }
                                 NSParagraphStyle *paragraph = [storage attribute:NSParagraphStyleAttributeName
                                                                          atIndex:charIndex
                                                                   effectiveRange:NULL];
                                 BOOL rtl = ENRMParagraphIsRTL(paragraph);
                                 [self fillBarForLineRect:rect kind:kind container:container origin:origin rtl:rtl];
                                 NSUInteger lineStart =
                                     [storage.string paragraphRangeForRange:NSMakeRange(charIndex, 0)].location;
                                 if (charIndex == lineStart && [self lineAt:lineStart
                                                                   startsAdmonitionOfKind:kind
                                                                                inStorage:storage]) {
                                   [self drawHeaderForLineRect:rect
                                                          kind:kind
                                                     container:container
                                                        origin:origin
                                                           rtl:rtl];
                                 }
                               }];

#if TARGET_OS_OSX
  if (_trailingKind != NSNotFound && length > 0 && layoutManager.extraLineFragmentTextContainer != nil) {
    [self drawTrailingDecorationsForLineRect:layoutManager.extraLineFragmentRect
                                   container:layoutManager.extraLineFragmentTextContainer
                                      origin:origin];
  }
#endif
}

- (void)drawTrailingDecorationsForLineRect:(CGRect)lineRect
                                 container:(nullable NSTextContainer *)container
                                    origin:(CGPoint)origin
{
  [self fillBarForLineRect:lineRect kind:_trailingKind container:container origin:origin rtl:_trailingRTL];
  if (_trailingStartsAdmonition) {
    [self drawHeaderForLineRect:lineRect kind:_trailingKind container:container origin:origin rtl:_trailingRTL];
  }
}

- (void)drawEmptyEditorDecorationsWithInset:(UIEdgeInsets)inset layoutManager:(NSLayoutManager *)layoutManager
{
  if (_trailingKind == NSNotFound) {
    return;
  }
  NSTextContainer *container = layoutManager.textContainers.firstObject;
  CGFloat height =
      layoutManager.extraLineFragmentTextContainer != nil ? layoutManager.extraLineFragmentRect.size.height : 0;
  if (height <= 0) {
    CGFloat lineHeight = _style.baseLineHeight > 0 ? _style.baseLineHeight : UIFontLineHeight(_style.baseFont);
    height = lineHeight + self.trailingLineTopInset;
  }
#if TARGET_OS_OSX
  CGPoint origin = CGPointMake(inset.left - container.lineFragmentPadding, inset.top);
#else
  CGPoint origin = CGPointMake(inset.left, inset.top);
#endif
  [self fillBackgroundFromTop:0 toBottom:height kind:_trailingKind container:container origin:origin];
  [self drawTrailingDecorationsForLineRect:CGRectMake(0, 0, 0, height) container:container origin:origin];
}

#if !TARGET_OS_OSX

#pragma mark - Trailing line overlay

- (void)drawTrailingLine
{
  NSTextContainer *container = _trailingContainer;
  if (_trailingKind == NSNotFound || !container) {
    return;
  }
  [self fillBackgroundFromTop:_trailingBoxTop
                     toBottom:CGRectGetMaxY(_trailingLineRect)
                         kind:_trailingKind
                    container:container
                       origin:_trailingOrigin];
  [self drawTrailingDecorationsForLineRect:_trailingLineRect container:container origin:_trailingOrigin];
}

- (void)showTrailingLineInTextView:(UITextView *)textView layoutManager:(NSLayoutManager *)layoutManager
{
  if (!_trailingView) {
    _trailingView = [[ENRMInputTrailingAdmonitionView alloc] init];
    _trailingView.backgroundColor = [RCTUIColor clearColor];
    _trailingView.opaque = NO;
    _trailingView.userInteractionEnabled = NO;
    _trailingView.drawer = self;
  }
  if (_trailingView.superview != textView) {
    [_trailingView removeFromSuperview];
    [textView insertSubview:_trailingView atIndex:0];
  }

  CGRect lineRect = layoutManager.extraLineFragmentRect;
  CGFloat boxTop = CGRectGetMinY(lineRect);
  NSTextStorage *storage = layoutManager.textStorage;
  if (!_trailingStartsAdmonition && storage.length > 0) {
    NSUInteger lastLine = [storage.string paragraphRangeForRange:NSMakeRange(storage.length - 1, 0)].location;
    NSRange admonition = [self rangeOfAdmonitionAroundLineAt:lastLine kind:_trailingKind inStorage:storage];
    NSUInteger glyph = [layoutManager glyphIndexForCharacterAtIndex:admonition.location];
    boxTop = CGRectGetMinY([layoutManager lineFragmentRectForGlyphAtIndex:glyph effectiveRange:NULL]);
  }

  UIEdgeInsets inset = textView.textContainerInset;
  CGFloat scale = textView.traitCollection.displayScale > 0 ? textView.traitCollection.displayScale : 1;
  CGFloat top = floor((inset.top + boxTop) * scale) / scale;
  CGFloat bottom = ceil((inset.top + CGRectGetMaxY(lineRect)) * scale) / scale;
  _trailingView.frame = CGRectMake(0, top, textView.bounds.size.width, bottom - top);
  _trailingContainer = layoutManager.extraLineFragmentTextContainer;
  _trailingOrigin = CGPointMake(inset.left, inset.top - top);
  _trailingBoxTop = boxTop;
  _trailingLineRect = lineRect;
  _trailingView.hidden = NO;
  [textView sendSubviewToBack:_trailingView];
  [_trailingView setNeedsDisplay];
}

- (void)hideTrailingLine
{
  _trailingView.hidden = YES;
}

#endif

@end
