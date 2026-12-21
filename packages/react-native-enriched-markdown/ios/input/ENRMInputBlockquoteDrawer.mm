#import "ENRMInputBlockquoteDrawer.h"
#import "ENRMInputBlockType.h"
#import "ParagraphStyleUtils.h"

void ENRMInputFillQuoteBar(CGRect lineRect, RCTUIColor *color, CGFloat width, NSTextContainer *container,
                           CGPoint origin, BOOL rtl)
{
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

@interface ENRMInputBlockquoteDrawer ()
- (void)drawTrailingQuoteBarInRect:(CGRect)bounds;
@end

#if !TARGET_OS_OSX

@interface ENRMTrailingQuoteBarView : UIView
@property (nonatomic, weak) ENRMInputBlockquoteDrawer *drawer;
@end

@implementation ENRMTrailingQuoteBarView

- (void)drawRect:(CGRect)rect
{
  [_drawer drawTrailingQuoteBarInRect:self.bounds];
}

@end

#endif

@implementation ENRMInputBlockquoteDrawer {
#if !TARGET_OS_OSX
  ENRMTrailingQuoteBarView *_trailingView;
  __weak NSTextContainer *_trailingContainer;
  CGFloat _trailingInsetLeft;
#endif
}

- (void)fillBarForLineRect:(CGRect)lineRect
                 container:(nullable NSTextContainer *)container
                    origin:(CGPoint)origin
                       rtl:(BOOL)rtl
{
  ENRMInputFillQuoteBar(lineRect, _style.blockquoteBorderColor, _style.blockquoteBorderWidth, container, origin, rtl);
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
                                 if (charIndex >= length) {
                                   return;
                                 }
                                 NSNumber *type = [storage attribute:ENRMBlockTypeAttributeName
                                                             atIndex:charIndex
                                                      effectiveRange:NULL];
                                 if (type == nil || type.integerValue != ENRMInputBlockTypeBlockquote) {
                                   return;
                                 }
                                 NSParagraphStyle *paragraph = [storage attribute:NSParagraphStyleAttributeName
                                                                          atIndex:charIndex
                                                                   effectiveRange:NULL];
                                 [self fillBarForLineRect:rect
                                                container:container
                                                   origin:origin
                                                      rtl:ENRMParagraphIsRTL(paragraph)];
                               }];

#if TARGET_OS_OSX
  if (self.trailingQuote && length > 0 && layoutManager.extraLineFragmentTextContainer != nil) {
    [self fillBarForLineRect:layoutManager.extraLineFragmentRect
                   container:layoutManager.extraLineFragmentTextContainer
                      origin:origin
                         rtl:self.trailingQuoteRTL];
  }
#endif
}

- (void)drawEmptyEditorDecorationsWithInset:(UIEdgeInsets)inset layoutManager:(NSLayoutManager *)layoutManager
{
  if (!self.trailingQuote) {
    return;
  }
  NSTextContainer *container = layoutManager.textContainers.firstObject;
  CGFloat height =
      layoutManager.extraLineFragmentTextContainer != nil ? layoutManager.extraLineFragmentRect.size.height : 0;
  if (height <= 0) {
    height = _style.baseLineHeight > 0 ? _style.baseLineHeight : UIFontLineHeight(_style.baseFont);
  }
  [self fillBarForLineRect:CGRectMake(0, 0, 0, height)
                 container:container
                    origin:CGPointMake(inset.left, inset.top)
                       rtl:self.trailingQuoteRTL];
}

#if !TARGET_OS_OSX

#pragma mark - Trailing quote overlay

- (void)drawTrailingQuoteBarInRect:(CGRect)bounds
{
  if (!self.trailingQuote || !_trailingContainer) {
    return;
  }
  [self fillBarForLineRect:CGRectMake(0, 0, 0, bounds.size.height)
                 container:_trailingContainer
                    origin:CGPointMake(_trailingInsetLeft, 0)
                       rtl:self.trailingQuoteRTL];
}

- (void)showTrailingQuoteInTextView:(UITextView *)textView
                      textContainer:(NSTextContainer *)container
                           lineRect:(CGRect)lineRect
{
  if (!_trailingView) {
    _trailingView = [[ENRMTrailingQuoteBarView alloc] init];
    _trailingView.backgroundColor = [RCTUIColor clearColor];
    _trailingView.opaque = NO;
    _trailingView.userInteractionEnabled = NO;
  }
  if (_trailingView.superview != textView) {
    [_trailingView removeFromSuperview];
    [textView addSubview:_trailingView];
  }
  UIEdgeInsets inset = textView.textContainerInset;
  CGFloat scale = textView.traitCollection.displayScale > 0 ? textView.traitCollection.displayScale : 1;
  CGFloat top = floor((inset.top + lineRect.origin.y) * scale) / scale;
  CGFloat bottom = ceil((inset.top + CGRectGetMaxY(lineRect)) * scale) / scale;
  _trailingView.frame = CGRectMake(0, top, textView.bounds.size.width, bottom - top);
  _trailingView.drawer = self;
  _trailingContainer = container;
  _trailingInsetLeft = inset.left;
  _trailingView.hidden = NO;
  [textView bringSubviewToFront:_trailingView];
  [_trailingView setNeedsDisplay];
}

- (void)hideTrailingQuote
{
  _trailingView.hidden = YES;
}

#endif

@end
