#import "ENRMTableEditCoordinator.h"
#import "ENRMBlockRange.h"
#import "ENRMBlockStore.h"

static const NSInteger kENRMMaxTableSize = 64;
static const ENRMTableStep kENRMTableStepUnhandled = {NO, NO, NO, NSNotFound};

static NSUInteger ENRMClampedTableSize(NSInteger size)
{
  return (NSUInteger)MIN(MAX(size, (NSInteger)1), kENRMMaxTableSize);
}

@interface ENRMTablePosition ()
@property (nonatomic, copy, readwrite) NSArray<NSValue *> *rows;
@property (nonatomic, readwrite) NSUInteger rowIndex;
@property (nonatomic, readwrite) ENRMTableCell cell;
@property (nonatomic, readwrite) NSUInteger columns;
@property (nonatomic, copy, readwrite) NSString *alignments;
@end

@implementation ENRMTablePosition

- (NSRange)rowAtIndex:(NSUInteger)index
{
  return _rows[index].rangeValue;
}

@end

@interface ENRMTableReplacement ()
@property (nonatomic, readwrite) BOOL staysInRow;
@property (nonatomic, readwrite) NSRange range;
@property (nonatomic, copy, readwrite) NSString *textBefore;
@property (nonatomic, copy, readwrite) NSString *insertedText;
@property (nonatomic, copy, readwrite) NSString *textAfter;
@property (nonatomic, readwrite) NSUInteger caret;
@property (nonatomic, readwrite) NSRange replacedLineStarts;
@property (nonatomic, strong, readwrite) NSMutableArray<ENRMBlockRange *> *blocks;
@end

@implementation ENRMTableReplacement

- (instancetype)initWithRange:(NSRange)range insertedText:(NSString *)insertedText
{
  if (self = [super init]) {
    _range = range;
    _textBefore = @"";
    _insertedText = [insertedText copy];
    _textAfter = @"";
    _caret = range.location + insertedText.length;
    _blocks = [NSMutableArray array];
  }
  return self;
}

- (NSUInteger)insertionStart
{
  return _range.location + _textBefore.length;
}

- (void)setBlock:(nullable ENRMBlockRange *)block atLineStart:(NSUInteger)lineStart
{
  NSRange line = NSMakeRange(lineStart, 0);
  ENRMBlockRange *moved = [block copy] ?: [ENRMBlockRange rangeWithType:ENRMInputBlockTypeParagraph range:line];
  moved.range = line;
  [_blocks addObject:moved];
}

@end

@implementation ENRMTableEditCoordinator {
  ENRMBlockStore *_blockStore;
  __weak id<ENRMTableEditHost> _host;
  BOOL _textChanged;
}

- (instancetype)initWithBlockStore:(ENRMBlockStore *)blockStore host:(id<ENRMTableEditHost>)host
{
  if (self = [super init]) {
    _blockStore = blockStore;
    _host = host;
  }
  return self;
}

#pragma mark - Queries

- (BOOL)isRowAtPosition:(NSUInteger)position
{
  NSString *text = [_host plainText];
  if (position > text.length) {
    return NO;
  }
  return [_blockStore isTableRowStartingAtLocation:ENRMTableLineRange(text, position).location];
}

- (BOOL)touchesOnlyRowsInRange:(NSRange)range
{
  NSString *text = [_host plainText];
  if (NSMaxRange(range) > text.length) {
    return NO;
  }
  NSRange paragraphs = [text paragraphRangeForRange:range];
  NSUInteger position = paragraphs.location;
  do {
    NSRange line = ENRMTableLineRange(text, position);
    if (![_blockStore isTableRowStartingAtLocation:line.location]) {
      return NO;
    }
    position = NSMaxRange(line) + 1;
  } while (position < NSMaxRange(paragraphs));
  return YES;
}

- (BOOL)staysOutOfTableAtCaret:(NSUInteger)caret direction:(NSInteger)direction
{
  NSString *text = [_host plainText];
  if (caret > text.length) {
    return NO;
  }
  NSRange line = ENRMTableLineRange(text, caret);
  BOOL atEdge = direction < 0 ? caret == line.location : caret == NSMaxRange(line);
  BOOL isRowAbove = [self isRowAboveLine:line];
  BOOL isRowBelow = [self isRowBelowLine:line];
  return atEdge && (direction < 0 ? isRowAbove : isRowBelow) &&
         (![self isEmptyParagraph:line] || (isRowAbove && isRowBelow));
}

