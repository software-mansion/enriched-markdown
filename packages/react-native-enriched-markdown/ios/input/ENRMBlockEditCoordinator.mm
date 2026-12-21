#import "ENRMBlockEditCoordinator.h"
#import "ENRMBlockRange.h"
#import "ENRMBlockStore.h"
#import "ENRMInputCodeBlocks.h"
#import "ENRMRangeStoreUtils.h"

static BOOL ENRMSelectionReachesEmptyLastLine(NSRange selection, NSString *text)
{
  return selection.length > 0 && NSMaxRange(selection) == text.length &&
         [text characterAtIndex:text.length - 1] == '\n';
}

static void ENRMEnumerateLines(NSRange selection, NSString *text, void (^visit)(NSRange line))
{
  NSRange paragraphRange = [text paragraphRangeForRange:selection];
  if (paragraphRange.length == 0) {
    visit(paragraphRange);
    return;
  }
  [text enumerateSubstringsInRange:paragraphRange
                           options:NSStringEnumerationByParagraphs | NSStringEnumerationSubstringNotRequired
                        usingBlock:^(NSString *substring, NSRange line, NSRange enclosingRange, BOOL *stop) {
                          visit(line);
                        }];
}

static void ENRMEnumerateLinesOutsideTables(NSRange selection, NSString *text, ENRMBlockStore *blockStore,
                                            void (^visit)(NSRange line))
{
  ENRMEnumerateLines(selection, text, ^(NSRange line) {
    if (![blockStore isTableRowStartingAtLocation:line.location]) {
      visit(line);
    }
  });
}

@implementation ENRMBlockEditCoordinator {
  ENRMBlockStore *_blockStore;
}

- (instancetype)initWithBlockStore:(ENRMBlockStore *)blockStore
{
  self = [super init];
  if (self) {
    _blockStore = blockStore;
  }
  return self;
}

// ── Queries ──────────────────────────────────────────────────────────

- (nullable ENRMBlockRange *)blockAtPosition:(NSUInteger)position inText:(NSString *)text
{
  if (position > text.length) {
    return nil;
  }
  NSRange paragraph = [text paragraphRangeForRange:NSMakeRange(position, 0)];
  return [_blockStore blockStartingAtLocation:paragraph.location];
}

- (nullable ENRMBlockRange *)listBlockAtPosition:(NSUInteger)position inText:(NSString *)text
{
  ENRMBlockRange *block = [self blockAtPosition:position inText:text];
  return (block != nil && ENRMBlockTypeIsListItem(block.type)) ? block : nil;
}

- (NSInteger)headingLevelAtPosition:(NSUInteger)position inText:(NSString *)text
{
  ENRMBlockRange *block = [self blockAtPosition:position inText:text];
  return block != nil ? ENRMHeadingLevelForBlockType(block.type) : 0;
}

- (BOOL)isCodeLineAtPosition:(NSUInteger)position inText:(NSString *)text
{
  ENRMBlockRange *block = [self blockAtPosition:position inText:text];
  return block != nil && block.type == ENRMInputBlockTypeCodeBlock;
}

- (BOOL)isCodeLineAboveLineAtPosition:(NSUInteger)position inText:(NSString *)text
{
  if (position > text.length) {
    return NO;
  }
  NSUInteger lineStart = [text paragraphRangeForRange:NSMakeRange(position, 0)].location;
  return lineStart > 0 && [self isCodeLineAtPosition:lineStart - 1 inText:text];
}

- (NSArray<NSValue *> *)rangesOutsideCodeLinesInRange:(NSRange)range inText:(NSString *)text
{
  NSMutableArray<NSValue *> *ranges = [NSMutableArray array];
  if (range.length == 0) {
    if (![self isCodeLineAtPosition:range.location inText:text]) {
      [ranges addObject:[NSValue valueWithRange:range]];
    }
    return ranges;
  }
  NSUInteger end = NSMaxRange(range);
  if (end > text.length) {
    return ranges;
  }
  NSUInteger position = range.location;
  NSUInteger pieceStart = NSNotFound;
  while (position < end) {
    BOOL code = [self isCodeLineAtPosition:position inText:text];
    if (!code && pieceStart == NSNotFound) {
      pieceStart = position;
    } else if (code && pieceStart != NSNotFound) {
      NSRange piece = ENRMTrimLineTerminators(NSMakeRange(pieceStart, position - pieceStart), text);
      if (piece.length > 0) {
        [ranges addObject:[NSValue valueWithRange:piece]];
      }
      pieceStart = NSNotFound;
    }
    NSUInteger lineEnd = NSMaxRange([text paragraphRangeForRange:NSMakeRange(position, 0)]);
    if (lineEnd <= position) {
      break;
    }
    position = lineEnd;
  }
  if (pieceStart != NSNotFound && end > pieceStart) {
    [ranges addObject:[NSValue valueWithRange:NSMakeRange(pieceStart, end - pieceStart)]];
  }
  return ranges;
}

