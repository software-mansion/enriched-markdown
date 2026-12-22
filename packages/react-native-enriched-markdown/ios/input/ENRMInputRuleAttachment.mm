#import "ENRMInputRuleAttachment.h"

@implementation ENRMInputRuleAttachment {
  RCTUIColor *_color;
  CGFloat _thickness;
  RCTUIImage *_image;
  CGSize _imageSize;
  CGColorRef _imageColor;
}

+ (instancetype)attachmentWithColor:(nullable RCTUIColor *)color thickness:(CGFloat)thickness
{
  ENRMInputRuleAttachment *attachment = [[self alloc] initWithData:nil ofType:nil];
  attachment->_color = color;
  attachment->_thickness = thickness;
  return attachment;
}

- (void)dealloc
{
  CGColorRelease(_imageColor);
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
  CGColorRef color = _color.CGColor;
  BOOL sameColor = color == _imageColor || CGColorEqualToColor(color, _imageColor);
  if (_image != nil && sameColor && CGSizeEqualToSize(_imageSize, imageBounds.size)) {
    return _image;
  }
  CGSize size = imageBounds.size;
  CGFloat thickness = color != NULL ? MIN(MAX(_thickness, 0), size.height) : 0;
  RCTUIColor *lineColor = _color;
  _image = [ImageRendererForSize(size) imageWithActions:^(RCTUIGraphicsImageRendererContext *_Nonnull rendererContext) {
    if (thickness <= 0) {
      return;
    }
    [lineColor setFill];
    CGContextFillRect(rendererContext.CGContext, CGRectMake(0, (size.height - thickness) / 2, size.width, thickness));
  }];
  _imageSize = size;
  CGColorRelease(_imageColor);
  _imageColor = CGColorRetain(color);
  return _image;
}

@end
