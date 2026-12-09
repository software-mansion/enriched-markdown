#import "ENRMBlockEditCoordinator.h"
#import "ENRMBlockRange.h"
#import "ENRMBlockStore.h"
#import "ENRMRangeStoreUtils.h"

static BOOL ENRMSelectionReachesEmptyLastLine(NSRange selection, NSString *text)
{
  return selection.length > 0 && NSMaxRange(selection) == text.length &&
         [text characterAtIndex:text.length - 1] == '\n';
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
  NSUInteger count = 0;
  ENRMBlockRange *previous = nil;
  for (ENRMBlockRange *block in _blockStore.allRanges) {
    BOOL continuesRun = previous != nil && previous.type == ENRMInputBlockTypeCodeBlock &&
                        NSMaxRange(previous.range) + 1 == block.range.location;
    if (block.type == ENRMInputBlockTypeCodeBlock && !continuesRun) {
      count++;
    }
    previous = block;
  }
  return count;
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
  BOOL alreadyActive = current != nil && current.type == type;

  if (alreadyActive) {
    [_blockStore removeBlockInParagraphRange:paragraphRange inText:text];
    if (ENRMSelectionReachesEmptyLastLine(selection, text)) {
      [_blockStore removeBlockInParagraphRange:NSMakeRange(text.length, 0) inText:text];
    }
  } else if (paragraphRange.length == 0) {
    NSInteger resolvedLevel = level;
    if (ENRMBlockTypeIsListItem(type) && current != nil && ENRMBlockTypeIsListItem(current.type)) {
      resolvedLevel = current.level;
    }
    [_blockStore setBlockType:type level:resolvedLevel forParagraphRange:paragraphRange inText:text];
  } else {
    [text
        enumerateSubstringsInRange:paragraphRange
                           options:NSStringEnumerationByParagraphs | NSStringEnumerationSubstringNotRequired
                        usingBlock:^(NSString *substring, NSRange substringRange, NSRange enclosingRange, BOOL *stop) {
                          NSInteger paragraphLevel = level;
                          if (ENRMBlockTypeIsListItem(type)) {
                            ENRMBlockRange *existing = [self listBlockAtPosition:substringRange.location inText:text];
                            if (existing.type == type) {
                              return;
                            }
                            if (existing != nil) {
                              paragraphLevel = existing.level;
                            }
                          }
                          ENRMBlockRange *lineBlock = [self blockAtPosition:substringRange.location inText:text];
                          NSString *language = lineBlock.type == type ? lineBlock.language : nil;
                          [self->_blockStore setBlockType:type
                                                    level:paragraphLevel
                                                 language:language
                                                  checked:NO
                                        forParagraphRange:substringRange
                                                   inText:text];
                        }];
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
  NSRange paragraphRange = [text paragraphRangeForRange:selection];

  if (turningOff) {
    if (paragraphRange.length == 0) {
      [_blockStore removeBlockInParagraphRange:paragraphRange inText:text];
    } else {
      [text enumerateSubstringsInRange:paragraphRange
                               options:NSStringEnumerationByParagraphs | NSStringEnumerationSubstringNotRequired
                            usingBlock:^(NSString *substring, NSRange substringRange, NSRange enclosingRange,
                                         BOOL *stop) {
                              [self->_blockStore removeBlockInParagraphRange:substringRange inText:text];
                            }];
    }
  } else {
    if (paragraphRange.length == 0) {
      NSInteger existingLevel = 0;
      ENRMBlockRange *existing = [self listBlockAtPosition:paragraphRange.location inText:text];
      if (existing != nil) {
        existingLevel = existing.level;
      }
      [_blockStore setBlockType:type level:existingLevel forParagraphRange:paragraphRange inText:text];
    } else {
      [text enumerateSubstringsInRange:paragraphRange
                               options:NSStringEnumerationByParagraphs | NSStringEnumerationSubstringNotRequired
                            usingBlock:^(NSString *substring, NSRange substringRange, NSRange enclosingRange,
                                         BOOL *stop) {
                              NSInteger existingLevel = 0;
                              ENRMBlockRange *existing = [self listBlockAtPosition:substringRange.location inText:text];
                              if (existing != nil) {
                                existingLevel = existing.level;
                              }
                              [self->_blockStore setBlockType:type
                                                        level:existingLevel
                                            forParagraphRange:substringRange
                                                       inText:text];
                            }];
    }
  }

  [_blockStore normalizeToLineBoundsInText:text];
  return turningOff;
}

- (BOOL)toggleTaskItemsCheckedInSelection:(NSRange)selection inText:(NSString *)text
{
  NSMutableArray<ENRMBlockRange *> *items = [NSMutableArray array];
  void (^collectTaskItemAt)(NSUInteger) = ^(NSUInteger lineStart) {
    ENRMBlockRange *block = [self->_blockStore blockStartingAtLocation:lineStart];
    if (block.type == ENRMInputBlockTypeTaskListItem) {
      [items addObject:block];
    }
  };
  NSRange paragraphRange = [text paragraphRangeForRange:selection];
  if (paragraphRange.length == 0) {
    collectTaskItemAt(paragraphRange.location);
  } else {
    [text enumerateSubstringsInRange:paragraphRange
                             options:NSStringEnumerationByParagraphs | NSStringEnumerationSubstringNotRequired
                          usingBlock:^(NSString *substring, NSRange substringRange, NSRange enclosingRange,
                                       BOOL *stop) { collectTaskItemAt(substringRange.location); }];
  }
  if (ENRMSelectionReachesEmptyLastLine(selection, text)) {
    collectTaskItemAt(text.length);
  }
  if (items.count == 0) {
    return NO;
  }
  BOOL checked = !items.firstObject.checked;
  for (ENRMBlockRange *item in items) {
    item.checked = checked;
  }
  return YES;
}

- (ENRMDepthChangeResult)changeDepthBy:(NSInteger)delta
                        cursorPosition:(NSUInteger)cursorPos
                        selectionRange:(NSRange)selection
                                inText:(NSString *)text
{
  ENRMBlockRange *cursorBlock = [self listBlockAtPosition:cursorPos inText:text];
  if (cursorBlock == nil) {
    if (delta > 0 && [self headingLevelAtPosition:cursorPos inText:text] == 0) {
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

  NSRange paragraphRange = [text paragraphRangeForRange:selection];

  if (paragraphRange.length == 0) {
    cursorBlock.level = MIN(MAX(cursorBlock.level + delta, (NSInteger)0), kENRMMaxListDepth);
  } else {
    [text
        enumerateSubstringsInRange:paragraphRange
                           options:NSStringEnumerationByParagraphs | NSStringEnumerationSubstringNotRequired
                        usingBlock:^(NSString *substring, NSRange substringRange, NSRange enclosingRange, BOOL *stop) {
                          ENRMBlockRange *block = [self listBlockAtPosition:substringRange.location inText:text];
                          block.level = MIN(MAX(block.level + delta, (NSInteger)0), kENRMMaxListDepth);
                        }];
  }

  [_blockStore normalizeToLineBoundsInText:text];
  return ENRMDepthChangeResultChanged;
}

@end
