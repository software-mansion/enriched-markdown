#import "ENRMBlockquoteBlockHandler.h"
#import "ENRMInputBlockType.h"

@implementation ENRMBlockquoteBlockHandler

- (ENRMInputBlockType)blockType
{
  return ENRMInputBlockTypeBlockquote;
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
  CGFloat indent = style.blockquoteBorderWidth + style.blockquoteGapWidth;
  paragraphStyle.firstLineHeadIndent = indent;
  paragraphStyle.headIndent = indent;
}

- (void)applyToTextStorage:(NSTextStorage *)textStorage range:(NSRange)range style:(ENRMInputFormatterStyle *)style
{
  RCTUIColor *quoteColor = style.blockquoteColor;
  if (quoteColor == nil) {
    return;
  }
  RCTUIColor *baseColor = style.baseTextColor;
  [textStorage enumerateAttribute:NSForegroundColorAttributeName
                          inRange:range
                          options:0
                       usingBlock:^(id value, NSRange run, BOOL *stop) {
                         if (value == nil || [value isEqual:baseColor]) {
                           [textStorage addAttribute:NSForegroundColorAttributeName value:quoteColor range:run];
                         }
                       }];
}

@end
