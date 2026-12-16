#import "ENRMInputTableLayout.h"
#import "ENRMInputBlockType.h"
#import "ENRMInputFormatter.h"
#import "ENRMTableCells.h"
#import "ParagraphStyleUtils.h"
#include <vector>

NSAttributedStringKey const ENRMTableRowLayoutAttributeName = @"ENRMTableRowLayout";

static const CGFloat kENRMTableMinimumCellTextWidth = 24;
static const CGFloat kENRMTableMinimumWrappedCellGap = 8;

BOOL ENRMIsTableCellBreakAtIndex(NSAttributedString *text, NSInteger index)
{
  return index >= 0 && index < (NSInteger)text.length &&
         [text.string characterAtIndex:index] == kENRMTableCellSeparator &&
         [text attribute:ENRMTableRowLayoutAttributeName atIndex:index effectiveRange:NULL] != nil;
}

CGFloat ENRMTableBorderWidth(ENRMInputFormatterStyle *style)
{
  return MAX(style.tableBorderWidth, 0);
}

static CGFloat ENRMTableVerticalPadding(ENRMInputFormatterStyle *style)
{
  return MAX(style.tableCellPaddingVertical, 0);
}

static CGFloat ENRMTableTextInset(ENRMInputFormatterStyle *style)
{
  return ENRMTableBorderWidth(style) + MAX(style.tableCellPaddingHorizontal, 0);
}

static CGFloat ENRMTableCellTextWidth(NSTextStorage *textStorage, NSRange range)
{
  if (range.length == 0) {
    return 0;
  }
  NSMutableAttributedString *cell = [[textStorage attributedSubstringFromRange:range] mutableCopy];
  NSRange whole = NSMakeRange(0, cell.length);
  [cell removeAttribute:NSParagraphStyleAttributeName range:whole];
  CGRect bounds = [cell boundingRectWithSize:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)
                                     options:NSStringDrawingUsesLineFragmentOrigin
                                     context:nil];
  return ceil(bounds.size.width);
}

static NSArray<NSNumber *> *ENRMTableCellTextWidths(NSTextStorage *textStorage, NSRange row)
{
  NSString *string = textStorage.string;
  NSMutableArray<NSNumber *> *widths = [NSMutableArray array];
  NSUInteger start = row.location;
  for (NSUInteger at = row.location; at <= NSMaxRange(row); at++) {
    if (at == NSMaxRange(row) || [string characterAtIndex:at] == kENRMTableCellSeparator) {
      [widths addObject:@(ENRMTableCellTextWidth(textStorage, NSMakeRange(start, at - start)))];
      start = at + 1;
    }
  }
  return widths;
}

static BOOL ENRMTableRowTouchesScope(NSRange row, NSRange scope)
{
  return row.length > 0 ? NSIntersectionRange(row, scope).length > 0
                        : row.location >= scope.location && row.location <= NSMaxRange(scope);
}

static BOOL ENRMTableIsRightToLeft(NSArray<ENRMBlockRange *> *rows, NSString *string, ENRMInputFormatterStyle *style)
{
  BOOL followsText = style.writingDirectionMode == ENRMWritingDirectionModeFirstStrong ||
                     style.writingDirectionMode == ENRMWritingDirectionModeAuto;
  for (NSUInteger index = 0; followsText && index < rows.count; index++) {
    NSWritingDirection direction = ENRMFirstStrongDirection([string substringWithRange:rows[index].range]);
    if (direction != NSWritingDirectionNatural) {
      return direction == NSWritingDirectionRightToLeft;
    }
  }
  return style.emptyLineIsRightToLeft;
}

static void ENRMTableSetAttribute(NSTextStorage *textStorage, NSAttributedStringKey key, id value, NSRange range)
{
  NSRange effective = NSMakeRange(0, 0);
  id current = [textStorage attribute:key atIndex:range.location longestEffectiveRange:&effective inRange:range];
  if ([current isEqual:value] && NSMaxRange(effective) >= NSMaxRange(range)) {
    return;
  }
  [textStorage addAttribute:key value:value range:range];
}

