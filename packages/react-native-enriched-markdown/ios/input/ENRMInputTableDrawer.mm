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
  CGRect _trailingRect;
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

- (void)fillRow:(ENRMInputTableRowLayout *)row
                inRect:(CGRect)rowRect
                 color:(RCTUIColor *)color
    withRectsFromBlock:(void (^)(void (^fill)(CGFloat fromX, CGFloat fromY, CGFloat toX, CGFloat toY)))block
{
  CGContextRef context = UIGraphicsGetCurrentContext();
  if (!context || color == nil || row.columnEdges.count < 2 || rowRect.size.height <= 0) {
    return;
  }
  CGContextSaveGState(context);
  CGContextSetShouldAntialias(context, NO);
  [color setFill];
  block(^(CGFloat fromX, CGFloat fromY, CGFloat toX, CGFloat toY) {
    CGFloat x = row.rightToLeft ? CGRectGetMaxX(rowRect) - toX : CGRectGetMinX(rowRect) + fromX;
    CGContextFillRect(context, ENRMTablePixelAlignedRect(context, CGRectMake(x, fromY, toX - fromX, toY - fromY)));
  });
  CGContextRestoreGState(context);
}

- (void)drawHeaderBackgroundOfRow:(ENRMInputTableRowLayout *)row inRect:(CGRect)rect
{
  if (!row.isHeader) {
    return;
  }
  [self fillRow:row
                  inRect:rect
                   color:_style.tableHeaderBackgroundColor
      withRectsFromBlock:^(void (^fill)(CGFloat, CGFloat, CGFloat, CGFloat)) {
        fill(0, CGRectGetMinY(rect), row.columnEdges.lastObject.doubleValue + row.borderWidth, CGRectGetMaxY(rect));
      }];
}

- (void)drawGridOfRow:(ENRMInputTableRowLayout *)row inRect:(CGRect)rect
{
  CGFloat border = row.borderWidth;
  if (border <= 0) {
    return;
  }
  CGFloat top = CGRectGetMinY(rect);
  CGFloat bottom = CGRectGetMaxY(rect);
  [self fillRow:row
                  inRect:rect
                   color:_style.tableBorderColor
      withRectsFromBlock:^(void (^fill)(CGFloat, CGFloat, CGFloat, CGFloat)) {
        CGFloat right = row.columnEdges.lastObject.doubleValue + border;
        fill(0, top, right, top + border);
        if (row.isLastRow) {
          fill(0, bottom - border, right, bottom);
        }
        for (NSNumber *edge in row.columnEdges) {
          fill(edge.doubleValue, top, edge.doubleValue + border, bottom);
        }
      }];
}

- (CGFloat)centerOfCellBreakAtIndex:(NSUInteger)index
                              ofRow:(ENRMInputTableRowLayout *)row
                      layoutManager:(NSLayoutManager *)layoutManager
{
  NSUInteger glyph = [layoutManager glyphIndexForCharacterAtIndex:index];
  NSTextContainer *container = [layoutManager textContainerForGlyphAtIndex:glyph effectiveRange:NULL];
  if (row.wraps) {
    return CGRectGetMidX([layoutManager boundingRectForGlyphRange:NSMakeRange(glyph, 1) inTextContainer:container]);
  }
  NSString *string = layoutManager.textStorage.string;
  NSUInteger column = 1;
  for (NSUInteger at = [string paragraphRangeForRange:NSMakeRange(index, 0)].location; at < index; at++) {
    column += [string characterAtIndex:at] == kENRMTableCellSeparator ? 1 : 0;
  }
  column = MIN(column, row.columnEdges.count - 1);
  CGFloat distance = container.lineFragmentPadding + row.columnEdges[column].doubleValue + row.borderWidth / 2;
  return row.rightToLeft ? container.size.width - distance : distance;
}

