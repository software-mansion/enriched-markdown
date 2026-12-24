#import "ENRMVisibleArea.h"

const CGFloat ENRMVisibleAreaMargin = 600;

#if !TARGET_OS_OSX
#import <objc/runtime.h>

static void *kENRMVisibleAreaContext = &kENRMVisibleAreaContext;
static const void *kENRMBoundsObserversKey = &kENRMBoundsObserversKey;
static const void *kENRMTransformObserversKey = &kENRMTransformObserversKey;

@interface ENRMVisibleArea ()
- (void)observedLayerDidChange;
@end

// The areas following one key path of one layer, under a single KVO registration. Many texts in one
// scroll view (a feed of short messages) each follow its layer: registering each of them with KVO
// would cost time growing with the observers already there, at every mount and unmount.
@interface ENRMLayerObservers : NSObject
@end

// Main thread only, as the views it follows: the table is not locked.
@implementation ENRMLayerObservers {
  NSString *_keyPath;
  // Not retained, and not weak: an area leaves in its dealloc (observeAncestorsOfView:nil), which a
  // weak table could no longer find it for.
  NSHashTable<ENRMVisibleArea *> *_areas;
}

+ (void)addArea:(ENRMVisibleArea *)area toLayer:(CALayer *)layer keyPath:(NSString *)keyPath key:(const void *)key
{
  NSCAssert(NSThread.isMainThread, @"ENRMVisibleArea follows views on the main thread");
  ENRMLayerObservers *observers = objc_getAssociatedObject(layer, key);
  if (observers == nil) {
    observers = [[ENRMLayerObservers alloc] init];
    observers->_keyPath = [keyPath copy];
    observers->_areas =
        [NSHashTable hashTableWithOptions:NSPointerFunctionsOpaqueMemory | NSPointerFunctionsOpaquePersonality];
    objc_setAssociatedObject(layer, key, observers, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [layer addObserver:observers forKeyPath:keyPath options:0 context:kENRMVisibleAreaContext];
  }
  [observers->_areas addObject:area];
}

+ (void)removeArea:(ENRMVisibleArea *)area fromLayer:(CALayer *)layer key:(const void *)key
{
  NSCAssert(NSThread.isMainThread, @"ENRMVisibleArea follows views on the main thread");
  ENRMLayerObservers *observers = objc_getAssociatedObject(layer, key);
  if (observers == nil) {
    return;
  }
  [observers->_areas removeObject:area];
  if (observers->_areas.count == 0) {
    [layer removeObserver:observers forKeyPath:observers->_keyPath context:kENRMVisibleAreaContext];
    objc_setAssociatedObject(layer, key, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  }
}

- (void)observeValueForKeyPath:(NSString *)keyPath
                      ofObject:(id)object
                        change:(NSDictionary<NSKeyValueChangeKey, id> *)change
                       context:(void *)context
{
  if (context != kENRMVisibleAreaContext) {
    [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
    return;
  }
  // Kept alive through the loop: the last area leaving during it drops this from its layer.
  ENRMLayerObservers *strongSelf = self;
  // A copy, retaining them: an area's change can make areas leave or join (a text leaving its window).
  // One that leaves during the loop still gets this change, and reads that it left.
  NSArray<ENRMVisibleArea *> *areas = strongSelf->_areas.allObjects;
  for (ENRMVisibleArea *area in areas) {
    [area observedLayerDidChange];
  }
}

@end
#endif

@implementation ENRMVisibleArea {
  __weak RCTUIView *_view;
  void (^_onChange)(void);
#if !TARGET_OS_OSX
  __weak UIWindow *_observedWindow;
  NSArray<UIScrollView *> *_scrollViews;
  // The views from this one up to the outermost scroll view: an animated transform moves it in them.
  NSArray<CALayer *> *_movingLayers;
#endif
}

- (instancetype)initWithView:(RCTUIView *)view onChange:(void (^)(void))onChange
{
  if (self = [super init]) {
    _view = view;
    _onChange = [onChange copy];
  }
  return self;
}

#if !TARGET_OS_OSX
- (void)dealloc
{
  [self observeAncestorsOfView:nil];
}

- (CGRect)visibleRect
{
  UIView *view = _view;
  UIWindow *window = view.window;
  if (window != _observedWindow) {
    _observedWindow = window;
    [self observeAncestorsOfView:window != nil ? view : nil];
  }
  if (window == nil) {
    return CGRectNull;
  }
  // Only the scroll views decide, and only vertically: a navigation transition or a sheet sliding in
  // moves the scroll views with the view, with nothing to say when it came into view.
  if (_scrollViews.count == 0) {
    return CGRectInfinite;
  }
  CGFloat top = -CGFLOAT_MAX;
  CGFloat bottom = CGFLOAT_MAX;
  for (UIScrollView *scrollView in _scrollViews) {
    CGRect shown = [scrollView convertRect:scrollView.bounds toView:view];
    top = MAX(top, CGRectGetMinY(shown));
    bottom = MIN(bottom, CGRectGetMaxY(shown));
  }
  if (bottom <= top) {
    return CGRectZero;
  }
  return CGRectMake(-CGFLOAT_MAX / 4, top, CGFLOAT_MAX / 2, bottom - top);
}

- (CGRect)visibleRectInView:(RCTUIView *)view
{
  CGRect visible = [self visibleRect];
  UIView *areaView = _view;
  if (CGRectIsNull(visible) || ![view isDescendantOfView:areaView]) {
    return CGRectNull;
  }
  if (view == areaView || CGRectIsInfinite(visible) || CGRectIsEmpty(visible)) {
    return visible;
  }
  // Vertically only, as visibleRect: the rect is too wide to convert.
  CGFloat top = [areaView convertPoint:CGPointMake(0, CGRectGetMinY(visible)) toView:view].y;
  CGFloat bottom = [areaView convertPoint:CGPointMake(0, CGRectGetMaxY(visible)) toView:view].y;
  return CGRectMake(-CGFLOAT_MAX / 4, top, CGFLOAT_MAX / 2, bottom - top);
}

// Scrolls and resizes of the scroll views (their layers' bounds), and transforms below the outermost
// one (Animated's native driver sets them with no layout): a transform above it moves the scroll
// views along.
- (void)observeAncestorsOfView:(nullable UIView *)view
{
  for (UIScrollView *scrollView in _scrollViews) {
    [ENRMLayerObservers removeArea:self fromLayer:scrollView.layer key:kENRMBoundsObserversKey];
  }
  for (CALayer *layer in _movingLayers) {
    [ENRMLayerObservers removeArea:self fromLayer:layer key:kENRMTransformObserversKey];
  }
  NSMutableArray<UIScrollView *> *scrollViews = [NSMutableArray array];
  NSMutableArray<CALayer *> *movingLayers = [NSMutableArray array];
  NSMutableArray<CALayer *> *belowScrollView = [NSMutableArray array];
  for (UIView *ancestor = view; ancestor != nil; ancestor = ancestor.superview) {
    if (ancestor != view && [ancestor isKindOfClass:[UIScrollView class]]) {
      [scrollViews addObject:(UIScrollView *)ancestor];
      [movingLayers addObjectsFromArray:belowScrollView];
      [belowScrollView removeAllObjects];
    }
    [belowScrollView addObject:ancestor.layer];
  }
  _scrollViews = scrollViews;
  _movingLayers = movingLayers;
  for (UIScrollView *scrollView in _scrollViews) {
    [ENRMLayerObservers addArea:self toLayer:scrollView.layer keyPath:@"bounds" key:kENRMBoundsObserversKey];
  }
  for (CALayer *layer in _movingLayers) {
    [ENRMLayerObservers addArea:self toLayer:layer keyPath:@"transform" key:kENRMTransformObserversKey];
  }
}

- (void)observedLayerDidChange
{
  _onChange();
}
#else
- (CGRect)visibleRect
{
  return CGRectNull;
}

- (CGRect)visibleRectInView:(RCTUIView *)view
{
  return CGRectNull;
}
#endif

@end
