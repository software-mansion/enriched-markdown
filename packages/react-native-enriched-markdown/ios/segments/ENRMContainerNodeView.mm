#import "ENRMContainerNodeView.h"
#import "ENRMBlockSlotSegmentView.h"
#import "ENRMBlockquoteContainerView.h"
#import "ENRMCodeBlockContainerView.h"
#import "ENRMFeatureFlags.h"
#import "ENRMListContainerView.h"
#import "EnrichedMarkdownInternalText.h"
#import "SegmentReconciler.h"
#import "TableContainerView.h"
#if ENRICHED_MARKDOWN_MATH
#import "ENRMMathContainerView.h"
#endif
#if ENRICHED_MARKDOWN_VIDEO
#import "ENRMVideoContainerView.h"
#endif

NSArray<RCTUIView *> *ENRMDescendantSegmentViews(NSArray<RCTUIView *> *segments)
{
  NSMutableArray *result = [NSMutableArray array];
  for (RCTUIView *view in segments) {
    [result addObject:view];
    if ([view isKindOfClass:[ENRMContainerNodeView class]])
      [result addObjectsFromArray:ENRMDescendantSegmentViews(((ENRMContainerNodeView *)view).segmentViews)];
  }
  return result;
}

@implementation ENRMContainerNodeView {
  NSMutableArray<RCTUIView *> *_segmentViews;
  NSMutableArray<NSNumber *> *_segmentSignatures;
}

- (instancetype)initWithFrame:(CGRect)frame
{
  if (self = [super initWithFrame:frame]) {
    _segmentViews = [NSMutableArray array];
    _segmentSignatures = [NSMutableArray array];
    _contentInsets = UIEdgeInsetsZero;
    _allowTrailingMargin = NO;
    self.backgroundColor = [RCTUIColor clearColor];
#if !TARGET_OS_OSX
    self.contentMode = UIViewContentModeRedraw;
#endif
  }
  return self;
}

- (NSArray<RCTUIView *> *)segmentViews
{
  return [_segmentViews copy];
}

#if !TARGET_OS_OSX
// Subviews are in attach order, which drifts from document order once the
// reconciler reuses views; _segmentViews is the document order.
- (NSArray *)accessibilityElements
{
  NSMutableArray *elements = [NSMutableArray arrayWithCapacity:_segmentViews.count];
  for (RCTUIView *segment in _segmentViews) {
    if ([segment isKindOfClass:[ENRMBlockSlotSegmentView class]]) {
      RCTUIView *mounted = ((ENRMBlockSlotSegmentView *)segment).mountedView;
      if (mounted) {
        [elements addObject:mounted];
      }
      continue;
    }
    [elements addObject:segment];
  }
  return elements;
}
#endif

#if TARGET_OS_OSX
- (BOOL)isFlipped
{
  return YES;
}
#endif

- (void)applySegments:(NSArray<ENRMRenderedSegment *> *)renderedSegments reset:(BOOL)reset
{
  ENRMSegmentViewRegistry *registry = _segmentViewRegistry;
  ENRMSegmentReconciliationResult *result = [ENRMSegmentReconciler reconcileCurrentViews:_segmentViews
      currentSignatures:_segmentSignatures
      renderedSegments:renderedSegments
      reset:reset
      createView:^RCTUIView *(ENRMRenderedSegment *segment) { return [registry createViewForSegment:segment]; }
      updateView:^(RCTUIView *view, ENRMRenderedSegment *segment) { [registry updateView:view withSegment:segment]; }
      attachView:^(RCTUIView *view) { [self addSubview:view]; }
      removeView:^(RCTUIView *view) { [view removeFromSuperview]; }
      matchesKind:^BOOL(RCTUIView *view, ENRMRenderedSegment *segment) {
        return [registry view:view matchesSegment:segment];
      }];

  _segmentViews = result.views;
  _segmentSignatures = result.signatures;

#if !TARGET_OS_OSX
  [self setNeedsLayout];
#else
  self.needsLayout = YES;
#endif
}

- (CGFloat)marginTopForView:(RCTUIView *)view
{
  if ([view isKindOfClass:[ENRMListContainerView class]])
    return ((ENRMListContainerView *)view).rootList ? _config.listStyleMarginTop : 0;
  if ([view isKindOfClass:[TableContainerView class]]) {
    return _config.tableMarginTop;
  }
  if ([view isKindOfClass:[ENRMBlockSlotSegmentView class]]) {
    return ENRMBlockSlotMarginTop(((ENRMBlockSlotSegmentView *)view).kind, _config);
  }
  if ([view isKindOfClass:[ENRMCodeBlockContainerView class]]) {
    return _config.codeBlockMarginTop;
  }
  if ([view isKindOfClass:[ENRMBlockquoteContainerView class]]) {
    // A quote laid out inside another quote is nested and carries no margin; the
    // outermost quote's margin is applied by the root host instead.
    return ((ENRMBlockquoteContainerView *)view).nested ? 0 : _config.blockquoteMarginTop;
  }
#if ENRICHED_MARKDOWN_MATH
  if ([view isKindOfClass:[ENRMMathContainerView class]]) {
    return _config.mathMarginTop;
  }
#endif
#if ENRICHED_MARKDOWN_VIDEO
  if ([view isKindOfClass:[ENRMVideoContainerView class]]) {
    return _config.videoMarginTop;
  }
#endif
  return 0;
}

