#import "ENRMInputImageAttachment.h"
#import "StyleConfig.h"

@implementation ENRMInputImageAttachment {
  CGFloat _size;
  RCTUIColor *_tintColor;
}

+ (instancetype)attachmentForURL:(NSString *)url size:(CGFloat)size tintColor:(RCTUIColor *)tintColor
{
  StyleConfig *config = [[StyleConfig alloc] init];
  [config setInlineImageSize:size];
  [config setParagraphColor:tintColor];
  ENRMInputImageAttachment *attachment = [self attachmentForURL:url source:nil altText:@"" config:config isInline:YES];
  attachment->_size = size;
  attachment->_tintColor = tintColor;
  return attachment;
}

- (BOOL)showsURL:(NSString *)url size:(CGFloat)size tintColor:(RCTUIColor *)tintColor
{
  return _size == size && [self.imageURL isEqualToString:url] && [_tintColor isEqual:tintColor];
}

- (CGRect)attachmentBoundsForTextContainer:(NSTextContainer *)textContainer
                      proposedLineFragment:(CGRect)lineFragment
                             glyphPosition:(CGPoint)position
                            characterIndex:(NSUInteger)characterIndex
{
  NSTextStorage *textStorage = textContainer.layoutManager.textStorage;
  if (characterIndex < textStorage.length) {
    UIFont *font = [textStorage attribute:NSFontAttributeName atIndex:characterIndex effectiveRange:NULL];
    if (font != nil) {
      self.textFont = font;
    }
  }
  return [super attachmentBoundsForTextContainer:textContainer
                            proposedLineFragment:lineFragment
                                   glyphPosition:position
                                  characterIndex:characterIndex];
}

@end
