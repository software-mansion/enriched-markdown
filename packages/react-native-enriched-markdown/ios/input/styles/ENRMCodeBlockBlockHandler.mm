#import "ENRMCodeBlockBlockHandler.h"
#import "ENRMInputBlockType.h"

@implementation ENRMCodeBlockBlockHandler

- (ENRMInputBlockType)blockType
{
  return ENRMInputBlockTypeCodeBlock;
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
  CGFloat inset = style.codeBlockInset;
  paragraphStyle.firstLineHeadIndent = inset;
  paragraphStyle.headIndent = inset;
  paragraphStyle.tailIndent = -inset;
}

- (void)applyToTextStorage:(NSTextStorage *)textStorage range:(NSRange)range style:(ENRMInputFormatterStyle *)style
{
  NSRange fontRange = range;
  NSString *string = textStorage.string;
  NSUInteger end = NSMaxRange(range);
  if (end < string.length && [string characterAtIndex:end] == '\n' && [string characterAtIndex:end - 1] != '\n') {
    fontRange.length += 1;
  }
  [textStorage addAttribute:NSFontAttributeName value:style.codeBlockFont range:fontRange];
  if (style.codeBlockColor != nil) {
    [textStorage addAttribute:NSForegroundColorAttributeName value:style.codeBlockColor range:range];
  }
}

@end