@implementation ENRMInputTableRowLayout

- (instancetype)initWithColumnEdges:(NSArray<NSNumber *> *)columnEdges
                         cellWidths:(NSArray<NSNumber *> *)cellWidths
                              style:(ENRMInputFormatterStyle *)style
                           isHeader:(BOOL)isHeader
                          isLastRow:(BOOL)isLastRow
                              wraps:(BOOL)wraps
                        rightToLeft:(BOOL)rightToLeft
{
  if (self = [super init]) {
    CGFloat padding = ENRMTableVerticalPadding(style);
    _columnEdges = [columnEdges copy];
    _borderWidth = ENRMTableBorderWidth(style);
    _topInset = _borderWidth + padding;
    _bottomInset = padding + (isLastRow ? _borderWidth : 0);
    _isHeader = isHeader;
    _isLastRow = isLastRow;
    _wraps = wraps;
    _wrappedCellGap = MAX(_borderWidth + 2 * MAX(style.tableCellPaddingHorizontal, 0), kENRMTableMinimumWrappedCellGap);
    _rightToLeft = rightToLeft;
    _cellWidths = [cellWidths copy];
  }
  return self;
}

- (BOOL)isEqual:(id)object
{
  if (self == object) {
    return YES;
  }
  if (![object isKindOfClass:[ENRMInputTableRowLayout class]]) {
    return NO;
  }
  ENRMInputTableRowLayout *other = object;
  return _borderWidth == other.borderWidth && _topInset == other.topInset && _bottomInset == other.bottomInset &&
         _isHeader == other.isHeader && _isLastRow == other.isLastRow && _wraps == other.wraps &&
         _wrappedCellGap == other.wrappedCellGap && _rightToLeft == other.rightToLeft &&
         [_columnEdges isEqualToArray:other.columnEdges] && [_cellWidths isEqualToArray:other.cellWidths];
}

- (NSUInteger)hash
{
  NSUInteger hash = (_isHeader ? 1 : 0) + (_isLastRow ? 2 : 0);
  for (NSArray<NSNumber *> *values in @[ _columnEdges, _cellWidths ]) {
    for (NSNumber *value in values) {
      hash = hash * 31 + value.hash;
    }
  }
  return hash;
}

@end

@implementation ENRMInputTableLayout

+ (void)applyToTextStorage:(NSTextStorage *)textStorage
               blockRanges:(NSArray<ENRMBlockRange *> *)blockRanges
                     style:(ENRMInputFormatterStyle *)style
                     scope:(NSRange)scope
            availableWidth:(CGFloat)availableWidth
{
  NSUInteger length = textStorage.length;
  NSUInteger count = blockRanges.count;
  NSUInteger index = 0;
  while (index < count) {
    if (blockRanges[index].type != ENRMInputBlockTypeTableRow) {
      index++;
      continue;
    }
    NSUInteger first = index;
    BOOL isInScope = NO;
    BOOL isInText = YES;
    while (index < count && blockRanges[index].type == ENRMInputBlockTypeTableRow &&
           (index == first || blockRanges[index].range.location == NSMaxRange(blockRanges[index - 1].range) + 1)) {
      NSRange row = blockRanges[index].range;
      isInScope = isInScope || ENRMTableRowTouchesScope(row, scope);
      isInText = isInText && NSMaxRange(row) <= length;
      index++;
    }
    if (isInScope && isInText) {
      [self layOutRows:[blockRanges subarrayWithRange:NSMakeRange(first, index - first)]
           inTextStorage:textStorage
                   style:style
                   scope:scope
          availableWidth:availableWidth];
    }
  }
}

