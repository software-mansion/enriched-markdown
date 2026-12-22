#import "ENRMEditPipeline.h"
#import "ENRMBlockHandler.h"
#import "ENRMBlockStore.h"
#import "ENRMDetectorPipeline.h"
#import "ENRMFormattingRange.h"
#import "ENRMFormattingStore.h"
#import "ENRMInputFormatter.h"
#import "ENRMUIKit.h"

@implementation ENRMEditContext

- (instancetype)initWithEditLocation:(NSUInteger)editLocation
                       deletedLength:(NSUInteger)deletedLength
                      insertedLength:(NSUInteger)insertedLength
              preEditReplacedNewline:(BOOL)preEditReplacedNewline
                    preEditBlockType:(ENRMInputBlockType)preEditBlockType
                   preEditBlockLevel:(NSInteger)preEditBlockLevel
                       pendingStyles:(NSSet<NSNumber *> *)pendingStyles
                pendingStyleRemovals:(NSSet<NSNumber *> *)pendingStyleRemovals
{
  if (self = [super init]) {
    _editLocation = editLocation;
    _deletedLength = deletedLength;
    _insertedLength = insertedLength;
    _preEditReplacedNewline = preEditReplacedNewline;
    _preEditBlockType = preEditBlockType;
    _preEditBlockLevel = preEditBlockLevel;
    _pendingStyles = [pendingStyles copy];
    _pendingStyleRemovals = [pendingStyleRemovals copy];
  }
  return self;
}

@end

@implementation ENRMEditPipeline {
  ENRMFormattingStore *_formattingStore;
  ENRMBlockStore *_blockStore;
  ENRMInputFormatter *_formatter;
  ENRMDetectorPipeline *_detectorPipeline;
  __weak id<ENRMEditPipelineHost> _host;
}

- (instancetype)initWithFormattingStore:(ENRMFormattingStore *)formattingStore
                             blockStore:(ENRMBlockStore *)blockStore
                              formatter:(ENRMInputFormatter *)formatter
                       detectorPipeline:(ENRMDetectorPipeline *)detectorPipeline
                                   host:(id<ENRMEditPipelineHost>)host
{
  if (self = [super init]) {
    _formattingStore = formattingStore;
    _blockStore = blockStore;
    _formatter = formatter;
    _detectorPipeline = detectorPipeline;
    _host = host;
  }
  return self;
}

#pragma mark - Public API

- (BOOL)processTextChangeWithContext:(ENRMEditContext *)context
{
  NSUInteger editLocation = context.editLocation;
  NSUInteger insertedLength = context.insertedLength;
  BOOL insertedLineBreak = insertedLength == 1 && ![self insertedHasGlyphContentAtLocation:editLocation
                                                                                    length:1
                                                                                      text:[_host plainText]];

  [self adjustStoresForEditAtLocation:editLocation
                        deletedLength:context.deletedLength
                       insertedLength:insertedLength
              recomputingListMetadata:!insertedLineBreak];

  NSString *plainText = [_host plainText];

  if (insertedLength > 0) {
    BOOL insertedHasGlyphContent = [self insertedHasGlyphContentAtLocation:editLocation
                                                                    length:insertedLength
                                                                      text:plainText];
    [self applyPendingStylesWithContext:context plainText:plainText hasGlyphContent:insertedHasGlyphContent];

    if (context.preEditBlockType == ENRMInputBlockTypeCodeBlock && insertedLength > 1) {
      [self keepLinesInCodeBlockInsertedAt:editLocation length:insertedLength];
    } else if (!insertedHasGlyphContent && insertedLength == 1) {
      [self reconcileBlockContinuationAfterNewlineAt:editLocation
                                    preEditBlockType:context.preEditBlockType
                                   preEditBlockLevel:context.preEditBlockLevel];
      // Continuation re-seeds fresh block ranges whose ordinal defaults to 1;
      // normalize again so the list-metadata pass renumbers the adjacent run.
      [_blockStore normalizeToLineBoundsInText:[_host plainText]];
    }
  }

  // Determine whether the edit touched a newline (for full-vs-scoped formatting).
  BOOL touchedNewline = context.preEditReplacedNewline;
  if (!touchedNewline && insertedLength > 0) {
    NSString *postEditText = [_host plainText];
    NSUInteger insertedEnd = MIN(editLocation + insertedLength, postEditText.length);
    if (editLocation < insertedEnd) {
      NSRange insertedRun = NSMakeRange(editLocation, insertedEnd - editLocation);
      touchedNewline = [postEditText rangeOfCharacterFromSet:[NSCharacterSet newlineCharacterSet]
                                                     options:0
                                                       range:insertedRun]
                           .location != NSNotFound;
    }
  }

  return touchedNewline;
}

- (NSString *)adjustStoresForEditAtLocation:(NSUInteger)editLocation
                              deletedLength:(NSUInteger)deletedLength
                             insertedLength:(NSUInteger)insertedLength
{
  return [self adjustStoresForEditAtLocation:editLocation
                               deletedLength:deletedLength
                              insertedLength:insertedLength
                     recomputingListMetadata:YES];
}

- (NSString *)adjustStoresForEditAtLocation:(NSUInteger)editLocation
                              deletedLength:(NSUInteger)deletedLength
                             insertedLength:(NSUInteger)insertedLength
                    recomputingListMetadata:(BOOL)recomputesListMetadata
{
  [_formattingStore adjustForEditAtLocation:editLocation deletedLength:deletedLength insertedLength:insertedLength];
  [_blockStore adjustForEditAtLocation:editLocation deletedLength:deletedLength insertedLength:insertedLength];
  [self pruneOrphanedBlockAnchors];
  NSString *plainText = [_host plainText];
  [_formattingStore removeImageRangesOffPlaceholdersInText:plainText];
  [_blockStore normalizeToLineBoundsInText:plainText recomputingListMetadata:recomputesListMetadata];
  return plainText;
}