- (BOOL)isEmptyParagraph:(NSRange)line
{
  return line.length == 0 && [_blockStore blockStartingAtLocation:line.location] == nil;
}

- (BOOL)isRowAboveLine:(NSRange)line
{
  return line.location > 0 && [self isRowAtPosition:line.location - 1];
}

- (BOOL)isRowBelowLine:(NSRange)line
{
  return NSMaxRange(line) < [_host plainText].length && [self isRowAtPosition:NSMaxRange(line) + 1];
}

- (NSRange)rangeForDeletingRange:(NSRange)range fromCaret:(NSUInteger)caret
{
  if (![self isRowAtPosition:range.location] && ![self isRowAtPosition:NSMaxRange(range)]) {
    return range;
  }
  ENRMTableCell cell;
  if ([self cell:&cell atPosition:caret]) {
    return NSIntersectionRange(range, cell.range);
  }
  NSRange line = ENRMTableLineRange([_host plainText], caret);
  if ([self isEmptyParagraph:line]) {
    return NSMakeRange(range.location == caret ? caret : caret - 1, 1);
  }
  return NSIntersectionRange(range, line);
}

- (NSUInteger)rowCount
{
  NSUInteger count = 0;
  for (ENRMBlockRange *block in _blockStore.allRanges) {
    if (block.type == ENRMInputBlockTypeTableRow) {
      count++;
    }
  }
  return count;
}

- (NSUInteger)tableCount
{
  NSUInteger count = 0;
  for (ENRMBlockRange *block in _blockStore.allRanges) {
    if (block.type == ENRMInputBlockTypeTableRow && block.ordinal == 1) {
      count++;
    }
  }
  return count;
}

- (nullable ENRMTablePosition *)tableAtPosition:(NSUInteger)position
{
  NSString *text = [_host plainText];
  if (position > text.length) {
    return nil;
  }
  NSRange line = ENRMTableLineRange(text, position);
  if (![_blockStore isTableRowStartingAtLocation:line.location]) {
    return nil;
  }

  NSMutableArray<NSValue *> *rows = [NSMutableArray arrayWithObject:[NSValue valueWithRange:line]];
  NSRange row = line;
  while (row.location > 0) {
    NSRange above = ENRMTableLineRange(text, row.location - 1);
    if (![_blockStore isTableRowStartingAtLocation:above.location]) {
      break;
    }
    [rows insertObject:[NSValue valueWithRange:above] atIndex:0];
    row = above;
  }
  NSUInteger rowIndex = rows.count - 1;
  row = line;
  while (NSMaxRange(row) < text.length) {
    NSRange below = ENRMTableLineRange(text, NSMaxRange(row) + 1);
    if (![_blockStore isTableRowStartingAtLocation:below.location]) {
      break;
    }
    [rows addObject:[NSValue valueWithRange:below]];
    row = below;
  }

  NSUInteger columns = 0;
  for (NSValue *value in rows) {
    columns = MAX(columns, ENRMTableCellCount(text, value.rangeValue));
  }

  ENRMTablePosition *table = [[ENRMTablePosition alloc] init];
  table.rows = rows;
  table.rowIndex = rowIndex;
  table.cell = ENRMTableCellAtPosition(text, line, position);
  table.columns = columns;
  table.alignments =
      ENRMTableAlignmentsForColumns([_blockStore blockStartingAtLocation:line.location].alignments, columns);
  return table;
}

- (BOOL)cell:(ENRMTableCell *)cell atPosition:(NSUInteger)position
{
  NSString *text = [_host plainText];
  if (position > text.length) {
    return NO;
  }
  NSRange line = ENRMTableLineRange(text, position);
  if (![_blockStore isTableRowStartingAtLocation:line.location]) {
    return NO;
  }
  *cell = ENRMTableCellAtPosition(text, line, position);
  return YES;
}

#pragma mark - Steps

- (ENRMTableStep)caretStepTo:(NSUInteger)caret
{
  return (ENRMTableStep){YES, NO, NO, caret};
}

