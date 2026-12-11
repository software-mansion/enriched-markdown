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

- (BOOL)isRowLineStartingAt:(NSUInteger)lineStart
{
  ENRMBlockRange *block = [_blockStore blockStartingAtLocation:lineStart];
  return block != nil && block.type == ENRMInputBlockTypeTableRow;
}

- (BOOL)isRowAtPosition:(NSUInteger)position
{
  NSString *text = [_host plainText];
  if (position > text.length) {
    return NO;
  }
  return [self isRowLineStartingAt:ENRMTableLineRange(text, position).location];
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
    if (![self isRowLineStartingAt:line.location]) {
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
  BOOL hasLineBeside = direction < 0 ? caret > 0 : caret < text.length;
  if (!atEdge || !hasLineBeside) {
    return NO;
  }
  BOOL isEmptyParagraph = line.length == 0 && [_blockStore blockStartingAtLocation:line.location] == nil;
  NSUInteger beside = direction < 0 ? caret - 1 : caret + 1;
  return !isEmptyParagraph && [self isRowAtPosition:beside];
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
  if (![self isRowLineStartingAt:line.location]) {
    return nil;
  }

  NSMutableArray<NSValue *> *rows = [NSMutableArray arrayWithObject:[NSValue valueWithRange:line]];
  NSRange row = line;
  while (row.location > 0) {
    NSRange above = ENRMTableLineRange(text, row.location - 1);
    if (![self isRowLineStartingAt:above.location]) {
      break;
    }
    [rows insertObject:[NSValue valueWithRange:above] atIndex:0];
    row = above;
  }
  NSUInteger rowIndex = rows.count - 1;
  row = line;
  while (NSMaxRange(row) < text.length) {
    NSRange below = ENRMTableLineRange(text, NSMaxRange(row) + 1);
    if (![self isRowLineStartingAt:below.location]) {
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

- (ENRMTableStep)removeRowAtIndex:(NSUInteger)rowIndex
                          ofTable:(ENRMTablePosition *)table
                         caretRow:(NSInteger)caretRow
                      caretColumn:(NSUInteger)caretColumn
{
  NSString *text = [_host plainText];
  NSRange row = [table rowAtIndex:rowIndex];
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
  [self replaceRange:NSMakeRange(start, end - start) withText:@""];
  [self restoreBlock:nil atLineStart:start];
  return [self finishChangeWithCaret:start];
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
    if (cell.index > 0) {
      return [self caretStepTo:cell.range.location - 1];
    }
    if (table.rowIndex > 0) {
      return [self caretStepTo:NSMaxRange([table rowAtIndex:table.rowIndex - 1])];
    }
    return [self caretStepTo:NSNotFound];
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
  ENRMTableCell cell = table.cell;

  if (cell.index > 0) {
    return [self caretStepTo:cell.range.location - 1];
  }
  if (!ENRMTableRowIsEmpty(text, row)) {
    NSUInteger caret = table.rowIndex > 0 ? NSMaxRange([table rowAtIndex:table.rowIndex - 1]) : NSNotFound;
    return [self caretStepTo:caret];
  }
  if (table.rows.count == 1) {
    return [self leaveEmptyRow:row];
  }
  ENRMTableStep step = [self removeRowAtIndex:table.rowIndex
                                      ofTable:table
                                     caretRow:(NSInteger)table.rowIndex - 1
                                  caretColumn:table.columns];
  if (table.rowIndex == 0) {
    step.caret = row.location;
  }
  return step;
}

#pragma mark - Commands

- (ENRMTableStep)insertTableWithRows:(NSInteger)rows columns:(NSInteger)columns atPosition:(NSUInteger)position
{
  NSString *text = [_host plainText];
  if (position > text.length || [self tableAtPosition:position] != nil) {
    return kENRMTableStepUnhandled;
  }
  NSUInteger rowCount = ENRMClampedTableSize(rows);
  NSUInteger columnCount = ENRMClampedTableSize(columns);
  NSRange line = ENRMTableLineRange(text, position);
  BOOL replacesLine = line.length == 0 && [_blockStore blockStartingAtLocation:line.location] == nil;

  NSString *rowText = ENRMTableEmptyRowText(columnCount);
  NSMutableArray<NSString *> *rowTexts = [NSMutableArray arrayWithCapacity:rowCount];
  for (NSUInteger row = 0; row < rowCount; row++) {
    [rowTexts addObject:rowText];
  }
  NSString *tableText = [rowTexts componentsJoinedByString:@"\n"];
  NSUInteger first = replacesLine ? line.location : NSMaxRange(line) + 1;
  [self replaceRange:NSMakeRange(NSMaxRange(line), 0)
            withText:replacesLine ? tableText : [@"\n" stringByAppendingString:tableText]];

  NSString *alignments = ENRMTableAlignmentsForColumns(nil, columnCount);
  for (NSUInteger row = 0; row < rowCount; row++) {
    [self setRowWithAlignments:alignments atLineStart:first + row * (rowText.length + 1)];
  }
  return [self finishChangeWithCaret:first];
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
  return [self removeRowAtIndex:table.rowIndex
                        ofTable:table
                       caretRow:(NSInteger)table.rowIndex
                    caretColumn:table.cell.index];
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