+ (void)layOutRows:(NSArray<ENRMBlockRange *> *)rows
     inTextStorage:(NSTextStorage *)textStorage
             style:(ENRMInputFormatterStyle *)style
             scope:(NSRange)scope
    availableWidth:(CGFloat)availableWidth
{
  NSString *string = textStorage.string;
  NSUInteger length = string.length;
  CGFloat border = ENRMTableBorderWidth(style);
  CGFloat padding = MAX(style.tableCellPaddingHorizontal, 0);

  NSMutableArray<ENRMInputTableRowLayout *> *unchangedLayouts = [NSMutableArray arrayWithCapacity:rows.count];
  NSMutableArray<NSArray<NSNumber *> *> *cellWidths = [NSMutableArray arrayWithCapacity:rows.count];
  std::vector<CGFloat> columnWidths;
  for (ENRMBlockRange *row in rows) {
    ENRMInputTableRowLayout *layout = nil;
    if (row.range.location < length && !ENRMTableRowTouchesScope(row.range, scope)) {
      layout = [textStorage attribute:ENRMTableRowLayoutAttributeName atIndex:row.range.location effectiveRange:NULL];
    }
    [unchangedLayouts addObject:layout ?: (id)[NSNull null]];
    [cellWidths addObject:layout.cellWidths ?: ENRMTableCellTextWidths(textStorage, row.range)];
    columnWidths.resize(MAX(columnWidths.size(), cellWidths.lastObject.count), kENRMTableMinimumCellTextWidth);
    NSUInteger column = 0;
    for (NSNumber *width in cellWidths.lastObject) {
      columnWidths[column] = MAX(columnWidths[column], width.doubleValue);
      column++;
    }
  }

  NSMutableArray<NSNumber *> *edges = [NSMutableArray arrayWithObject:@0];
  CGFloat edge = 0;
  for (CGFloat width : columnWidths) {
    edge += border + 2 * padding + width;
    [edges addObject:@(edge)];
  }
  BOOL wraps = availableWidth > 0 && edge + border > availableWidth;
  if (wraps) {
    edges = [@[ @0, @(MAX(availableWidth - border, 0)) ] mutableCopy];
  }
  BOOL rightToLeft = ENRMTableIsRightToLeft(rows, string, style);

  for (NSUInteger rowIndex = 0; rowIndex < rows.count; rowIndex++) {
    ENRMBlockRange *row = rows[rowIndex];
    NSRange range = row.range;
    if (range.length == 0) {
      if (range.location >= length || [string characterAtIndex:range.location] != '\n') {
        continue;
      }
      range.length = 1;
    }

    ENRMInputTableRowLayout *layout = [[ENRMInputTableRowLayout alloc] initWithColumnEdges:edges
                                                                                cellWidths:cellWidths[rowIndex]
                                                                                     style:style
                                                                                  isHeader:rowIndex == 0
                                                                                 isLastRow:rowIndex == rows.count - 1
                                                                                     wraps:wraps
                                                                               rightToLeft:rightToLeft];
    if ([unchangedLayouts[rowIndex] isEqual:layout]) {
      continue;
    }
    NSMutableParagraphStyle *paragraphStyle = getOrCreateParagraphStyle(textStorage, range.location);
    [self fitParagraphStyle:paragraphStyle
                      toRow:layout
                 alignments:row.alignments
               columnWidths:columnWidths
                      style:style];
    ENRMTableSetAttribute(textStorage, NSParagraphStyleAttributeName, paragraphStyle, range);
    ENRMTableSetAttribute(textStorage, ENRMTableRowLayoutAttributeName, layout, range);
  }
}