- (void)replaceRange:(NSRange)range withText:(NSString *)text
{
  if (range.length == 0 && text.length == 0) {
    return;
  }
  _textChanged = YES;
  [_host replaceTableTextInRange:range withText:text];
}

- (ENRMTableStep)finishChangeWithCaret:(NSUInteger)caret
{
  NSString *text = [_host plainText];
  [_blockStore normalizeToLineBoundsInText:text];
  ENRMTableStep step = {YES, YES, _textChanged, caret == NSNotFound ? NSNotFound : MIN(caret, text.length)};
  _textChanged = NO;
  return step;
}

- (void)setRowWithAlignments:(NSString *)alignments atLineStart:(NSUInteger)lineStart
{
  NSRange line = NSMakeRange(lineStart, 0);
  ENRMBlockRange *row = [ENRMBlockRange rangeWithType:ENRMInputBlockTypeTableRow range:line];
  row.alignments = alignments;
  [_blockStore setBlock:row forParagraphRange:line inText:[_host plainText]];
}

- (void)restoreBlock:(nullable ENRMBlockRange *)block atLineStart:(NSUInteger)lineStart
{
  NSString *text = [_host plainText];
  NSRange line = NSMakeRange(MIN(lineStart, text.length), 0);
  if (block == nil) {
    [_blockStore removeBlockInParagraphRange:line inText:text];
  } else {
    [_blockStore setBlock:block forParagraphRange:line inText:text];
  }
}

- (nullable ENRMTablePosition *)writeAlignments:(NSString *)alignments toTableAt:(NSUInteger)position
{
  NSString *text = [_host plainText];
  [_blockStore normalizeToLineBoundsInText:text];
  ENRMTablePosition *table = [self tableAtPosition:MIN(position, text.length)];
  for (NSValue *row in table.rows) {
    [_blockStore blockStartingAtLocation:row.rangeValue.location].alignments = alignments;
  }
  return table;
}

- (NSUInteger)caretInRow:(NSRange)row column:(NSUInteger)column
{
  NSString *text = [_host plainText];
  ENRMTableCell cell;
  if (!ENRMTableCellAtIndex(text, row, column, &cell)) {
    cell = ENRMTableLastCell(text, row);
  }
  return NSMaxRange(cell.range);
}

- (NSUInteger)caretInTable:(nullable ENRMTablePosition *)table
                       row:(NSInteger)row
                    column:(NSUInteger)column
                  fallback:(NSUInteger)fallback
{
  if (table == nil) {
    return fallback;
  }
  NSInteger landing = MIN(MAX(row, (NSInteger)0), (NSInteger)table.rows.count - 1);
  return [self caretInRow:[table rowAtIndex:(NSUInteger)landing] column:column];
}

- (ENRMTableStep)leaveEmptyRow:(NSRange)row
{
  [self replaceRange:row withText:@""];
  [self restoreBlock:nil atLineStart:row.location];
  return [self finishChangeWithCaret:row.location];
}

- (ENRMTableStep)addRowBelowTable:(ENRMTablePosition *)table
{
  NSRange row = [table rowAtIndex:table.rowIndex];
  NSUInteger rowStart = NSMaxRange(row) + 1;
  [self replaceRange:NSMakeRange(NSMaxRange(row), 0)
            withText:[@"\n" stringByAppendingString:ENRMTableEmptyRowText(table.columns)]];
  [self setRowWithAlignments:table.alignments atLineStart:rowStart];
  return [self finishChangeWithCaret:rowStart];
}