- (NSUInteger)codeRunCount
{
  return ENRMInputCodeBlocks(_blockStore.allRanges).count;
}

- (BOOL)startsAdmonitionAtPosition:(NSUInteger)position inText:(NSString *)text
{
  ENRMBlockRange *block = [self blockAtPosition:position inText:text];
  if (block.type != ENRMInputBlockTypeAdmonition) {
    return NO;
  }
  NSUInteger lineStart = [text paragraphRangeForRange:NSMakeRange(position, 0)].location;
  if (lineStart == 0) {
    return YES;
  }
  ENRMBlockRange *above = [self blockAtPosition:lineStart - 1 inText:text];
  return above.type != ENRMInputBlockTypeAdmonition || above.level != block.level;
}

- (NSUInteger)admonitionCount
{
  NSUInteger count = 0;
  ENRMBlockRange *previous = nil;
  for (ENRMBlockRange *line in _blockStore.allRanges) {
    BOOL continues = previous.type == ENRMInputBlockTypeAdmonition && previous.level == line.level &&
                     NSMaxRange(previous.range) + 1 == line.range.location;
    if (line.type == ENRMInputBlockTypeAdmonition && !continues) {
      count++;
    }
    previous = line;
  }
  return count;
}

- (NSString *)languageOfBlockWithCodeLine:(ENRMBlockRange *)codeLine
{
  for (NSArray<ENRMBlockRange *> *lines in ENRMInputCodeBlocks(_blockStore.allRanges)) {
    if ([lines containsObject:codeLine]) {
      return ENRMInputCodeBlockLanguage(lines);
    }
  }
  return @"";
}

- (BOOL)isEveryLineCodeInRange:(NSRange)range inText:(NSString *)text
{
  if (NSMaxRange(range) > text.length) {
    return NO;
  }
  NSUInteger position = range.location;
  NSUInteger end = NSMaxRange(range);
  do {
    if (![self isCodeLineAtPosition:position inText:text]) {
      return NO;
    }
    NSUInteger next = NSMaxRange([text paragraphRangeForRange:NSMakeRange(position, 0)]);
    if (next <= position) {
      break;
    }
    position = next;
  } while (position < end);
  return YES;
}

- (BOOL)listStateOfType:(ENRMInputBlockType)type
             atPosition:(NSUInteger)position
                 inText:(NSString *)text
                  depth:(nullable NSInteger *)outDepth
{
  ENRMBlockRange *block = [self listBlockAtPosition:position inText:text];
  BOOL match = block != nil && block.type == type;
  if (outDepth) {
    *outDepth = match ? block.level : 0;
  }
  return match;
}

// ── Mutations ────────────────────────────────────────────────────────

- (BOOL)toggleBlockType:(ENRMInputBlockType)type
                  level:(NSInteger)level
         selectionRange:(NSRange)selection
                 inText:(NSString *)text
{
  NSRange paragraphRange = [text paragraphRangeForRange:selection];

  ENRMBlockRange *current = [_blockStore blockStartingAtLocation:paragraphRange.location];
  BOOL alreadyActive =
      current != nil && current.type == type && (type != ENRMInputBlockTypeAdmonition || current.level == level);

  if (alreadyActive) {
    ENRMEnumerateLinesOutsideTables(selection, text, _blockStore, ^(NSRange line) {
      [self->_blockStore removeBlockInParagraphRange:line inText:text];
    });
    if (ENRMSelectionReachesEmptyLastLine(selection, text) && ![_blockStore isTableRowStartingAtLocation:text.length]) {
      [_blockStore removeBlockInParagraphRange:NSMakeRange(text.length, 0) inText:text];
    }
  } else {
    ENRMEnumerateLinesOutsideTables(selection, text, _blockStore, ^(NSRange line) {
      NSInteger lineLevel = level;
      if (ENRMBlockTypeIsListItem(type)) {
        ENRMBlockRange *existing = [self listBlockAtPosition:line.location inText:text];
        if (existing.type == type) {
          return;
        }
        if (existing != nil) {
          lineLevel = existing.level;
        }
      }
      ENRMBlockRange *lineBlock = [self blockAtPosition:line.location inText:text];
      NSString *language = lineBlock.type == type ? lineBlock.language : nil;
      [self->_blockStore setBlockType:type
                                level:lineLevel
                             language:language
                              checked:NO
                    forParagraphRange:line
                               inText:text];
    });
  }

  [_blockStore normalizeToLineBoundsInText:text];
  return alreadyActive;
}

