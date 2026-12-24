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
  ENRMRecolorBaseText(textStorage, range, style.blockquoteColor, style.baseTextColor);
}

@end
