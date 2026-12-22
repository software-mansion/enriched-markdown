#import "ENRMHorizontalRuleBlockHandler.h"
#import "ENRMInputBlockType.h"
#import "ENRMInputRuleAttachment.h"

@implementation ENRMHorizontalRuleBlockHandler

- (ENRMInputBlockType)blockType
{
  return ENRMInputBlockTypeHorizontalRule;
}

- (void)applyAttributesToParagraphStyle:(NSMutableParagraphStyle *)paragraphStyle
                             attributes:(NSMutableDictionary<NSAttributedStringKey, id> *)attributes
                             blockRange:(ENRMBlockRange *)blockRange
                                  style:(ENRMInputFormatterStyle *)style
{
}

- (void)applyToTextStorage:(NSTextStorage *)textStorage range:(NSRange)range style:(ENRMInputFormatterStyle *)style
{
  if (range.length != 1 || [textStorage.string characterAtIndex:range.location] != kENRMHorizontalRulePlaceholder) {
    return;
  }
  id current = [textStorage attribute:NSAttachmentAttributeName atIndex:range.location effectiveRange:NULL];
  if ([current isKindOfClass:[ENRMInputRuleAttachment class]] &&
      [(ENRMInputRuleAttachment *)current drawsColor:style.thematicBreakColor thickness:style.thematicBreakHeight]) {
    return;
  }
  ENRMInputRuleAttachment *attachment = [ENRMInputRuleAttachment attachmentWithColor:style.thematicBreakColor
                                                                           thickness:style.thematicBreakHeight];
  [textStorage addAttribute:NSAttachmentAttributeName value:attachment range:range];
}

@end