- (BOOL)toggleListType:(ENRMInputBlockType)type
        cursorPosition:(NSUInteger)cursorPos
        selectionRange:(NSRange)selection
                inText:(NSString *)text
{
  ENRMBlockRange *cursorBlock = [self listBlockAtPosition:cursorPos inText:text];
  BOOL turningOff = cursorBlock != nil && cursorBlock.type == type;

  ENRMEnumerateLinesOutsideTables(selection, text, _blockStore, ^(NSRange line) {
    if (turningOff) {
      [self->_blockStore removeBlockInParagraphRange:line inText:text];
    } else {
      ENRMBlockRange *existing = [self listBlockAtPosition:line.location inText:text];
      [self->_blockStore setBlockType:type level:existing.level forParagraphRange:line inText:text];
    }
  });

  [_blockStore normalizeToLineBoundsInText:text];
  return turningOff;
}

- (BOOL)setCodeBlockLanguage:(NSString *)language inSelection:(NSRange)selection text:(NSString *)text
{
  NSRange selectedLines = [text paragraphRangeForRange:selection];
  BOOL changed = NO;
  for (NSArray<ENRMBlockRange *> *lines in ENRMInputCodeBlocks(_blockStore.allRanges)) {
    NSUInteger start = lines.firstObject.range.location;
    NSUInteger end = NSMaxRange(lines.lastObject.range);
    BOOL isSelected = start == selectedLines.location ||
                      (start < NSMaxRange(selectedLines) && end >= selectedLines.location) ||
                      (start == text.length && ENRMSelectionReachesEmptyLastLine(selection, text));
    if (!isSelected) {
      continue;
    }
    for (ENRMBlockRange *line in lines) {
      changed = changed || ![line.language ?: @"" isEqualToString:language];
      line.language = language;
    }
  }
  return changed;
}

- (NSArray<ENRMBlockRange *> *)toggleTaskItemsCheckedInSelection:(NSRange)selection inText:(NSString *)text
{
  NSMutableArray<ENRMBlockRange *> *items = [NSMutableArray array];
  void (^collectTaskItem)(NSRange) = ^(NSRange line) {
    ENRMBlockRange *block = [self->_blockStore blockStartingAtLocation:line.location];
    if (block.type == ENRMInputBlockTypeTaskListItem) {
      [items addObject:block];
    }
  };
  ENRMEnumerateLines(selection, text, collectTaskItem);
  if (ENRMSelectionReachesEmptyLastLine(selection, text)) {
    collectTaskItem(NSMakeRange(text.length, 0));
  }
  BOOL checked = !items.firstObject.checked;
  for (ENRMBlockRange *item in items) {
    item.checked = checked;
  }
  return items;
}

- (ENRMDepthChangeResult)changeDepthBy:(NSInteger)delta
                        cursorPosition:(NSUInteger)cursorPos
                        selectionRange:(NSRange)selection
                                inText:(NSString *)text
{
  ENRMBlockRange *cursorBlock = [self listBlockAtPosition:cursorPos inText:text];
  if (cursorBlock == nil) {
    BOOL isTableRow = [self blockAtPosition:cursorPos inText:text].type == ENRMInputBlockTypeTableRow;
    if (delta > 0 && !isTableRow && [self headingLevelAtPosition:cursorPos inText:text] == 0) {
      [self toggleListType:ENRMInputBlockTypeUnorderedListItem
            cursorPosition:cursorPos
            selectionRange:selection
                    inText:text];
      return ENRMDepthChangeResultStartedList;
    }
    return ENRMDepthChangeResultNoOp;
  }

  if (delta < 0 && cursorBlock.level == 0) {
    [self toggleListType:cursorBlock.type cursorPosition:cursorPos selectionRange:selection inText:text];
    return ENRMDepthChangeResultExitedList;
  }

  ENRMEnumerateLines(selection, text, ^(NSRange line) {
    ENRMBlockRange *block = [self listBlockAtPosition:line.location inText:text];
    block.level = MIN(MAX(block.level + delta, (NSInteger)0), kENRMMaxListDepth);
  });

  [_blockStore normalizeToLineBoundsInText:text];
  return ENRMDepthChangeResultChanged;
}

@end