- (ENRMTableStep)removeRowOfTable:(ENRMTablePosition *)table
                         caretRow:(NSInteger)caretRow
                      caretColumn:(NSUInteger)caretColumn
{
  NSString *text = [_host plainText];
  NSRange row = [table rowAtIndex:table.rowIndex];
  NSUInteger first = [table rowAtIndex:0].location;
  BOOL takesLineBreakAfter = NSMaxRange(row) < text.length;
  NSUInteger from = takesLineBreakAfter ? row.location : (row.location > 0 ? row.location - 1 : 0);
  NSUInteger to = takesLineBreakAfter ? NSMaxRange(row) + 1 : NSMaxRange(row);

  NSUInteger neighbourStart = row.location;
  if (!takesLineBreakAfter) {
    neighbourStart = ENRMTableLineRange(text, from).location;
  }
  NSUInteger neighbourBefore = takesLineBreakAfter ? NSMaxRange(row) + 1 : neighbourStart;
  ENRMBlockRange *neighbour = [[_blockStore blockStartingAtLocation:neighbourBefore] copy];

  [self replaceRange:NSMakeRange(from, to - from) withText:@""];
  [self restoreBlock:neighbour atLineStart:neighbourStart];
  [_blockStore normalizeToLineBoundsInText:[_host plainText]];

  ENRMTablePosition *remaining = [self tableAtPosition:MIN(first, [_host plainText].length)];
  return [self finishChangeWithCaret:[self caretInTable:remaining row:caretRow column:caretColumn fallback:from]];
}

- (ENRMTableStep)removeTable:(ENRMTablePosition *)table
{
  NSUInteger start = [table rowAtIndex:0].location;
  NSUInteger end = NSMaxRange([table rowAtIndex:table.rows.count - 1]);
  return [self leaveEmptyRow:NSMakeRange(start, end - start)];
}

- (ENRMTableStep)stepBackInTable:(ENRMTablePosition *)table
{
  if (table.cell.index > 0) {
    return [self caretStepTo:table.cell.range.location - 1];
  }
  if (table.rowIndex > 0) {
    return [self caretStepTo:NSMaxRange([table rowAtIndex:table.rowIndex - 1])];
  }
  return [self caretStepTo:NSNotFound];
}

#pragma mark - Keys

- (ENRMTableStep)moveFromPosition:(NSUInteger)position
                        direction:(NSInteger)direction
                   endsOnEmptyRow:(BOOL)endsOnEmptyRow
{
  ENRMTablePosition *table = [self tableAtPosition:position];
  if (table == nil) {
    return kENRMTableStepUnhandled;
  }
  NSString *text = [_host plainText];
  NSRange row = [table rowAtIndex:table.rowIndex];
  ENRMTableCell cell = table.cell;

  if (direction < 0) {
    return [self stepBackInTable:table];
  }

  BOOL isLastRow = table.rowIndex == table.rows.count - 1;
  if (endsOnEmptyRow && isLastRow && ENRMTableRowIsEmpty(text, row)) {
    return [self leaveEmptyRow:row];
  }
  ENRMTableCell next;
  if (ENRMTableCellAtIndex(text, row, cell.index + 1, &next)) {
    return [self caretStepTo:NSMaxRange(next.range)];
  }
  if (!isLastRow) {
    NSRange below = [table rowAtIndex:table.rowIndex + 1];
    return [self caretStepTo:NSMaxRange(ENRMTableCellAtPosition(text, below, below.location).range)];
  }
  return [self addRowBelowTable:table];
}

- (ENRMTableStep)leaveCellBackwardAtPosition:(NSUInteger)position
{
  ENRMTablePosition *table = [self tableAtPosition:position];
  if (table == nil) {
    return kENRMTableStepUnhandled;
  }
  NSString *text = [_host plainText];
  NSRange row = [table rowAtIndex:table.rowIndex];

  if (table.cell.index > 0 || !ENRMTableRowIsEmpty(text, row)) {
    return [self stepBackInTable:table];
  }
  if (table.rows.count == 1) {
    return [self leaveEmptyRow:row];
  }
  ENRMTableStep step = [self removeRowOfTable:table caretRow:(NSInteger)table.rowIndex - 1 caretColumn:table.columns];
  if (table.rowIndex == 0) {
    step.caret = row.location;
  }
  return step;
}

#pragma mark - Replacing a range

