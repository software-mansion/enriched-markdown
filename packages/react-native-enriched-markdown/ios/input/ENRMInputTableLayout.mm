#import "ENRMInputTableLayout.h"
#import "ENRMInputBlockType.h"
#import "ENRMTableCells.h"
#import "ParagraphStyleUtils.h"
#include <vector>

NSAttributedStringKey const ENRMTableRowLayoutAttributeName = @"ENRMTableRowLayout";

static const CGFloat kENRMTableMinimumCellTextWidth = 24;
static const CGFloat kENRMTableMinimumWrappedTabInterval = 8;

static CGFloat ENRMTableBorderWidth(ENRMInputFormatterStyle *style)
{
  return MAX(style.tableBorderWidth, 0);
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
  [cell removeAttribute:NSKernAttributeName range:whole];
  CGRect bounds = [cell boundingRectWithSize:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)
                                     options:NSStringDrawingUsesLineFragmentOrigin
                                     context:nil];
  return ceil(bounds.size.width);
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

static void ENRMTableRemoveKern(NSTextStorage *textStorage, NSRange range)
{
  NSMutableArray<NSValue *> *kerned = [NSMutableArray array];
  [textStorage enumerateAttribute:NSKernAttributeName
                          inRange:range
                          options:0
                       usingBlock:^(id value, NSRange run, BOOL *stop) {
                         if (value != nil) {
                           [kerned addObject:[NSValue valueWithRange:run]];
                         }
                       }];
  for (NSValue *run in kerned) {
    [textStorage removeAttribute:NSKernAttributeName range:run.rangeValue];
  }
}

static BOOL ENRMTableIsRightToLeftAt(NSString *string, NSUInteger index)
{
  unichar unit = [string characterAtIndex:index];
  if (CFStringIsSurrogateLowCharacter(unit) && index > 0) {
    unit = [string characterAtIndex:index - 1];
  }
  return (unit >= 0x0590 && unit <= 0x08FF) || (unit >= 0xFB1D && unit <= 0xFDFF) ||
         (unit >= 0xFE70 && unit <= 0xFEFF) || unit == 0xD802 || unit == 0xD803 || unit == 0xD83A || unit == 0xD83B;
}

static NSRange ENRMTableKernedRangeBesideSeparator(NSString *string, NSRange row, NSUInteger at)
{
  NSRange none = NSMakeRange(NSNotFound, 0);
  if ([string characterAtIndex:at] != kENRMTableCellSeparator || at == row.location ||
      [string characterAtIndex:at - 1] == kENRMTableCellSeparator) {
    return none;
  }
  if (!ENRMTableIsRightToLeftAt(string, at - 1)) {
    return [string rangeOfComposedCharacterSequenceAtIndex:at - 1];
  }
  BOOL hasTextAfter = at + 1 < NSMaxRange(row) && [string characterAtIndex:at + 1] != kENRMTableCellSeparator;
  if (hasTextAfter && ENRMTableIsRightToLeftAt(string, at + 1)) {
    return [string rangeOfComposedCharacterSequenceAtIndex:at + 1];
  }
  return none;
}

@implementation ENRMInputTableRowLayout

- (instancetype)initWithColumnEdges:(NSArray<NSNumber *> *)columnEdges
                              style:(ENRMInputFormatterStyle *)style
                           isHeader:(BOOL)isHeader
                          isLastRow:(BOOL)isLastRow
                              wraps:(BOOL)wraps
{
  if (self = [super init]) {
    CGFloat padding = MAX(style.tableCellPaddingVertical, 0);
    _columnEdges = [columnEdges copy];
    _borderWidth = ENRMTableBorderWidth(style);
    _topInset = _borderWidth + padding;
    _bottomInset = padding + (isLastRow ? _borderWidth : 0);
    _isHeader = isHeader;
    _isLastRow = isLastRow;
    _wraps = wraps;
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
         [_columnEdges isEqualToArray:other.columnEdges];
}

- (NSUInteger)hash
{
  return _columnEdges.hash ^ (NSUInteger)(_isHeader ? 1 : 0) ^ (NSUInteger)(_isLastRow ? 2 : 0);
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
      BOOL touchesScope = row.length > 0 ? NSIntersectionRange(row, scope).length > 0
                                         : row.location >= scope.location && row.location <= NSMaxRange(scope);
      isInScope = isInScope || touchesScope;
      isInText = isInText && NSMaxRange(row) <= length;
      index++;
    }
    if (isInScope && isInText) {
      [self layOutRows:[blockRanges subarrayWithRange:NSMakeRange(first, index - first)]
           inTextStorage:textStorage
                   style:style
          availableWidth:availableWidth];
    }
  }
}

