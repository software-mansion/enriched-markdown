#import "ENRMInputRuleDrawer.h"
#import "ENRMInputBlockType.h"

@implementation ENRMInputRuleDrawer

- (void)drawDecorationsForGlyphRange:(NSRange)glyphRange
                       layoutManager:(NSLayoutManager *)layoutManager
                             atPoint:(CGPoint)origin
{
  RCTUIColor *color = _style.thematicBreakColor;
  CGFloat thickness = _style.thematicBreakHeight;
  CGContextRef ctx = UIGraphicsGetCurrentContext();
  if (!ctx || color == nil || thickness <= 0) {
    return;
  }
  NSTextStorage *storage = layoutManager.textStorage;
  NSString *string = storage.string;
  CGFloat top = MAX(_style.thematicBreakMarginTop, 0);
  CGFloat bottom = MAX(_style.thematicBreakMarginBottom, 0);
  [layoutManager
      enumerateLineFragmentsForGlyphRange:glyphRange
                               usingBlock:^(CGRect rect, __unused CGRect usedRect, NSTextContainer *container,
                                            NSRange fragmentGlyphRange, __unused BOOL *stop) {
                                 NSUInteger charIndex =
                                     [layoutManager characterIndexForGlyphAtIndex:fragmentGlyphRange.location];
                                 if (charIndex >= string.length ||
                                     [string characterAtIndex:charIndex] != kENRMHorizontalRulePlaceholder) {
                                   return;
                                 }
                                 NSNumber *type = [storage attribute:ENRMBlockTypeAttributeName
                                                             atIndex:charIndex
                                                      effectiveRange:NULL];
                                 if (type == nil || type.integerValue != ENRMInputBlockTypeHorizontalRule) {
                                   return;
                                 }
                                 CGFloat padding = container.lineFragmentPadding;
                                 CGFloat height = MIN(thickness, MAX(rect.size.height - top - bottom, 0));
                                 CGFloat middle = rect.origin.y + top + (rect.size.height - top - bottom) / 2;
                                 CGContextSaveGState(ctx);
                                 [color setFill];
                                 CGContextFillRect(ctx, CGRectMake(origin.x + rect.origin.x + padding,
                                                                   origin.y + middle - height / 2,
                                                                   rect.size.width - 2 * padding, height));
                                 CGContextRestoreGState(ctx);
                               }];
}

- (void)drawEmptyEditorDecorationsWithInset:(__unused UIEdgeInsets)inset
                              layoutManager:(__unused NSLayoutManager *)layoutManager
{
}

@end