- (nullable ENRMTableReplacement *)replacementForRange:(NSRange)range
                                                  text:(NSString *)text
                                           blockRanges:(NSArray<ENRMBlockRange *> *)blockRanges
{
  NSString *plainText = [_host plainText];
  NSUInteger start = range.location;
  NSUInteger end = NSMaxRange(range);
  NSRange first = ENRMTableLineRange(plainText, start);
  NSRange last = ENRMTableLineRange(plainText, end);
  BOOL startsInRow = [_blockStore isTableRowStartingAtLocation:first.location];
  BOOL endsInRow = [_blockStore isTableRowStartingAtLocation:last.location];

  if (startsInRow && first.location == last.location) {
    ENRMTableReplacement *inRow = [[ENRMTableReplacement alloc] initWithRange:range
                                                                 insertedText:ENRMTableTextWithoutCellBreaks(text)];
    inRow.staysInRow = YES;
    inRow.textAfter = ENRMTableSeparators(ENRMTableSeparatorCount(plainText, range));
    return inRow;
  }

  ENRMBlockRange *firstInserted = blockRanges.firstObject;
  ENRMBlockRange *lastInserted = blockRanges.lastObject;
  BOOL insertsRowFirst = firstInserted.type == ENRMInputBlockTypeTableRow && firstInserted.range.location == 0;
  BOOL insertsRowLast =
      lastInserted.type == ENRMInputBlockTypeTableRow && NSMaxRange(lastInserted.range) == text.length;
  BOOL inserts = text.length > 0 || blockRanges.count > 0;
  if (!startsInRow && !endsInRow && !insertsRowFirst && !insertsRowLast) {
    return nil;
  }

  BOOL isRowAbove = [self isRowAboveLine:first];
  BOOL isRowBelow = [self isRowBelowLine:last];
  NSRange empty = [self isEmptyParagraph:first] ? first : last;
  BOOL removesEmptyLine = !inserts && NSMaxRange(first) == start && end == start + 1 && end == last.location &&
                          [self isEmptyParagraph:empty];
  if (removesEmptyLine && !([self isRowAboveLine:empty] && [self isRowBelowLine:empty])) {
    return nil;
  }

  ENRMTablePosition *table = startsInRow ? [self tableAtPosition:start] : nil;
  NSUInteger tableEnd = NSMaxRange([table.rows.lastObject rangeValue]);
  BOOL endsInSameTable = startsInRow && end <= tableEnd;
  BOOL coversTable = startsInRow && table.rowIndex == 0 && start == first.location && end >= tableEnd;
  BOOL insertsInCell = startsInRow && inserts && !coversTable;
  BOOL insertsLines = inserts && !insertsInCell;
  BOOL keepsFirstRow = startsInRow && (insertsInCell || start > first.location);
  BOOL keepsFirstLine = keepsFirstRow || !startsInRow || insertsLines;
  BOOL keepsLastRow = endsInRow && end < NSMaxRange(last);

  if (!keepsFirstLine && endsInRow && !keepsLastRow &&
      (endsInSameTable ? isRowAbove || isRowBelow : isRowAbove != isRowBelow)) {
    NSRange lines = isRowBelow ? NSMakeRange(start, end + 1 - start) : NSMakeRange(start - 1, end + 1 - start);
    ENRMTableReplacement *removal = [[ENRMTableReplacement alloc] initWithRange:lines insertedText:@""];
    removal.replacedLineStarts = NSMakeRange(first.location, last.location + 1 - first.location);
    return removal;
  }

  BOOL joinsParagraph = !endsInRow && !keepsFirstRow && keepsFirstLine;
  BOOL endsAsRow = keepsFirstRow || (insertsLines && insertsRowLast);
  BOOL isOtherTable = insertsLines || !endsInSameTable;
  NSUInteger breaks = 1;
  if (joinsParagraph) {
    breaks = endsAsRow && (end < NSMaxRange(last) || isRowBelow) ? 1 : 0;
  } else if (!keepsFirstLine) {
    breaks = isRowAbove && keepsLastRow && isOtherTable ? 1 : 0;
  } else if (endsInRow && endsAsRow && isOtherTable) {
    breaks = keepsLastRow ? 2 : (isRowBelow ? 1 : 0);
  } else if (endsInRow && !keepsLastRow) {
    breaks = 0;
  }

  ENRMTableReplacement *replacement =
      [[ENRMTableReplacement alloc] initWithRange:range
                                     insertedText:insertsInCell ? ENRMTableTextWithoutCellBreaks(text) : text];
  replacement.replacedLineStarts = NSMakeRange(first.location, last.location + 1 - first.location);
  BOOL startsNewLine = insertsLines && insertsRowFirst && (start > first.location || isRowAbove);
  if (startsNewLine) {
    replacement.textBefore = @"\n";
    replacement.caret += 1;
  }
  NSUInteger firstSeparators =
      keepsFirstRow ? ENRMTableSeparatorCount(plainText, NSMakeRange(start, NSMaxRange(first) - start)) : 0;
  NSUInteger lastSeparators =
      keepsLastRow ? ENRMTableSeparatorCount(plainText, NSMakeRange(last.location, end - last.location)) : 0;
  NSString *lineBreaks = [@"" stringByPaddingToLength:breaks withString:@"\n" startingAtIndex:0];
  replacement.textAfter = [NSString stringWithFormat:@"%@%@%@", ENRMTableSeparators(firstSeparators), lineBreaks,
                                                     ENRMTableSeparators(lastSeparators)];

  BOOL keepsFirstBlock = keepsFirstRow || (!startsInRow && !(startsNewLine && start == first.location));
  [replacement setBlock:keepsFirstBlock ? [_blockStore blockStartingAtLocation:first.location] : nil
            atLineStart:first.location];
  if (insertsLines) {
    for (ENRMBlockRange *block in blockRanges) {
      [replacement setBlock:block atLineStart:replacement.insertionStart + block.range.location];
    }
  }
  if (!keepsFirstLine || breaks > 0) {
    BOOL keepsLastBlock = keepsLastRow || (!endsInRow && !joinsParagraph && end < NSMaxRange(last));
    [replacement setBlock:keepsLastBlock ? [_blockStore blockStartingAtLocation:last.location] : nil
              atLineStart:replacement.caret + firstSeparators + breaks];
  }
  return replacement;
}