- (void)pruneOrphanedBlockAnchors
{
  NSString *text = [_host textStorage].string;
  for (ENRMBlockRange *block in _blockStore.allRanges) {
    if (!ENRMBlockTypePersistsWhenEmpty(block.type)) {
      continue;
    }
    NSUInteger anchor = MIN(block.range.location, text.length);
    if ([text paragraphRangeForRange:NSMakeRange(anchor, 0)].location != anchor) {
      [_blockStore removeBlock:block];
    }
  }
}

- (void)detectLinksAtLocation:(NSUInteger)editLocation insertedLength:(NSUInteger)insertedLength
{
  NSString *currentText = [_host plainText];
  NSUInteger clampedEditLocation = MIN(editLocation, currentText.length);
  NSUInteger clampedInsertedLength = MIN(insertedLength, currentText.length - clampedEditLocation);
  [_detectorPipeline processTextChange:currentText
                     modificationRange:NSMakeRange(clampedEditLocation, clampedInsertedLength)];
}

#pragma mark - Pending styles (private)

- (void)applyPendingStylesWithContext:(ENRMEditContext *)context
                            plainText:(NSString *)plainText
                      hasGlyphContent:(BOOL)insertedHasGlyphContent
{
  NSRange insertedRange = NSMakeRange(context.editLocation, context.insertedLength);

  if (insertedHasGlyphContent) {
    for (NSNumber *styleNum in context.pendingStyles) {
      ENRMFormattingRange *newRange = [ENRMFormattingRange rangeWithType:(ENRMInputStyleType)styleNum.integerValue
                                                                   range:insertedRange];
      [_formattingStore addRange:newRange];
    }
  }

  // adjustForEditAtLocation may have expanded an existing range to cover
  // the insertion — carve out the inserted portion for removed styles.
  for (NSNumber *styleNum in context.pendingStyleRemovals) {
    [_formattingStore removeType:(ENRMInputStyleType)styleNum.integerValue inRange:insertedRange];
  }
}

- (BOOL)insertedHasGlyphContentAtLocation:(NSUInteger)location length:(NSUInteger)length text:(NSString *)text
{
  NSUInteger insertedEnd = location + length;
  if (insertedEnd > text.length)
    return NO;
  NSCharacterSet *newlines = [NSCharacterSet newlineCharacterSet];
  for (NSUInteger i = location; i < insertedEnd; i++) {
    if (![newlines characterIsMember:[text characterAtIndex:i]]) {
      return YES;
    }
  }
  return NO;
}

#pragma mark - Block continuation (private)

- (void)keepLinesInCodeBlockInsertedAt:(NSUInteger)location length:(NSUInteger)length
{
  NSString *text = [_host plainText];
  NSUInteger end = MIN(location + length, text.length);
  NSRange line = [text paragraphRangeForRange:NSMakeRange(MIN(location, end), 0)];
  NSString *language = [_blockStore blockStartingAtLocation:line.location].language;
  while (YES) {
    [_blockStore setBlockType:ENRMInputBlockTypeCodeBlock
                        level:0
                     language:language
                      checked:NO
            forParagraphRange:line
                       inText:text];
    NSUInteger next = NSMaxRange(line);
    if (next > end || next == line.location || ![self isLineStart:next inText:text]) {
      break;
    }
    line = [text paragraphRangeForRange:NSMakeRange(next, 0)];
  }
  [_blockStore normalizeToLineBoundsInText:text];
}

- (BOOL)isLineStart:(NSUInteger)location inText:(NSString *)text
{
  return [text paragraphRangeForRange:NSMakeRange(location, 0)].location == location;
}

- (void)reconcileBlockContinuationAfterNewlineAt:(NSUInteger)newlineLocation
                                preEditBlockType:(ENRMInputBlockType)blockType
                               preEditBlockLevel:(NSInteger)blockLevel
{
  id<ENRMBlockHandler> handler = [_formatter handlerForBlockType:blockType];
  if (!handler || ![handler respondsToSelector:@selector(continuesOnNewline)] || !handler.continuesOnNewline) {
    return;
  }

  NSString *text = [_host plainText];
  NSUInteger newLineLocation = newlineLocation + 1;
  if (newLineLocation > text.length) {
    return;
  }
  NSRange originalParagraph = [text paragraphRangeForRange:NSMakeRange(newlineLocation, 0)];
  NSRange newParagraph = [text paragraphRangeForRange:NSMakeRange(newLineLocation, 0)];

  ENRMBlockRange *original = [_blockStore blockStartingAtLocation:originalParagraph.location];
  ENRMBlockRange *next = [_blockStore blockStartingAtLocation:newParagraph.location];
  ENRMBlockRange *source = original ?: next;
  NSString *language = source.type == blockType ? source.language : nil;
  BOOL checked = source.type == blockType && source.checked;
  BOOL textMovedDown =
      originalParagraph.length == 1 && newParagraph.length > 0 && [text characterAtIndex:newParagraph.location] != '\n';
  [_blockStore setBlockType:blockType
                      level:blockLevel
                   language:language
                    checked:checked && !textMovedDown
          forParagraphRange:originalParagraph
                     inText:text];
  if (original != nil && next != nil) {
    return;
  }
  [_blockStore setBlockType:blockType
                      level:blockLevel
                   language:language
                    checked:checked && textMovedDown
          forParagraphRange:newParagraph
                     inText:text];
}

@end
