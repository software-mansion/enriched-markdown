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
  snapshot->codeBlock = type == ENRMInputBlockTypeCodeBlock;
  snapshot->taskList = type == ENRMInputBlockTypeTaskListItem;
  snapshot->taskListChecked = snapshot->taskList && block.checked;
}

+ (ENRMInputStyleSnapshot)snapshotAtCurrentCursor:(id<ENRMInputStyleStateDataSource>)dataSource
{
  NSUInteger cursor = [dataSource selectedRange].location;
  ENRMInputStyleSnapshot snapshot = {};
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

  return snapshot;
}

+ (ENRMInputStyleSnapshot)snapshotForRange:(NSRange)range dataSource:(id<ENRMInputStyleStateDataSource>)dataSource
{
  ENRMInputStyleSnapshot snapshot = {};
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

  return snapshot;
}

@end