- (ENRMTableStep)performReplacement:(ENRMTableReplacement *)replacement
{
  for (ENRMBlockRange *block in _blockStore.allRanges) {
    if (NSLocationInRange(block.range.location, replacement.replacedLineStarts)) {
      [_blockStore removeBlock:block];
    }
  }
  NSUInteger start = replacement.range.location;
  [self replaceRange:replacement.range withText:replacement.insertedText];
  [self replaceRange:NSMakeRange(start + replacement.insertedText.length, 0) withText:replacement.textAfter];
  [self replaceRange:NSMakeRange(start, 0) withText:replacement.textBefore];
  for (ENRMBlockRange *block in replacement.blocks) {
    [self restoreBlock:block.type == ENRMInputBlockTypeParagraph ? nil : block atLineStart:block.range.location];
  }
  return [self finishChangeWithCaret:replacement.caret];
}

#pragma mark - Commands

- (ENRMTableStep)insertTableWithRows:(NSInteger)rows columns:(NSInteger)columns atPosition:(NSUInteger)position
{
  NSString *plainText = [_host plainText];
  if (position > plainText.length || [self isRowAtPosition:position]) {
    return kENRMTableStepUnhandled;
  }
  NSUInteger rowCount = ENRMClampedTableSize(rows);
  NSUInteger columnCount = ENRMClampedTableSize(columns);
  NSRange line = ENRMTableLineRange(plainText, position);
  BOOL replacesLine = [self isEmptyParagraph:line];

  NSString *rowText = ENRMTableEmptyRowText(columnCount);
  NSMutableString *text = [NSMutableString string];
  NSMutableArray<ENRMBlockRange *> *blocks = [NSMutableArray arrayWithCapacity:rowCount];
  for (NSUInteger row = 0; row < rowCount; row++) {
    if (row > 0 || !replacesLine) {
      [text appendString:@"\n"];
    }
    ENRMBlockRange *block = [ENRMBlockRange rangeWithType:ENRMInputBlockTypeTableRow
                                                    range:NSMakeRange(text.length, rowText.length)];
    block.alignments = ENRMTableAlignmentsForColumns(nil, columnCount);
    [blocks addObject:block];
    [text appendString:rowText];
  }
  ENRMTableReplacement *replacement = [self replacementForRange:NSMakeRange(NSMaxRange(line), 0)
                                                           text:text
                                                    blockRanges:blocks];
  replacement.caret = replacement.insertionStart + blocks.firstObject.range.location;
  return [self performReplacement:replacement];
}