+ (void)fitParagraphStyle:(NSMutableParagraphStyle *)paragraphStyle
                    toRow:(ENRMInputTableRowLayout *)row
               alignments:(nullable NSString *)alignments
             columnWidths:(const std::vector<CGFloat> &)columnWidths
                    style:(ENRMInputFormatterStyle *)style
{
  CGFloat textInset = ENRMTableTextInset(style);
  paragraphStyle.baseWritingDirection = row.rightToLeft ? NSWritingDirectionRightToLeft : NSWritingDirectionLeftToRight;
  paragraphStyle.headIndent = textInset;
  if (row.wraps) {
    paragraphStyle.tabStops = @[];
    paragraphStyle.defaultTabInterval = 0;
    paragraphStyle.firstLineHeadIndent = textInset;
    paragraphStyle.tailIndent = -textInset;
    return;
  }

  unichar farCode = row.rightToLeft ? 'l' : 'r';
  NSTextAlignment nearAlignment = row.rightToLeft ? NSTextAlignmentRight : NSTextAlignmentLeft;
  NSTextAlignment farAlignment = row.rightToLeft ? NSTextAlignmentLeft : NSTextAlignmentRight;
  NSMutableArray<NSTextTab *> *tabStops = [NSMutableArray arrayWithCapacity:columnWidths.size()];
  for (NSUInteger column = 0; column < columnWidths.size(); column++) {
    unichar code = ENRMTableAlignmentAtColumn(alignments, column);
    CGFloat portion = code == 'c' ? 0.5 : (code == farCode ? 1 : 0);
    if (column == 0) {
      CGFloat space = columnWidths[0] - row.cellWidths.firstObject.doubleValue;
      paragraphStyle.firstLineHeadIndent = textInset + portion * space;
      continue;
    }
    NSTextAlignment alignment = code == 'c' ? NSTextAlignmentCenter : (portion == 1 ? farAlignment : nearAlignment);
    CGFloat location = row.columnEdges[column].doubleValue + textInset + portion * columnWidths[column];
    [tabStops addObject:[[NSTextTab alloc] initWithTextAlignment:alignment location:location options:@{}]];
  }
  paragraphStyle.tabStops = tabStops;
  paragraphStyle.defaultTabInterval = 0;
  paragraphStyle.tailIndent = 0;
}

+ (ENRMInputTableRowLayout *)layoutForEmptyLastRowBelow:(nullable ENRMInputTableRowLayout *)rowAbove
                                                  style:(ENRMInputFormatterStyle *)style
{
  CGFloat width =
      ENRMTableBorderWidth(style) + 2 * MAX(style.tableCellPaddingHorizontal, 0) + kENRMTableMinimumCellTextWidth;
  return [[ENRMInputTableRowLayout alloc]
      initWithColumnEdges:rowAbove.columnEdges ?: @[ @0, @(width) ]
               cellWidths:@[ @0 ]
                    style:style
                 isHeader:rowAbove == nil
                isLastRow:YES
                    wraps:rowAbove.wraps
              rightToLeft:rowAbove ? rowAbove.rightToLeft : style.emptyLineIsRightToLeft];
}

+ (NSParagraphStyle *)paragraphStyleForEmptyRow:(ENRMInputTableRowLayout *)row style:(ENRMInputFormatterStyle *)style
{
  NSMutableParagraphStyle *paragraphStyle = [[NSMutableParagraphStyle alloc] init];
  paragraphStyle.baseWritingDirection = row.rightToLeft ? NSWritingDirectionRightToLeft : NSWritingDirectionLeftToRight;
  paragraphStyle.firstLineHeadIndent = ENRMTableTextInset(style);
  paragraphStyle.headIndent = ENRMTableTextInset(style);
  ENRMApplyLineHeightToParagraphStyle(paragraphStyle, style.baseLineHeight);
  return paragraphStyle;
}

+ (CGFloat)verticalInsetsForRows:(NSUInteger)rows tables:(NSUInteger)tables style:(ENRMInputFormatterStyle *)style
{
  CGFloat border = ENRMTableBorderWidth(style);
  CGFloat padding = ENRMTableVerticalPadding(style);
  return rows * (border + 2 * padding) + tables * border;
}

@end
