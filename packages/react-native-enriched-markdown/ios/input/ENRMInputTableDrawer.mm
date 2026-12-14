#import "ENRMInputTableDrawer.h"
#import "ENRMTableCells.h"

static CGRect ENRMTablePixelAlignedRect(CGContextRef context, CGRect rect)
{
  CGRect device = CGContextConvertRectToDeviceSpace(context, rect);
  CGFloat minX = round(CGRectGetMinX(device));
  CGFloat minY = round(CGRectGetMinY(device));
  CGFloat maxX = MAX(round(CGRectGetMaxX(device)), minX + 1);
  CGFloat maxY = MAX(round(CGRectGetMaxY(device)), minY + 1);
  return CGContextConvertRectToUserSpace(context, CGRectMake(minX, minY, maxX - minX, maxY - minY));
}

#if !TARGET_OS_OSX

@interface ENRMInputTableDrawer ()
- (void)drawTrailingRow;
@end

@interface ENRMTrailingTableRowView : UIView
@property (nonatomic, weak) ENRMInputTableDrawer *drawer;
@end

@implementation ENRMTrailingTableRowView

- (void)drawRect:(CGRect)rect
{
  [_drawer drawTrailingRow];
}

@end

#endif

@implementation ENRMInputTableDrawer {
#if !TARGET_OS_OSX
  ENRMTrailingTableRowView *_trailingView;
  CGFloat _trailingOriginX;
  CGFloat _trailingTop;
  CGFloat _trailingHeight;
  CGFloat _trailingContainerWidth;
#endif
}

- (CGFloat)trailingLineTopInset
{
  return _trailingRow.topInset;
}

- (CGFloat)trailingLineBottomInset
{
  return _trailingRow.bottomInset;
}

- (void)drawRow:(ENRMInputTableRowLayout *)row
               top:(CGFloat)top
            bottom:(CGFloat)bottom
           originX:(CGFloat)originX
    containerWidth:(CGFloat)containerWidth
               rtl:(BOOL)rtl
{
  CGContextRef context = UIGraphicsGetCurrentContext();
  if (!context || row.columnEdges.count < 2 || bottom <= top) {
    return;
  }
  CGFloat border = row.borderWidth;
  CGFloat left = row.columnEdges.firstObject.doubleValue;
  CGFloat right = row.columnEdges.lastObject.doubleValue + border;
  void (^fill)(CGFloat, CGFloat, CGFloat, CGFloat) = ^(CGFloat fromX, CGFloat fromY, CGFloat toX, CGFloat toY) {
    CGFloat x = rtl ? containerWidth - toX : fromX;
    CGRect rect = CGRectMake(originX + x, fromY, toX - fromX, toY - fromY);
    CGContextFillRect(context, ENRMTablePixelAlignedRect(context, rect));
  };

  CGContextSaveGState(context);
  CGContextSetShouldAntialias(context, NO);
  if (row.isHeader && _style.tableHeaderBackgroundColor != nil) {
    [_style.tableHeaderBackgroundColor setFill];
    fill(left, top, right, bottom);
  }
  if (border > 0 && _style.tableBorderColor != nil) {
    [_style.tableBorderColor setFill];
    fill(left, top, right, top + border);
    if (row.isLastRow) {
      fill(left, bottom - border, right, bottom);
    }
    for (NSNumber *edge in row.columnEdges) {
      fill(edge.doubleValue, top, edge.doubleValue + border, bottom);
    }
  }
  CGContextRestoreGState(context);
}

