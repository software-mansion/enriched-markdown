#import "ENRMTaskListBlockHandler.h"
#import "ENRMInputBlockType.h"

@implementation ENRMTaskListBlockHandler

- (ENRMInputBlockType)blockType
{
  return ENRMInputBlockTypeTaskListItem;
}

- (BOOL)continuesOnNewline
{
  return YES;
}

- (void)applyAttributesToParagraphStyle:(NSMutableParagraphStyle *)paragraphStyle
                             attributes:(NSMutableDictionary<NSAttributedStringKey, id> *)attributes
                             blockRange:(ENRMBlockRange *)blockRange
                                  style:(ENRMInputFormatterStyle *)style
{
  NSInteger depth = MIN(MAX(blockRange.level, (NSInteger)0), kENRMMaxListDepth);
  CGFloat indent = (depth + 1) * kENRMListIndentPerDepth;
  paragraphStyle.firstLineHeadIndent = indent;
  paragraphStyle.headIndent = indent;
  paragraphStyle.paragraphSpacingBefore = style.listItemSpacing;
  attributes[ENRMBlockCheckedAttributeName] = @(blockRange.checked);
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
  RCTUIColor *checkedTextColor = style.taskListCheckedTextColor;
  if (checkedTextColor == nil) {
    return;
  }
  RCTUIColor *baseColor = style.baseTextColor;
  [textStorage enumerateAttribute:NSForegroundColorAttributeName
                          inRange:range
                          options:0
                       usingBlock:^(id value, NSRange run, BOOL *stop) {
                         if (value == nil || [value isEqual:baseColor]) {
                           [textStorage addAttribute:NSForegroundColorAttributeName value:checkedTextColor range:run];
                         }
                       }];
}

@end
