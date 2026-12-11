#import "ENRMTableRowBlockHandler.h"
#import "ENRMInputBlockType.h"

@implementation ENRMTableRowBlockHandler

- (ENRMInputBlockType)blockType
{
  return ENRMInputBlockTypeTableRow;
}

- (void)applyAttributesToParagraphStyle:(NSMutableParagraphStyle *)paragraphStyle
                             attributes:(NSMutableDictionary<NSAttributedStringKey, id> *)attributes
                             blockRange:(ENRMBlockRange *)blockRange
                                  style:(ENRMInputFormatterStyle *)style
{
  if (blockRange.ordinal == 1) {
    attributes[NSFontAttributeName] = [style fontForTraits:UIFontDescriptorTraitBold];
  }
}

- (void)applyToTextStorage:(NSTextStorage *)textStorage range:(NSRange)range style:(ENRMInputFormatterStyle *)style
{
  NSNumber *row = [textStorage attribute:ENRMBlockOrdinalAttributeName atIndex:range.location effectiveRange:NULL];
  if (row.integerValue == 1) {
    ENRMRecolorBaseText(textStorage, range, style.tableHeaderTextColor, style.baseTextColor);
  }
}

@end