- (void)drawCellBreaksOfRow:(ENRMInputTableRowLayout *)row
                inParagraph:(NSRange)paragraph
              layoutManager:(NSLayoutManager *)layoutManager
                    atPoint:(CGPoint)origin
{
  CGContextRef context = UIGraphicsGetCurrentContext();
  CGFloat border = ENRMTableBorderWidth(_style);
  if (!context || border <= 0 || _style.tableBorderColor == nil) {
    return;
  }
  NSString *string = layoutManager.textStorage.string;
  CGContextSaveGState(context);
  CGContextSetShouldAntialias(context, NO);
  [_style.tableBorderColor setFill];
  for (NSUInteger at = paragraph.location; at < NSMaxRange(paragraph); at++) {
    if ([string characterAtIndex:at] != kENRMTableCellSeparator) {
      continue;
    }
    NSUInteger glyph = [layoutManager glyphIndexForCharacterAtIndex:at];
    CGRect line = [layoutManager lineFragmentRectForGlyphAtIndex:glyph effectiveRange:NULL];
    CGFloat center = [self centerOfCellBreakAtIndex:at ofRow:row layoutManager:layoutManager];
    CGRect rect = CGRectMake(origin.x + center - border / 2, origin.y + CGRectGetMinY(line), border, line.size.height);
    CGContextFillRect(context, ENRMTablePixelAlignedRect(context, rect));
  }
  CGContextRestoreGState(context);
}

- (void)enumerateRowsInGlyphRange:(NSRange)glyphRange
                    layoutManager:(NSLayoutManager *)layoutManager
                          atPoint:(CGPoint)origin
                       usingBlock:(void (^)(ENRMInputTableRowLayout *row, CGRect rect, NSRange paragraph))block
{
  NSTextStorage *storage = layoutManager.textStorage;
  NSUInteger length = storage.length;
  if (length == 0 || glyphRange.length == 0) {
    return;
  }
  CGRect (^rowRect)(NSTextContainer *, CGFloat, CGFloat) = ^(NSTextContainer *container, CGFloat top, CGFloat bottom) {
    return CGRectMake(origin.x + container.lineFragmentPadding, origin.y + top,
                      container.size.width - 2 * container.lineFragmentPadding, bottom - top);
  };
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
    block(row, rowRect(container, CGRectGetMinY(first), CGRectGetMaxY(last)), paragraph);
  }

#if TARGET_OS_OSX
  NSTextContainer *trailingContainer = layoutManager.extraLineFragmentTextContainer;
  if (_trailingRow != nil && trailingContainer != nil && NSMaxRange(characters) >= length) {
    CGRect trailing = layoutManager.extraLineFragmentRect;
    block(_trailingRow, rowRect(trailingContainer, CGRectGetMinY(trailing), CGRectGetMaxY(trailing)),
          NSMakeRange(length, 0));
  }
#endif
}

- (void)drawHeaderBackgroundForGlyphRange:(NSRange)glyphRange
                            layoutManager:(NSLayoutManager *)layoutManager
                                  atPoint:(CGPoint)origin
{
  [self enumerateRowsInGlyphRange:glyphRange
                    layoutManager:layoutManager
                          atPoint:origin
                       usingBlock:^(ENRMInputTableRowLayout *row, CGRect rect, NSRange paragraph) {
                         [self drawHeaderBackgroundOfRow:row inRect:rect];
                       }];
}

- (void)drawGridForGlyphRange:(NSRange)glyphRange layoutManager:(NSLayoutManager *)layoutManager atPoint:(CGPoint)origin
{
  [self enumerateRowsInGlyphRange:glyphRange
                    layoutManager:layoutManager
                          atPoint:origin
                       usingBlock:^(ENRMInputTableRowLayout *row, CGRect rect, NSRange paragraph) {
                         [self drawGridOfRow:row inRect:rect];
                         if (row.wraps) {
                           [self drawCellBreaksOfRow:row
                                         inParagraph:paragraph
                                       layoutManager:layoutManager
                                             atPoint:origin];
                         }
                       }];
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
  CGRect rect = CGRectMake(originX, inset.top, container.size.width - 2 * container.lineFragmentPadding, height);
  [self drawHeaderBackgroundOfRow:_trailingRow inRect:rect];
  [self drawGridOfRow:_trailingRow inRect:rect];
}

#if !TARGET_OS_OSX

- (void)drawTrailingRow
{
  if (_trailingRow == nil) {
    return;
  }
  [self drawHeaderBackgroundOfRow:_trailingRow inRect:_trailingRect];
  [self drawGridOfRow:_trailingRow inRect:_trailingRect];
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
  _trailingRect = CGRectMake(inset.left + container.lineFragmentPadding, inset.top + CGRectGetMinY(lineRect) - top,
                             container.size.width - 2 * container.lineFragmentPadding, lineRect.size.height);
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
