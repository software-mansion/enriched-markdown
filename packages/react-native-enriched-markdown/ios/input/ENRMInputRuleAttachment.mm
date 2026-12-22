#import "ENRMInputRuleAttachment.h"

@implementation ENRMInputRuleAttachment {
  RCTUIColor *_color;
  CGFloat _thickness;
}

+ (instancetype)attachmentWithColor:(nullable RCTUIColor *)color thickness:(CGFloat)thickness
{
  ENRMInputRuleAttachment *attachment = [[self alloc] initWithData:nil ofType:nil];
  attachment->_color = color;
  attachment->_thickness = thickness;
  return attachment;
}

- (BOOL)drawsColor:(nullable RCTUIColor *)color thickness:(CGFloat)thickness
{
  return _thickness == thickness && (_color == color || [_color isEqual:color]);
}

- (CGRect)attachmentBoundsForTextContainer:(NSTextContainer *)textContainer
                      proposedLineFragment:(CGRect)lineFragment
                             glyphPosition:(CGPoint)position
                            characterIndex:(NSUInteger)characterIndex
{
  UIFont *font = nil;
  NSTextStorage *textStorage = textContainer.layoutManager.textStorage;
  if (characterIndex < textStorage.length) {
    font = [textStorage attribute:NSFontAttributeName atIndex:characterIndex effectiveRange:NULL];
  }
  if (font == nil) {
    font = [UIFont systemFontOfSize:16.0];
  }
  CGFloat width = MAX(CGRectGetWidth(lineFragment) - 2 * textContainer.lineFragmentPadding, 1);
  return CGRectMake(0, font.descender, width, font.ascender - font.descender);
}

- (nullable RCTUIImage *)imageForBounds:(CGRect)imageBounds
                          textContainer:(nullable NSTextContainer *)textContainer
                         characterIndex:(NSUInteger)charIndex
{
  static RCTUIImage *blank;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    blank = [ImageRendererForSize(CGSizeMake(1, 1))
        imageWithActions:^(__unused RCTUIGraphicsImageRendererContext *context){}];
  });
  return blank;
}

@end