- (CGFloat)marginBottomForView:(RCTUIView *)view
{
  if ([view isKindOfClass:[ENRMListContainerView class]])
    return ((ENRMListContainerView *)view).rootList ? _config.listStyleMarginBottom : 0;
  if ([view isKindOfClass:[TableContainerView class]]) {
    return _config.tableMarginBottom;
  }
  if ([view isKindOfClass:[ENRMBlockSlotSegmentView class]]) {
    return ENRMBlockSlotMarginBottom(((ENRMBlockSlotSegmentView *)view).kind, _config);
  }
  if ([view isKindOfClass:[ENRMCodeBlockContainerView class]]) {
    return _config.codeBlockMarginBottom;
  }
  if ([view isKindOfClass:[ENRMBlockquoteContainerView class]]) {
    return ((ENRMBlockquoteContainerView *)view).nested ? 0 : _config.blockquoteMarginBottom;
  }
#if ENRICHED_MARKDOWN_MATH
  if ([view isKindOfClass:[ENRMMathContainerView class]]) {
    return _config.mathMarginBottom;
  }
#endif
#if ENRICHED_MARKDOWN_VIDEO
  if ([view isKindOfClass:[ENRMVideoContainerView class]]) {
    return _config.videoMarginBottom;
  }
#endif
  return 0;
}

- (CGFloat)heightForView:(RCTUIView *)view atWidth:(CGFloat)width shouldAddBottomMargin:(BOOL)shouldAddBottomMargin
{
  if ([view isKindOfClass:[EnrichedMarkdownInternalText class]]) {
    EnrichedMarkdownInternalText *textView = (EnrichedMarkdownInternalText *)view;
    textView.allowTrailingMargin = shouldAddBottomMargin;
    return [textView measureSize:width].height;
  }
  if ([view isKindOfClass:[ENRMListContainerView class]])
    return [(ENRMListContainerView *)view measureHeight:width];
  if ([view isKindOfClass:[TableContainerView class]]) {
    return [(TableContainerView *)view measureHeight:width];
  }
  if ([view isKindOfClass:[ENRMCodeBlockContainerView class]]) {
    return [(ENRMCodeBlockContainerView *)view measureHeight:width];
  }
  if ([view isKindOfClass:[ENRMBlockquoteContainerView class]]) {
    return [(ENRMBlockquoteContainerView *)view measureHeight:width];
  }
  if ([view isKindOfClass:[ENRMBlockSlotSegmentView class]]) {
    return [(ENRMBlockSlotSegmentView *)view measureHeight:width];
  }
#if ENRICHED_MARKDOWN_MATH
  if ([view isKindOfClass:[ENRMMathContainerView class]]) {
    return [(ENRMMathContainerView *)view measureHeight:width];
  }
#endif
#if ENRICHED_MARKDOWN_VIDEO
  if ([view isKindOfClass:[ENRMVideoContainerView class]]) {
    return [(ENRMVideoContainerView *)view measureHeight:width];
  }
#endif
  return 0;
}

- (CGFloat)preparedContentWidth
{
  CGFloat outerWidth = self.bounds.size.width > 0 ? self.bounds.size.width : _preparedOuterWidth;
  if (outerWidth <= 0) {
    return 0;
  }
  return MAX(outerWidth - _contentInsets.left - _contentInsets.right, 0);
}

// Mirrors the root's computeSegmentLayoutForWidth: (text via measureSize:,
// block kinds via measureHeight: plus their config margins), but confined to the
// inner content rect defined by contentInsets so a subclass can pad its children.
- (CGSize)layoutChildrenForOuterWidth:(CGFloat)outerWidth applyFrames:(BOOL)applyFrames
{
  CGFloat contentWidth = MAX(outerWidth - _contentInsets.left - _contentInsets.right, 0);
  if (_segmentViews.count == 0 || contentWidth <= 0) {
    return CGSizeMake(0, _contentInsets.top + _contentInsets.bottom);
  }

  CGFloat yOffset = _contentInsets.top;
  const NSUInteger lastIndex = _segmentViews.count - 1;

  for (NSUInteger i = 0; i < _segmentViews.count; i++) {
    RCTUIView *view = _segmentViews[i];
    const BOOL isLast = (i == lastIndex);
    const BOOL shouldAddBottomMargin = (!isLast || _allowTrailingMargin);

    yOffset += [self marginTopForView:view];
    CGFloat height = [self heightForView:view atWidth:contentWidth shouldAddBottomMargin:shouldAddBottomMargin];

    if (applyFrames) {
      view.frame = CGRectMake(_contentInsets.left, yOffset, contentWidth, height);
    }

    yOffset += height;
    if (shouldAddBottomMargin) {
      yOffset += [self marginBottomForView:view];
    }
  }

  yOffset += _contentInsets.bottom;
  return CGSizeMake(outerWidth, yOffset);
}

- (void)frameChildren
{
  [self layoutChildrenForOuterWidth:self.bounds.size.width applyFrames:YES];
  for (RCTUIView *view in _segmentViews) {
    if ([view isKindOfClass:[ENRMContainerNodeView class]]) {
      [(ENRMContainerNodeView *)view frameChildren];
    }
  }
}

- (CGFloat)computeContentHeightForWidth:(CGFloat)contentWidth
{
  return [self layoutChildrenForOuterWidth:contentWidth + _contentInsets.left + _contentInsets.right applyFrames:NO]
      .height;
}

#if !TARGET_OS_OSX
- (void)layoutSubviews
{
  [super layoutSubviews];
  [self layoutChildrenForOuterWidth:self.bounds.size.width applyFrames:YES];
}
#else
- (void)layout
{
  [super layout];
  [self layoutChildrenForOuterWidth:self.bounds.size.width applyFrames:YES];
}
#endif

@end