+ (void)layOutRows:(NSArray<ENRMBlockRange *> *)rows
     inTextStorage:(NSTextStorage *)textStorage
             style:(ENRMInputFormatterStyle *)style
    availableWidth:(CGFloat)availableWidth
{
  NSString *string = textStorage.string;
  NSUInteger length = string.length;
  CGFloat border = ENRMTableBorderWidth(style);
  CGFloat padding = MAX(style.tableCellPaddingHorizontal, 0);
  CGFloat textInset = ENRMTableTextInset(style);

  NSUInteger columns = 0;
  for (ENRMBlockRange *row in rows) {
    columns = MAX(columns, ENRMTableCellCount(string, row.range));
  }
  std::vector<CGFloat> columnWidths(columns, kENRMTableMinimumCellTextWidth);
  std::vector<CGFloat> firstCellWidths(rows.count, 0);
  for (NSUInteger rowIndex = 0; rowIndex < rows.count; rowIndex++) {
    NSRange line = rows[rowIndex].range;
    ENRMTableCell cell;
    for (NSUInteger column = 0; ENRMTableCellAtIndex(string, line, column, &cell); column++) {
      CGFloat width = ENRMTableCellTextWidth(textStorage, cell.range);
      columnWidths[column] = MAX(columnWidths[column], width);
      if (column == 0) {
        firstCellWidths[rowIndex] = width;
      }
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
                                                                                     style:style
                                                                                  isHeader:rowIndex == 0
                                                                                 isLastRow:rowIndex == rows.count - 1
                                                                                     wraps:wraps];
    NSMutableParagraphStyle *paragraphStyle = getOrCreateParagraphStyle(textStorage, range.location);
    if (wraps) {
      paragraphStyle.tabStops = @[];
      paragraphStyle.defaultTabInterval = MAX(border + 2 * padding, kENRMTableMinimumWrappedTabInterval);
      paragraphStyle.firstLineHeadIndent = textInset;
      paragraphStyle.headIndent = textInset;
      paragraphStyle.tailIndent = -textInset;
    } else {
      NSMutableArray<NSTextTab *> *tabStops = [NSMutableArray arrayWithCapacity:columns];
      for (NSUInteger column = 1; column < columns; column++) {
        CGFloat textStart = edges[column].doubleValue + textInset;
        NSTextAlignment alignment = NSTextAlignmentLeft;
        CGFloat location = textStart;
        unichar code = ENRMTableAlignmentAtColumn(row.alignments, column);
        if (code == 'r') {
          alignment = NSTextAlignmentRight;
          location = textStart + columnWidths[column];
        } else if (code == 'c') {
          alignment = NSTextAlignmentCenter;
          location = textStart + columnWidths[column] / 2;
        }
        [tabStops addObject:[[NSTextTab alloc] initWithTextAlignment:alignment location:location options:@{}]];
      }
      CGFloat firstCellSpace = columnWidths[0] - firstCellWidths[rowIndex];
      unichar firstCode = ENRMTableAlignmentAtColumn(row.alignments, 0);
      CGFloat firstCellOffset = firstCode == 'r' ? firstCellSpace : (firstCode == 'c' ? firstCellSpace / 2 : 0);
      paragraphStyle.tabStops = tabStops;
      paragraphStyle.defaultTabInterval = 0;
      paragraphStyle.firstLineHeadIndent = textInset + firstCellOffset;
      paragraphStyle.headIndent = textInset;
      paragraphStyle.tailIndent = 0;
    }
    ENRMTableSetAttribute(textStorage, NSParagraphStyleAttributeName, paragraphStyle, range);
    ENRMTableSetAttribute(textStorage, ENRMTableRowLayoutAttributeName, layout, range);

    ENRMTableRemoveKern(textStorage, range);
    if (wraps && padding > 0) {
      for (NSUInteger at = row.range.location; at < NSMaxRange(row.range); at++) {
        NSRange kerned = ENRMTableKernedRangeBesideSeparator(string, row.range, at);
        if (kerned.length > 0) {
          [textStorage addAttribute:NSKernAttributeName value:@(padding) range:kerned];
        }
      }
    }
  }
}

+ (ENRMInputTableRowLayout *)layoutForEmptyLastRowBelow:(nullable ENRMInputTableRowLayout *)rowAbove
                                                  style:(ENRMInputFormatterStyle *)style
{
  CGFloat width =
      ENRMTableBorderWidth(style) + 2 * MAX(style.tableCellPaddingHorizontal, 0) + kENRMTableMinimumCellTextWidth;
  return [[ENRMInputTableRowLayout alloc] initWithColumnEdges:rowAbove.columnEdges ?: @[ @0, @(width) ]
                                                        style:style
                                                     isHeader:rowAbove == nil
                                                    isLastRow:YES
                                                        wraps:rowAbove.wraps];
}

+ (NSParagraphStyle *)paragraphStyleForEmptyRowWithStyle:(ENRMInputFormatterStyle *)style
{
  NSMutableParagraphStyle *paragraphStyle = [[NSMutableParagraphStyle alloc] init];
  paragraphStyle.firstLineHeadIndent = ENRMTableTextInset(style);
  paragraphStyle.headIndent = ENRMTableTextInset(style);
  ENRMApplyLineHeightToParagraphStyle(paragraphStyle, style.baseLineHeight);
  return paragraphStyle;
}

@end