- (void)drawCellBreaksInParagraph:(NSRange)paragraph
                    layoutManager:(NSLayoutManager *)layoutManager
                        container:(NSTextContainer *)container
                           origin:(CGPoint)origin
{
  CGContextRef context = UIGraphicsGetCurrentContext();
  CGFloat border = ENRMTableBorderWidth(_style);
  if (!context || border <= 0 || _style.tableBorderColor == nil) {
    return;
  }
  NSTextStorage *storage = layoutManager.textStorage;
  NSString *string = storage.string;
  CGContextSaveGState(context);
  CGContextSetShouldAntialias(context, NO);
  [_style.tableBorderColor setFill];
  for (NSUInteger at = paragraph.location; at < NSMaxRange(paragraph); at++) {
    if ([string characterAtIndex:at] != kENRMTableCellSeparator) {
      continue;
    }
    NSUInteger glyph = [layoutManager glyphIndexForCharacterAtIndex:at];
    CGRect line = [layoutManager lineFragmentRectForGlyphAtIndex:glyph effectiveRange:NULL];
    CGRect gap = [layoutManager boundingRectForGlyphRange:NSMakeRange(glyph, 1) inTextContainer:container];
    CGFloat kern = 0;
    if (at > paragraph.location) {
      kern = [[storage attribute:NSKernAttributeName atIndex:at - 1 effectiveRange:NULL] doubleValue];
    }
    if (kern <= 0 && at + 1 < NSMaxRange(paragraph)) {
      kern = [[storage attribute:NSKernAttributeName atIndex:at + 1 effectiveRange:NULL] doubleValue];
    }
    CGFloat middle = CGRectGetMidX(gap) - kern / 2;
    CGRect rect = CGRectMake(origin.x + middle - border / 2, origin.y + CGRectGetMinY(line), border, line.size.height);
    CGContextFillRect(context, ENRMTablePixelAlignedRect(context, rect));
  }
  CGContextRestoreGState(context);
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
  NSUInteger position = [string paragraphRangeForRange:NSMakeRange(characters.location, 0)].location;
  NSUInteger end = MIN(NSMaxRange(characters), length);
  while (position < end) {
    NSRange paragraph = [string paragraphRangeForRange:NSMakeRange(position, 0)];
    position = NSMaxRange(paragraph);
    ENRMInputTableRowLayout *row = [storage attribute:ENRMTableRowLayoutAttributeName
                                              atIndex:paragraph.location
                                       effectiveRange:NULL];
    if (row == nil) {
      continue;
    }
    NSRange glyphs = [layoutManager glyphRangeForCharacterRange:paragraph actualCharacterRange:NULL];
    if (glyphs.length == 0) {
      continue;
    }
    CGRect first = [layoutManager lineFragmentRectForGlyphAtIndex:glyphs.location effectiveRange:NULL];
    CGRect last = [layoutManager lineFragmentRectForGlyphAtIndex:NSMaxRange(glyphs) - 1 effectiveRange:NULL];
    NSTextContainer *container = [layoutManager textContainerForGlyphAtIndex:glyphs.location effectiveRange:NULL];
    NSParagraphStyle *paragraphStyle = [storage attribute:NSParagraphStyleAttributeName
                                                  atIndex:paragraph.location
                                           effectiveRange:NULL];
    [self drawRow:row
                   top:origin.y + CGRectGetMinY(first)
                bottom:origin.y + CGRectGetMaxY(last)
               originX:origin.x + container.lineFragmentPadding
        containerWidth:container.size.width - 2 * container.lineFragmentPadding
                   rtl:paragraphStyle.baseWritingDirection == NSWritingDirectionRightToLeft];
    if (row.wraps) {
      [self drawCellBreaksInParagraph:paragraph layoutManager:layoutManager container:container origin:origin];
    }
  }

#if TARGET_OS_OSX
  NSTextContainer *trailingContainer = layoutManager.extraLineFragmentTextContainer;
  if (_trailingRow != nil && trailingContainer != nil && NSMaxRange(characters) >= length) {
    CGRect trailingRect = layoutManager.extraLineFragmentRect;
    [self drawRow:_trailingRow
                   top:origin.y + CGRectGetMinY(trailingRect)
                bottom:origin.y + CGRectGetMaxY(trailingRect)
               originX:origin.x + trailingContainer.lineFragmentPadding
        containerWidth:trailingContainer.size.width - 2 * trailingContainer.lineFragmentPadding
                   rtl:NO];
  }
#endif
}

- (void)drawEmptyEditorDecorationsWithInset:(UIEdgeInsets)inset layoutManager:(NSLayoutManager *)layoutManager
{
  if (_trailingRow == nil) {
    return;
  }
  NSTextContainer *container = layoutManager.textContainers.firstObject;
  CGFloat height =
      layoutManager.extraLineFragmentTextContainer != nil ? layoutManager.extraLineFragmentRect.size.height : 0;
  if (height <= 0) {
    UIFont *font = [_style fontForTraits:UIFontDescriptorTraitBold];
    CGFloat lineHeight = _style.baseLineHeight > 0 ? _style.baseLineHeight : UIFontLineHeight(font);
    height = lineHeight + _trailingRow.topInset + _trailingRow.bottomInset;
  }
#if TARGET_OS_OSX
  CGFloat originX = inset.left;
#else
  CGFloat originX = inset.left + container.lineFragmentPadding;
#endif
  [self drawRow:_trailingRow
                 top:inset.top
              bottom:inset.top + height
             originX:originX
      containerWidth:container.size.width - 2 * container.lineFragmentPadding
                 rtl:NO];
}

#if !TARGET_OS_OSX

- (void)drawTrailingRow
{
  if (_trailingRow == nil) {
    return;
  }
  [self drawRow:_trailingRow
                 top:_trailingTop
              bottom:_trailingTop + _trailingHeight
             originX:_trailingOriginX
      containerWidth:_trailingContainerWidth
                 rtl:NO];
}

- (void)showTrailingRowInTextView:(UITextView *)textView layoutManager:(NSLayoutManager *)layoutManager
{
  if (!_trailingView) {
    _trailingView = [[ENRMTrailingTableRowView alloc] init];
    _trailingView.backgroundColor = [RCTUIColor clearColor];
    _trailingView.opaque = NO;
    _trailingView.userInteractionEnabled = NO;
  }
  if (_trailingView.superview != textView) {
    [_trailingView removeFromSuperview];
    [textView insertSubview:_trailingView atIndex:0];
  }

  CGRect lineRect = layoutManager.extraLineFragmentRect;
  NSTextContainer *container = layoutManager.extraLineFragmentTextContainer;
  UIEdgeInsets inset = textView.textContainerInset;
  CGFloat scale = textView.traitCollection.displayScale > 0 ? textView.traitCollection.displayScale : 1;
  CGFloat top = floor((inset.top + CGRectGetMinY(lineRect)) * scale) / scale;
  CGFloat bottom = ceil((inset.top + CGRectGetMaxY(lineRect)) * scale) / scale;
  _trailingView.frame = CGRectMake(0, top, textView.bounds.size.width, bottom - top);
  _trailingView.drawer = self;
  _trailingOriginX = inset.left + container.lineFragmentPadding;
  _trailingTop = inset.top + CGRectGetMinY(lineRect) - top;
  _trailingHeight = lineRect.size.height;
  _trailingContainerWidth = container.size.width - 2 * container.lineFragmentPadding;
  _trailingView.hidden = NO;
  [textView sendSubviewToBack:_trailingView];
  [_trailingView setNeedsDisplay];
}

- (void)hideTrailingRow
{
  _trailingView.hidden = YES;
}

#endif

@end