- (ENRMTableStep)insertRowAtPosition:(NSUInteger)position
{
  ENRMTablePosition *table = [self tableAtPosition:position];
  return table == nil ? kENRMTableStepUnhandled : [self addRowBelowTable:table];
}

- (ENRMTableStep)insertColumnAtPosition:(NSUInteger)position
{
  ENRMTablePosition *table = [self tableAtPosition:position];
  if (table == nil) {
    return kENRMTableStepUnhandled;
  }
  NSUInteger column = table.cell.index;
  NSUInteger first = [table rowAtIndex:0].location;
  for (NSUInteger index = table.rows.count; index-- > 0;) {
    NSString *text = [_host plainText];
    NSRange row = [table rowAtIndex:index];
    ENRMTableCell cell;
    BOOL hasCell = ENRMTableCellAtIndex(text, row, column, &cell);
    NSUInteger location = hasCell ? NSMaxRange(cell.range) : NSMaxRange(row);
    NSUInteger count = hasCell ? 1 : column + 2 - ENRMTableCellCount(text, row);
    [self replaceRange:NSMakeRange(location, 0) withText:ENRMTableSeparators(count)];
  }

  NSString *alignments = [table.alignments stringByReplacingCharactersInRange:NSMakeRange(column + 1, 0)
                                                                   withString:@"-"];
  ENRMTablePosition *changed = [self writeAlignments:alignments toTableAt:first];
  return [self finishChangeWithCaret:[self caretInTable:changed
                                                    row:(NSInteger)table.rowIndex
                                                 column:column + 1
                                               fallback:first]];
}

- (ENRMTableStep)removeRowAtPosition:(NSUInteger)position
{
  ENRMTablePosition *table = [self tableAtPosition:position];
  if (table == nil) {
    return kENRMTableStepUnhandled;
  }
  if (table.rows.count == 1) {
    return [self removeTable:table];
  }
  return [self removeRowOfTable:table caretRow:(NSInteger)table.rowIndex caretColumn:table.cell.index];
}

- (ENRMTableStep)removeColumnAtPosition:(NSUInteger)position
{
  ENRMTablePosition *table = [self tableAtPosition:position];
  if (table == nil) {
    return kENRMTableStepUnhandled;
  }
  if (table.columns == 1) {
    return [self removeTable:table];
  }
  NSUInteger column = table.cell.index;
  NSUInteger first = [table rowAtIndex:0].location;
  for (NSUInteger index = table.rows.count; index-- > 0;) {
    NSString *text = [_host plainText];
    NSRange row = [table rowAtIndex:index];
    ENRMTableCell cell;
    if (!ENRMTableCellAtIndex(text, row, column, &cell)) {
      continue;
    }
    NSUInteger cells = ENRMTableCellCount(text, row);
    NSUInteger from = cells > 1 && column == cells - 1 ? cell.range.location - 1 : cell.range.location;
    NSUInteger to = cells > 1 && column < cells - 1 ? NSMaxRange(cell.range) + 1 : NSMaxRange(cell.range);
    [self replaceRange:NSMakeRange(from, to - from) withText:@""];
  }

  NSString *alignments = [table.alignments stringByReplacingCharactersInRange:NSMakeRange(column, 1) withString:@""];
  ENRMTablePosition *changed = [self writeAlignments:alignments toTableAt:first];
  return [self finishChangeWithCaret:[self caretInTable:changed
                                                    row:(NSInteger)table.rowIndex
                                                 column:column
                                               fallback:first]];
}

- (ENRMTableStep)setColumnAlignment:(NSString *)alignment atPosition:(NSUInteger)position
{
  ENRMTablePosition *table = [self tableAtPosition:position];
  if (table == nil) {
    return kENRMTableStepUnhandled;
  }
  NSUInteger column = table.cell.index;
  unichar code = ENRMTableAlignmentCode(alignment);
  if ([table.alignments characterAtIndex:column] == code) {
    return [self caretStepTo:NSNotFound];
  }
  NSString *alignments = [table.alignments stringByReplacingCharactersInRange:NSMakeRange(column, 1)
                                                                   withString:[NSString stringWithCharacters:&code
                                                                                                      length:1]];
  [self writeAlignments:alignments toTableAt:[table rowAtIndex:0].location];
  return [self finishChangeWithCaret:NSNotFound];
}

@end
