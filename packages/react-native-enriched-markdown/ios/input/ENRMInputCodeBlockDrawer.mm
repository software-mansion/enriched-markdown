#import "ENRMInputCodeBlockDrawer.h"
#import "ENRMInputBlockType.h"

@interface ENRMInputCodeBlockDrawer ()
- (void)drawTrailingCodeInRect:(CGRect)bounds;
@end

#if !TARGET_OS_OSX

@interface ENRMTrailingCodeBoxView : UIView
@property (nonatomic, weak) ENRMInputCodeBlockDrawer *drawer;
@end

@implementation ENRMTrailingCodeBoxView

- (void)drawRect:(CGRect)rect
{
  [_drawer drawTrailingCodeInRect:self.bounds];
}

@end

#endif

static BOOL ENRMIsCodeLineStartingAt(NSTextStorage *storage, NSUInteger lineStart)
{
  if (lineStart >= storage.length) {
    return NO;
  }
  NSNumber *type = [storage attribute:ENRMBlockTypeAttributeName atIndex:lineStart effectiveRange:NULL];
  return type != nil && type.integerValue == ENRMInputBlockTypeCodeBlock;
}

@implementation ENRMInputCodeBlockDrawer {
#if !TARGET_OS_OSX
  ENRMTrailingCodeBoxView *_trailingView;
  __weak NSTextContainer *_trailingContainer;
  CGFloat _trailingInsetLeft;
  CGFloat _trailingBoxTop;
  CGFloat _trailingBoxHeight;
#endif
}

- (CGFloat)trailingLineTopInset
{
  return _trailingCode && _trailingCodeStartsRun ? _style.codeBlockInset : 0;
}

- (CGFloat)trailingLineBottomInset
{
  return _trailingCode ? _style.codeBlockInset : 0;
}

- (void)fillBoxInRect:(CGRect)box
{
  CGContextRef ctx = UIGraphicsGetCurrentContext();
  if (!ctx || box.size.width <= 0 || box.size.height <= 0) {
    return;
  }
  CGFloat borderWidth = MAX(_style.codeBlockBorderWidth, 0);
  CGRect strokeRect = CGRectInset(box, borderWidth / 2, borderWidth / 2);
  CGFloat radius = MAX(0, MIN(_style.codeBlockBorderRadius, MIN(strokeRect.size.width, strokeRect.size.height) / 2));
  CGPathRef path = CGPathCreateWithRoundedRect(strokeRect, radius, radius, NULL);
  CGContextSaveGState(ctx);
  if (_style.codeBlockBackgroundColor != nil) {
    CGContextAddPath(ctx, path);
    CGContextSetFillColorWithColor(ctx, _style.codeBlockBackgroundColor.CGColor);
    CGContextFillPath(ctx);
  }
  if (borderWidth > 0 && _style.codeBlockBorderColor != nil) {
    CGContextAddPath(ctx, path);
    CGContextSetStrokeColorWithColor(ctx, _style.codeBlockBorderColor.CGColor);
    CGContextSetLineWidth(ctx, borderWidth);
    CGContextStrokePath(ctx);
  }
  CGContextRestoreGState(ctx);
  CGPathRelease(path);
}

- (CGRect)boxFromTop:(CGFloat)top
            toBottom:(CGFloat)bottom
           container:(nullable NSTextContainer *)container
              origin:(CGPoint)origin
{
  CGFloat padding = container ? container.lineFragmentPadding : 0;
  CGFloat width = container ? container.size.width - 2 * padding : 0;
  return CGRectMake(origin.x + padding, origin.y + top, width, bottom - top);
}

- (NSRange)runRangeAroundLineAt:(NSUInteger)lineStart inStorage:(NSTextStorage *)storage
{
  NSString *string = storage.string;
  NSUInteger start = lineStart;
  while (start > 0) {
    NSUInteger previous = [string paragraphRangeForRange:NSMakeRange(start - 1, 0)].location;
    if (!ENRMIsCodeLineStartingAt(storage, previous)) {
      break;
    }
    start = previous;
  }
  NSUInteger end = NSMaxRange([string paragraphRangeForRange:NSMakeRange(lineStart, 0)]);
  while (end < string.length && ENRMIsCodeLineStartingAt(storage, end)) {
    end = NSMaxRange([string paragraphRangeForRange:NSMakeRange(end, 0)]);
  }
  return NSMakeRange(start, end - start);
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
  BOOL endsWithLineBreak = [string characterAtIndex:length - 1] == '\n';
  BOOL hasTrailingLine = _trailingCode && endsWithLineBreak && layoutManager.extraLineFragmentTextContainer != nil;
#if TARGET_OS_OSX
  CGRect trailingRect = hasTrailingLine ? layoutManager.extraLineFragmentRect : CGRectZero;
  BOOL trailingDrawn = NO;
#endif

  NSUInteger position = [string paragraphRangeForRange:NSMakeRange(characters.location, 0)].location;
  NSUInteger end = MIN(NSMaxRange(characters), length);
  while (position < end) {
    NSRange line = [string paragraphRangeForRange:NSMakeRange(position, 0)];
    if (!ENRMIsCodeLineStartingAt(storage, line.location)) {
      position = NSMaxRange(line);
      continue;
    }
    NSRange run = [self runRangeAroundLineAt:line.location inStorage:storage];
    NSRange runGlyphs = [layoutManager glyphRangeForCharacterRange:run actualCharacterRange:NULL];
    CGRect first = [layoutManager lineFragmentRectForGlyphAtIndex:runGlyphs.location effectiveRange:NULL];
    CGRect last = [layoutManager lineFragmentRectForGlyphAtIndex:NSMaxRange(runGlyphs) - 1 effectiveRange:NULL];
    NSTextContainer *container = [layoutManager textContainerForGlyphAtIndex:runGlyphs.location effectiveRange:NULL];
    CGFloat bottom = CGRectGetMaxY(last);
    position = NSMaxRange(run);
    if (hasTrailingLine && NSMaxRange(run) == length) {
#if TARGET_OS_OSX
      trailingDrawn = YES;
      bottom = CGRectGetMaxY(trailingRect);
#else
      continue;
#endif
    }
    [self fillBoxInRect:[self boxFromTop:CGRectGetMinY(first) toBottom:bottom container:container origin:origin]];
  }

#if TARGET_OS_OSX
  if (hasTrailingLine && !trailingDrawn && _trailingCodeStartsRun && NSMaxRange(characters) >= length) {
    [self fillBoxInRect:[self boxFromTop:CGRectGetMinY(trailingRect)
                                toBottom:CGRectGetMaxY(trailingRect)
                               container:layoutManager.extraLineFragmentTextContainer
                                  origin:origin]];
  }
#endif
}

