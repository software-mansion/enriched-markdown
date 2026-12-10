#import "ENRMTaskListBlockHandler.h"
#import "ENRMInputBlockType.h"

@implementation ENRMTaskListBlockHandler

- (ENRMInputBlockType)blockType
{
  return ENRMInputBlockTypeTaskListItem;
}

- (void)applyToTextStorage:(NSTextStorage *)textStorage range:(NSRange)range style:(ENRMInputFormatterStyle *)style
{
  NSNumber *checked = [textStorage attribute:ENRMBlockCheckedAttributeName atIndex:range.location effectiveRange:NULL];
  if (!checked.boolValue) {
    return;
  }
  if (style.taskListCheckedStrikethrough) {
    [textStorage addAttribute:NSStrikethroughStyleAttributeName value:@(NSUnderlineStyleSingle) range:range];
  }
  ENRMRecolorBaseText(textStorage, range, style.taskListCheckedTextColor, style.baseTextColor);
}

@end
