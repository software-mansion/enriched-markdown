#import "ENRMInputStyleStateBuilder.h"

@implementation ENRMInputStyleStateBuilder

+ (void)setLinkStateOnSnapshot:(ENRMInputStyleSnapshot *)snapshot
                  forSelection:(NSRange)selection
                    dataSource:(id<ENRMInputStyleStateDataSource>)dataSource
{
  ENRMFormattingRange *link = [dataSource linkForSelection:selection];
  snapshot->link = link != nil;
  snapshot->linkDestination = link.url.UTF8String ?: "";
}

+ (void)setTableStateOnSnapshot:(ENRMInputStyleSnapshot *)snapshot
                     atPosition:(NSUInteger)position
                     dataSource:(id<ENRMInputStyleStateDataSource>)dataSource
{
  NSInteger row = 0;
  NSInteger column = 0;
  NSString *alignment = @"none";
  snapshot->table = [dataSource tableRow:&row column:&column alignment:&alignment atPosition:position];
  snapshot->tableRow = row;
  snapshot->tableColumn = column;
  snapshot->tableAlignment = alignment.UTF8String;
}

+ (void)setBlockStateOnSnapshot:(ENRMInputStyleSnapshot *)snapshot
                     dataSource:(id<ENRMInputStyleStateDataSource>)dataSource
{
  ENRMBlockRange *block = [dataSource blockForCursorParagraph];
  ENRMInputBlockType type = block != nil ? block.type : ENRMInputBlockTypeParagraph;
  snapshot->headingLevel = ENRMHeadingLevelForBlockType(type);
  snapshot->unorderedList = type == ENRMInputBlockTypeUnorderedListItem;
  snapshot->orderedList = type == ENRMInputBlockTypeOrderedListItem;
  snapshot->listDepth = ENRMBlockTypeIsListItem(type) ? block.level : 0;
  snapshot->blockquote = type == ENRMInputBlockTypeBlockquote;
  snapshot->admonition = type == ENRMInputBlockTypeAdmonition;
  snapshot->admonitionType = ENRMInputAdmonitionTypeName(snapshot->admonition ? block.level : 0).UTF8String;
  snapshot->codeBlock = type == ENRMInputBlockTypeCodeBlock;
  if (snapshot->codeBlock) {
    snapshot->codeBlockLanguage = [dataSource languageOfBlockWithCodeLine:block].UTF8String ?: "";
  }
  snapshot->taskList = type == ENRMInputBlockTypeTaskListItem;
  snapshot->taskListChecked = block.checked;
}

+ (ENRMInputStyleSnapshot)snapshotAtCurrentCursor:(id<ENRMInputStyleStateDataSource>)dataSource
{
  NSUInteger cursor = [dataSource selectedRange].location;
  ENRMInputStyleSnapshot snapshot = {};
  snapshot.admonitionType = ENRMInputAdmonitionTypeName(0).UTF8String;
  snapshot.tableAlignment = "none";
  if (cursor == NSNotFound) {
    return snapshot;
  }
  snapshot.bold = [dataSource isEffectiveStyleActive:ENRMInputStyleTypeStrong atPosition:cursor];
  snapshot.italic = [dataSource isEffectiveStyleActive:ENRMInputStyleTypeEmphasis atPosition:cursor];
  snapshot.underline = [dataSource isEffectiveStyleActive:ENRMInputStyleTypeUnderline atPosition:cursor];
  snapshot.strikethrough = [dataSource isEffectiveStyleActive:ENRMInputStyleTypeStrikethrough atPosition:cursor];
  snapshot.spoiler = [dataSource isEffectiveStyleActive:ENRMInputStyleTypeSpoiler atPosition:cursor];
  [self setLinkStateOnSnapshot:&snapshot forSelection:[dataSource selectedRange] dataSource:dataSource];
  [self setBlockStateOnSnapshot:&snapshot dataSource:dataSource];
  [self setTableStateOnSnapshot:&snapshot atPosition:cursor dataSource:dataSource];

  return snapshot;
}

+ (ENRMInputStyleSnapshot)snapshotForRange:(NSRange)range dataSource:(id<ENRMInputStyleStateDataSource>)dataSource
{
  ENRMInputStyleSnapshot snapshot = {};
  snapshot.admonitionType = ENRMInputAdmonitionTypeName(0).UTF8String;
  snapshot.tableAlignment = "none";
  if (range.location == NSNotFound) {
    return snapshot;
  }
  if (range.length > 0) {
    snapshot.bold = [dataSource isStyleActive:ENRMInputStyleTypeStrong inRange:range];
    snapshot.italic = [dataSource isStyleActive:ENRMInputStyleTypeEmphasis inRange:range];
    snapshot.underline = [dataSource isStyleActive:ENRMInputStyleTypeUnderline inRange:range];
    snapshot.strikethrough = [dataSource isStyleActive:ENRMInputStyleTypeStrikethrough inRange:range];
    snapshot.spoiler = [dataSource isStyleActive:ENRMInputStyleTypeSpoiler inRange:range];
  } else {
    snapshot.bold = [dataSource isEffectiveStyleActive:ENRMInputStyleTypeStrong atPosition:range.location];
    snapshot.italic = [dataSource isEffectiveStyleActive:ENRMInputStyleTypeEmphasis atPosition:range.location];
    snapshot.underline = [dataSource isEffectiveStyleActive:ENRMInputStyleTypeUnderline atPosition:range.location];
    snapshot.strikethrough = [dataSource isEffectiveStyleActive:ENRMInputStyleTypeStrikethrough
                                                     atPosition:range.location];
    snapshot.spoiler = [dataSource isEffectiveStyleActive:ENRMInputStyleTypeSpoiler atPosition:range.location];
  }
  [self setLinkStateOnSnapshot:&snapshot forSelection:range dataSource:dataSource];
  [self setBlockStateOnSnapshot:&snapshot dataSource:dataSource];
  [self setTableStateOnSnapshot:&snapshot atPosition:range.location dataSource:dataSource];

  return snapshot;
}

@end