- (void)drawEmptyEditorDecorationsWithInset:(UIEdgeInsets)inset layoutManager:(NSLayoutManager *)layoutManager
{
  if (!_trailingCode) {
    return;
  }
  NSTextContainer *container = layoutManager.textContainers.firstObject;
  CGFloat height =
      layoutManager.extraLineFragmentTextContainer != nil ? layoutManager.extraLineFragmentRect.size.height : 0;
  if (height <= 0) {
    CGFloat lineHeight = _style.baseLineHeight > 0 ? _style.baseLineHeight : UIFontLineHeight(_style.codeBlockFont);
    height = lineHeight + 2 * _style.codeBlockInset;
  }
#if TARGET_OS_OSX
  CGPoint origin = CGPointMake(inset.left - container.lineFragmentPadding, inset.top);
#else
  CGPoint origin = CGPointMake(inset.left, inset.top);
#endif
  [self fillBoxInRect:[self boxFromTop:0 toBottom:height container:container origin:origin]];
}

#if !TARGET_OS_OSX

- (void)drawTrailingCodeInRect:(CGRect)bounds
{
  if (!_trailingCode || !_trailingContainer) {
    return;
  }
  [self fillBoxInRect:[self boxFromTop:_trailingBoxTop
                              toBottom:_trailingBoxTop + _trailingBoxHeight
                             container:_trailingContainer
                                origin:CGPointMake(_trailingInsetLeft, 0)]];
}

- (void)showTrailingCodeInTextView:(UITextView *)textView layoutManager:(NSLayoutManager *)layoutManager
{
  if (!_trailingView) {
    _trailingView = [[ENRMTrailingCodeBoxView alloc] init];
    _trailingView.backgroundColor = [RCTUIColor clearColor];
    _trailingView.opaque = NO;
    _trailingView.userInteractionEnabled = NO;
  }
  if (_trailingView.superview != textView) {
    [_trailingView removeFromSuperview];
    [textView insertSubview:_trailingView atIndex:0];
  }

  CGRect lineRect = layoutManager.extraLineFragmentRect;
  CGFloat boxTop = CGRectGetMinY(lineRect);
  NSTextStorage *storage = layoutManager.textStorage;
  if (!_trailingCodeStartsRun && storage.length > 0) {
    NSUInteger lastLine = [storage.string paragraphRangeForRange:NSMakeRange(storage.length - 1, 0)].location;
    NSRange run = [self runRangeAroundLineAt:lastLine inStorage:storage];
    NSUInteger glyph = [layoutManager glyphIndexForCharacterAtIndex:run.location];
    boxTop = CGRectGetMinY([layoutManager lineFragmentRectForGlyphAtIndex:glyph effectiveRange:NULL]);
  }

  UIEdgeInsets inset = textView.textContainerInset;
  CGFloat scale = textView.traitCollection.displayScale > 0 ? textView.traitCollection.displayScale : 1;
  CGFloat top = floor((inset.top + boxTop) * scale) / scale;
  CGFloat bottom = ceil((inset.top + CGRectGetMaxY(lineRect)) * scale) / scale;
  _trailingView.frame = CGRectMake(0, top, textView.bounds.size.width, bottom - top);
  _trailingView.drawer = self;
  _trailingContainer = layoutManager.extraLineFragmentTextContainer;
  _trailingInsetLeft = inset.left;
  _trailingBoxTop = inset.top + boxTop - top;
  _trailingBoxHeight = CGRectGetMaxY(lineRect) - boxTop;
  _trailingView.hidden = NO;
  [textView sendSubviewToBack:_trailingView];
  [_trailingView setNeedsDisplay];
}

- (void)hideTrailingCode
{
  _trailingView.hidden = YES;
}

#endif

@end
