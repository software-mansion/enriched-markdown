#import "ListRenderer.h"
#import "BlockquoteRenderer.h"
#import "MarkdownASTNode.h"
#import "ParagraphStyleUtils.h"
#import "RenderContext.h"
#import "RendererFactory.h"
#import "StyleConfig.h"

// Inserts the configured vertical gap between consecutive list items (including
// nested ones) by raising paragraphSpacing on the paragraph preceding each item
// start. The first item of a nested list gets MAX(itemSpacing, nestedSpacing).
static void applyListItemSpacing(NSMutableAttributedString *output, RenderContext *context, NSUInteger listStart,
                                 CGFloat itemSpacing, CGFloat nestedSpacing)
{
  if (itemSpacing <= 0 && nestedSpacing <= 0)
    return;

  NSMutableDictionary<NSNumber *, NSNumber *> *depthByStart = [NSMutableDictionary dictionary];
  NSArray<NSValue *> *ranges = context.listItemRanges;
  NSArray<NSNumber *> *depths = context.listItemDepths;
  for (NSUInteger i = 0; i < ranges.count; i++) {
    NSUInteger location = [ranges[i] rangeValue].location;
    if (location >= listStart && location < output.length) {
      NSNumber *depth = i < depths.count ? depths[i] : @1;
      NSNumber *existing = depthByStart[@(location)];
      // An item that starts with a nested list shares its start; keep the outer depth.
      if (existing == nil || existing.integerValue > depth.integerValue) {
        depthByStart[@(location)] = depth;
      }
    }
  }
  if (depthByStart.count < 2)
    return;

  NSArray<NSNumber *> *starts = [depthByStart.allKeys sortedArrayUsingSelector:@selector(compare:)];
  NSString *string = output.string;
  for (NSUInteger i = 1; i < starts.count; i++) {
    const NSUInteger itemStart = starts[i].unsignedIntegerValue;
    const BOOL opensNestedList = depthByStart[starts[i]].integerValue > depthByStart[starts[i - 1]].integerValue;
    const CGFloat spacing = opensNestedList ? MAX(itemSpacing, nestedSpacing) : itemSpacing;
    if (spacing <= 0)
      continue;
    NSRange prevParagraph = [string paragraphRangeForRange:NSMakeRange(itemStart - 1, 0)];
    [output enumerateAttribute:NSParagraphStyleAttributeName
                       inRange:prevParagraph
                       options:0
                    usingBlock:^(NSParagraphStyle *style, NSRange range, BOOL *innerStop) {
                      if (style.paragraphSpacing >= spacing)
                        return;
                      NSMutableParagraphStyle *updated =
                          style ? [style mutableCopy] : [[NSMutableParagraphStyle alloc] init];
                      updated.paragraphSpacing = spacing;
                      [output addAttribute:NSParagraphStyleAttributeName value:updated range:range];
                    }];
  }
}

@implementation ListRenderer {
  BOOL _isOrdered;
}

- (instancetype)initWithRendererFactory:(RendererFactory *)factory config:(StyleConfig *)config isOrdered:(BOOL)ordered
{
  if (self = [super initWithRendererFactory:factory config:config]) {
    _isOrdered = ordered;
  }
  return self;
}

- (id)takeContextSnapshot:(RenderContext *)context
{
  return [context snapshotScope];
}

- (void)renderNodeContent:(MarkdownASTNode *)node
                     into:(NSMutableAttributedString *)output
                  context:(RenderContext *)context
{
  if (!context)
    return;

  const NSInteger prevDepth = context.listDepth;
  const NSUInteger startLocation = output.length;

  if (prevDepth == 0) {
    // Apply top margin for root-level list
    applyBlockSpacingBefore(output, startLocation, _config.listStyleMarginTop);
  } else if (output.length > 0 && ![output.string hasSuffix:@"\n"]) {
    // Ensure nested lists start on a new line
    [output appendAttributedString:kNewlineAttributedString];
  }

  context.listDepth = prevDepth + 1;
  context.listType = _isOrdered ? ListTypeOrdered : ListTypeUnordered;
  NSInteger startNumber = 1;
  NSString *startAttr = node.attributes[@"start"];
  if (_isOrdered && startAttr != nil) {
    startNumber = MAX((NSInteger)0, (NSInteger)startAttr.integerValue);
  }
  // ListItemRenderer pre-increments, so the counter starts one below the
  // first rendered number.
  context.listItemNumber = startNumber - 1;
  const CGFloat defaultMarkerWidth = [_config effectiveListMarginLeftForNumber:99];
  if (prevDepth > 0) {
    context.ancestorMarkerOffset += context.listItemMarkerExtra;
  }
  context.listMarkerWidth = defaultMarkerWidth;
  if (_isOrdered) {
    NSInteger number = startNumber;
    for (MarkdownASTNode *item in node.children) {
      if (item.type != MarkdownNodeTypeListItem)
        continue;
      // Keep the existing gutter for one- and two-digit markers.
      if (number >= 100 && ![item.attributes[@"isTask"] isEqualToString:@"true"]) {
        context.listMarkerWidth = MAX(context.listMarkerWidth, [_config effectiveListMarginLeftForNumber:number]);
      }
      number++;
    }
  }
  context.listMarkerExtra = context.listMarkerWidth - defaultMarkerWidth;

  [context setBlockStyle:_isOrdered ? BlockTypeOrderedList : BlockTypeUnorderedList
                    font:_config.listStyleFont
                   color:_config.listStyleColor
            headingLevel:0];

  [_rendererFactory renderChildrenOfNode:node into:output context:context];

  if (prevDepth == 0) {
    applyListItemSpacing(output, context, startLocation, [_config listStyleItemSpacing],
                         [_config listStyleNestedListSpacing]);
    // Apply bottom margin for root-level list
    applyBlockSpacingAfter(output, _config.listStyleMarginBottom);
  }
}

@end
