#import "ENRMImageStyleHandler.h"
#import "ENRMInputImageAttachment.h"

@implementation ENRMImageStyleHandler

- (ENRMInputStyleType)styleType
{
  return ENRMInputStyleTypeImage;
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
  if (![formattingRange isImageOnPlaceholderInText:storage.string]) {
    return;
  }

  NSString *url = formattingRange.url ?: @"";
  id current = [storage attribute:NSAttachmentAttributeName atIndex:range.location effectiveRange:NULL];
  ENRMInputImageAttachment *attachment = [current isKindOfClass:[ENRMInputImageAttachment class]] ? current : nil;
  if (![attachment showsURL:url size:style.inlineImageSize tintColor:style.baseTextColor]) {
    attachment = [ENRMInputImageAttachment attachmentForURL:url
                                                       size:style.inlineImageSize
                                                  tintColor:style.baseTextColor];
    [storage addAttribute:NSAttachmentAttributeName value:attachment range:range];
  }
#if !TARGET_OS_OSX
  attachment.accessibilityLabel = formattingRange.alt;
#endif
}

@end
