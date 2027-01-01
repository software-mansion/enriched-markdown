#import "ENRMSpoilerStyleHandler.h"

@implementation ENRMSpoilerStyleHandler

- (ENRMInputStyleType)styleType
{
  return ENRMInputStyleTypeSpoiler;
}

- (ENRMStyleMergingConfig *)mergingConfig
{
  return [ENRMStyleMergingConfig emptyConfig];
}

- (UIFontDescriptorSymbolicTraits)fontTraits
{
  return 0;
}

- (void)applyNonFontAttributesToTextStorage:(NSTextStorage *)storage
                                      range:(NSRange)range
                            formattingRange:(ENRMFormattingRange *)formattingRange
                                      style:(ENRMInputFormatterStyle *)style
{
  if (style.spoilerColor) {
    [storage addAttributes:@{NSForegroundColorAttributeName : style.spoilerColor, ENRMInlineColorAttributeName : @YES}
                     range:range];
  }
  if (style.spoilerBackgroundColor) {
    [storage addAttribute:NSBackgroundColorAttributeName value:style.spoilerBackgroundColor range:range];
  }
}

@end
