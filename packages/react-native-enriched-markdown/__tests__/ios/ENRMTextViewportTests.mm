#import "../../ios/parser/ENRMMarkdownParser.h"
#import "../../ios/segments/ENRMBlockquoteContainerView.h"
#import "../../ios/styles/StyleConfig.h"
#import "../../ios/utils/ENRMCapture.h"
#import "../../ios/utils/ENRMSpoilerOverlayView.h"
#import "../../ios/utils/ENRMSpoilerTapUtils.h"
#import "../../ios/utils/ENRMTextRenderer.h"
#import "../../ios/utils/ENRMVisibleArea.h"
#import "../../ios/views/ENRMMarkdownTextView.h"
#import "../../ios/views/EnrichedMarkdownInternalText.h"
#import <XCTest/XCTest.h>

static const CGFloat kWidth = 390;
static const CGFloat kWindowHeight = 844;

static NSMutableAttributedString *ENRMRenderMarkdown(NSString *markdown, StyleConfig *config)
{
  MarkdownASTNode *ast = [[[ENRMMarkdownParser alloc] init] parseMarkdown:markdown
                                                                    flags:[ENRMMd4cFlags defaultFlags]
                                                                    isGFM:YES];
  return ENRMRenderASTNodes(ast.children, config, NO, YES, 0, NSLineBreakStrategyStandard, 0).attributedText;
}

static void ENRMCollectTiles(UIView *view, NSMutableArray<UIView *> *tiles)
{
  for (UIView *subview in view.subviews) {
    // By name: the test bundle compiles its own copy of the library's classes.
    if ([NSStringFromClass([subview class]) isEqualToString:@"ENRMTextTileView"]) {
      [tiles addObject:subview];
    } else {
      ENRMCollectTiles(subview, tiles);
    }
  }
}

/// The tiles a text view draws its text with (ENRMMarkdownTextView), top to bottom.
static NSArray<UIView *> *ENRMTiles(UITextView *textView)
{
  NSMutableArray<UIView *> *tiles = [NSMutableArray array];
  ENRMCollectTiles(textView, tiles);
  [tiles sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
    return [a convertPoint:CGPointZero toView:textView].y < [b convertPoint:CGPointZero toView:textView].y
               ? NSOrderedAscending
               : NSOrderedDescending;
  }];
  return tiles;
}

static UIView *ENRMSubviewOfClass(UIView *view, NSString *className)
{
  for (UIView *subview in view.subviews) {
    if ([subview isKindOfClass:NSClassFromString(className)]) {
      return subview;
    }
  }
  return nil;
}

/// The part of the text the tiles draw (the text view's space); CGRectNull when none does.
static CGRect ENRMDrawnRect(UITextView *textView)
{
  CGRect drawn = CGRectNull;
  for (UIView *tile in ENRMTiles(textView)) {
    drawn = CGRectUnion(drawn, [tile convertRect:tile.bounds toView:textView]);
  }
  return drawn;
}

static NSString *ENRMParagraphs(NSUInteger count)
{
  NSMutableArray<NSString *> *paragraphs = [NSMutableArray array];
  for (NSUInteger i = 0; i < count; i++) {
    [paragraphs addObject:[NSString stringWithFormat:@"## Section %lu\n\nParagraph %lu runs over a few lines of the "
                                                     @"view so that the document gets long, as a long answer does.",
                                                     (unsigned long)i, (unsigned long)i]];
  }
  return [paragraphs componentsJoinedByString:@"\n\n"];
}

@interface ENRMTextViewportTests : XCTestCase
@end

@implementation ENRMTextViewportTests {
  StyleConfig *_config;
  UIWindow *_window;
  UIScrollView *_scrollView;
}

- (void)setUp
{
  _config = [[StyleConfig alloc] init];
  _window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, kWidth, kWindowHeight)];
  _window.hidden = NO;
  _scrollView = [[UIScrollView alloc] initWithFrame:_window.bounds];
  [_window addSubview:_scrollView];
}

- (void)tearDown
{
  _window.hidden = YES;
  _window = nil;
}

/// A text segment with `markdown`, sized to its text; in the scroll view when `onScreen`.
- (EnrichedMarkdownInternalText *)segmentWithMarkdown:(NSString *)markdown onScreen:(BOOL)onScreen
{
  EnrichedMarkdownInternalText *segment = [[EnrichedMarkdownInternalText alloc] initWithConfig:_config];
  [segment applyAttributedText:ENRMRenderMarkdown(markdown, _config) context:nil];
  CGFloat height = [segment measureHeight:kWidth];
  segment.frame = CGRectMake(0, 0, kWidth, height);
  if (onScreen) {
    _scrollView.contentSize = CGSizeMake(kWidth, height);
    [_scrollView addSubview:segment];
  }
  [segment layoutIfNeeded];
  return segment;
}

- (void)testALongTextDrawsOnlyThePartOnScreen
{
  EnrichedMarkdownInternalText *segment = [self segmentWithMarkdown:ENRMParagraphs(200) onScreen:YES];
  CGFloat height = segment.bounds.size.height;
  XCTAssertGreaterThan(height, kWindowHeight * 4);

  // The text view keeps its whole frame, for UIKit's selection, menus and hit testing.
  UITextView *textView = segment.textView;
  XCTAssertTrue(CGRectEqualToRect(textView.frame, segment.bounds));
  CGRect drawn = ENRMDrawnRect(textView);
  XCTAssertEqual(CGRectGetMinY(drawn), 0);
  XCTAssertGreaterThanOrEqual(CGRectGetMaxY(drawn), kWindowHeight);
  XCTAssertLessThan(CGRectGetMaxY(drawn), kWindowHeight * 2.5);
  // UIKit's own canvas, a bitmap of the whole frame, has nothing to draw; the container view around
  // it keeps the whole frame, for UIKit's touch mapping and menu placement.
  UIView *container = ENRMSubviewOfClass(textView, @"_UITextContainerView");
  XCTAssertEqual(container.frame.size.height, height);
  XCTAssertEqual(ENRMSubviewOfClass(container, @"_UITextViewCanvasView").frame.size.height, 0);
}

- (void)testScrollingMovesTheDrawnPart
{
  EnrichedMarkdownInternalText *segment = [self segmentWithMarkdown:ENRMParagraphs(200) onScreen:YES];
  CGFloat offset = round(segment.bounds.size.height / 2);
  _scrollView.contentOffset = CGPointMake(0, offset);

  CGRect drawn = ENRMDrawnRect(segment.textView);
  XCTAssertLessThanOrEqual(CGRectGetMinY(drawn), offset);
  XCTAssertGreaterThanOrEqual(CGRectGetMaxY(drawn), offset + kWindowHeight);
  XCTAssertLessThan(drawn.size.height, kWindowHeight * 3.5);
  XCTAssertTrue(CGRectEqualToRect(segment.textView.frame, segment.bounds));
}

// A scroll view growing with no scroll (a keyboard going away) shows more of the text.
- (void)testAScrollViewGrowingDrawsMore
{
  EnrichedMarkdownInternalText *segment = [self segmentWithMarkdown:ENRMParagraphs(200) onScreen:YES];
  XCTAssertLessThan(CGRectGetMaxY(ENRMDrawnRect(segment.textView)), kWindowHeight * 2.5);
  _scrollView.frame = CGRectMake(0, 0, kWidth, kWindowHeight * 3);
  XCTAssertGreaterThanOrEqual(CGRectGetMaxY(ENRMDrawnRect(segment.textView)), kWindowHeight * 3);
}

// While a text is in a window its visible area holds the scroll views above it, which hold the text:
// leaving the window lets them go.
- (void)testLeavingTheWindowReleasesTheScrollViews
{
  __weak UIScrollView *weakScrollView;
  @autoreleasepool {
    UIScrollView *scrollView = [[UIScrollView alloc] initWithFrame:_window.bounds];
    [_window addSubview:scrollView];
    EnrichedMarkdownInternalText *segment = [self segmentWithMarkdown:ENRMParagraphs(20) onScreen:NO];
    [scrollView addSubview:segment];
    [segment layoutIfNeeded];
    XCTAssertGreaterThan(ENRMTiles(segment.textView).count, 0u);
    weakScrollView = scrollView;
    [scrollView removeFromSuperview];
  }
  XCTAssertNil(weakScrollView);
}

// Texts in one scroll view share one observation of it: each follows the scroll, and one leaving the
// window leaves the others following.
- (void)testTextsInOneScrollViewEachFollowItsScroll
{
  void *observedBefore = _scrollView.layer.observationInfo;
  EnrichedMarkdownInternalText *top = [self segmentWithMarkdown:ENRMParagraphs(200) onScreen:NO];
  EnrichedMarkdownInternalText *below = [self segmentWithMarkdown:ENRMParagraphs(200) onScreen:NO];
  CGFloat height = top.bounds.size.height;
  below.frame = CGRectOffset(below.frame, 0, height);
  _scrollView.contentSize = CGSizeMake(kWidth, height * 2);
  [_scrollView addSubview:top];
  [top layoutIfNeeded];
  // The second text joins the first one's observation of the scroll view rather than adding its own.
  void *observedByOne = _scrollView.layer.observationInfo;
  XCTAssertTrue(observedByOne != observedBefore);
  [_scrollView addSubview:below];
  [below layoutIfNeeded];
  XCTAssertTrue(_scrollView.layer.observationInfo == observedByOne);
  XCTAssertFalse(CGRectIsEmpty(ENRMDrawnRect(top.textView)));
  XCTAssertTrue(CGRectIsEmpty(ENRMDrawnRect(below.textView)));

  // Into the middle of the lower text: it draws there, and the upper one draws nothing.
  CGFloat middle = round(height / 2);
  _scrollView.contentOffset = CGPointMake(0, height + middle);
  CGRect drawn = ENRMDrawnRect(below.textView);
  XCTAssertLessThanOrEqual(CGRectGetMinY(drawn), middle);
  XCTAssertGreaterThanOrEqual(CGRectGetMaxY(drawn), middle + kWindowHeight);
  XCTAssertTrue(CGRectIsEmpty(ENRMDrawnRect(top.textView)));

  // The upper text leaves: the lower one still follows the scroll.
  [top removeFromSuperview];
  _scrollView.contentOffset = CGPointMake(0, height);
  XCTAssertEqual(CGRectGetMinY(ENRMDrawnRect(below.textView)), 0);

  // The last one leaves: nothing observes the scroll view any more.
  [below removeFromSuperview];
  XCTAssertTrue(_scrollView.layer.observationInfo == observedBefore);
}

// A text going away (deallocated, not only out of the window) leaves the others following.
- (void)testATextDeallocatedLeavesTheOthersFollowingTheScroll
{
  EnrichedMarkdownInternalText *below = [self segmentWithMarkdown:ENRMParagraphs(200) onScreen:NO];
  CGFloat height = below.bounds.size.height;
  __weak EnrichedMarkdownInternalText *weakTop;
  @autoreleasepool {
    EnrichedMarkdownInternalText *top = [self segmentWithMarkdown:ENRMParagraphs(200) onScreen:NO];
    weakTop = top;
    below.frame = CGRectOffset(below.frame, 0, height);
    _scrollView.contentSize = CGSizeMake(kWidth, height * 2);
    [_scrollView addSubview:top];
    [_scrollView addSubview:below];
    [top layoutIfNeeded];
    [below layoutIfNeeded];
    [top removeFromSuperview];
  }
  XCTAssertNil(weakTop);

  CGFloat middle = round(height / 2);
  _scrollView.contentOffset = CGPointMake(0, height + middle);
  CGRect drawn = ENRMDrawnRect(below.textView);
  XCTAssertLessThanOrEqual(CGRectGetMinY(drawn), middle);
  XCTAssertGreaterThanOrEqual(CGRectGetMaxY(drawn), middle + kWindowHeight);
}

// An area released while its view stays in the scroll view leaves the shared observation in its
// dealloc: the others still get the scroll, and releasing the last one stops observing it.
- (void)testAnAreaReleasedWhileItsViewIsMountedLeavesTheSharedObservation
{
  void *observedBefore = _scrollView.layer.observationInfo;
  UIView *firstView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kWidth, 100)];
  UIView *secondView = [[UIView alloc] initWithFrame:CGRectMake(0, 200, kWidth, 100)];
  _scrollView.contentSize = CGSizeMake(kWidth, kWindowHeight * 3);
  [_scrollView addSubview:firstView];
  [_scrollView addSubview:secondView];

  __block NSInteger firstChanges = 0;
  __block NSInteger secondChanges = 0;
  ENRMVisibleArea *second = [[ENRMVisibleArea alloc] initWithView:secondView onChange:^{ secondChanges++; }];
  __weak ENRMVisibleArea *weakFirst;
  @autoreleasepool {
    ENRMVisibleArea *first = [[ENRMVisibleArea alloc] initWithView:firstView onChange:^{ firstChanges++; }];
    weakFirst = first;
    // Reading the rect starts observing, the view being in a window.
    XCTAssertFalse(CGRectIsNull([first visibleRect]));
    XCTAssertFalse(CGRectIsNull([second visibleRect]));
    _scrollView.contentOffset = CGPointMake(0, 10);
    XCTAssertEqual(firstChanges, 1);
    XCTAssertEqual(secondChanges, 1);
  }
  XCTAssertNil(weakFirst);
  XCTAssertNotNil(firstView.superview);

  // A dangling entry for the released area would be messaged here.
  _scrollView.contentOffset = CGPointMake(0, 20);
  XCTAssertEqual(firstChanges, 1);
  XCTAssertEqual(secondChanges, 2);

  second = nil;
  XCTAssertTrue(_scrollView.layer.observationInfo == observedBefore);
}

// In a scroll view inside another, a text follows both of them.
- (void)testATextInNestedScrollViewsFollowsBoth
{
  UIScrollView *inner = [[UIScrollView alloc] initWithFrame:_scrollView.bounds];
  [_scrollView addSubview:inner];
  EnrichedMarkdownInternalText *segment = [self segmentWithMarkdown:ENRMParagraphs(200) onScreen:NO];
  EnrichedMarkdownInternalText *other = [self segmentWithMarkdown:ENRMParagraphs(20) onScreen:NO];
  CGFloat height = segment.bounds.size.height;
  inner.contentSize = segment.bounds.size;
  [inner addSubview:segment];
  [inner addSubview:other];
  [segment layoutIfNeeded];
  [other layoutIfNeeded];

  CGFloat offset = round(height / 3);
  inner.contentOffset = CGPointMake(0, offset);
  XCTAssertLessThanOrEqual(CGRectGetMinY(ENRMDrawnRect(segment.textView)), offset);
  XCTAssertGreaterThanOrEqual(CGRectGetMaxY(ENRMDrawnRect(segment.textView)), offset + kWindowHeight);

  // The outer one moves the inner one half off the top: less of the text above shows, and the drawn
  // part starts further down.
  CGFloat drawnTop = CGRectGetMinY(ENRMDrawnRect(segment.textView));
  _scrollView.contentSize = CGSizeMake(kWidth, kWindowHeight * 4);
  _scrollView.contentOffset = CGPointMake(0, kWindowHeight / 2);
  XCTAssertGreaterThan(CGRectGetMinY(ENRMDrawnRect(segment.textView)), drawnTop);
  XCTAssertGreaterThanOrEqual(CGRectGetMaxY(ENRMDrawnRect(segment.textView)), offset + kWindowHeight);
}

// Texts under one view that Animated's native driver moves each follow its transform.
- (void)testTextsUnderOneMovingViewEachFollowItsTransform
{
  UIView *moving = [[UIView alloc] initWithFrame:_scrollView.bounds];
  [_scrollView addSubview:moving];
  EnrichedMarkdownInternalText *first = [self segmentWithMarkdown:ENRMParagraphs(200) onScreen:NO];
  EnrichedMarkdownInternalText *second = [self segmentWithMarkdown:ENRMParagraphs(200) onScreen:NO];
  // A gap wider than the margin drawn beyond the screen between them.
  CGFloat secondTop = first.bounds.size.height + ENRMVisibleAreaMargin * 3;
  second.frame = CGRectOffset(second.frame, 0, secondTop);
  _scrollView.contentSize = CGSizeMake(kWidth, secondTop + second.bounds.size.height);
  [moving addSubview:first];
  [moving addSubview:second];
  [first layoutIfNeeded];
  [second layoutIfNeeded];
  XCTAssertTrue(CGRectIsEmpty(ENRMDrawnRect(second.textView)));

  moving.layer.transform = CATransform3DMakeTranslation(0, -secondTop, 0);
  XCTAssertTrue(CGRectIsEmpty(ENRMDrawnRect(first.textView)));
  XCTAssertEqual(CGRectGetMinY(ENRMDrawnRect(second.textView)), 0);
}

// Animated's native driver moves a view by its transform, with no scroll and no layout.
- (void)testAnAncestorsTransformMovesTheDrawnPart
{
  UIView *moving = [[UIView alloc] initWithFrame:_scrollView.bounds];
  [_scrollView addSubview:moving];
  EnrichedMarkdownInternalText *segment = [self segmentWithMarkdown:ENRMParagraphs(200) onScreen:NO];
  _scrollView.contentSize = segment.bounds.size;
  [moving addSubview:segment];
  [segment layoutIfNeeded];
  CGFloat offset = round(segment.bounds.size.height / 2);
  moving.layer.transform = CATransform3DMakeTranslation(0, -offset, 0);

  CGRect drawn = ENRMDrawnRect(segment.textView);
  XCTAssertLessThanOrEqual(CGRectGetMinY(drawn), offset);
  XCTAssertGreaterThanOrEqual(CGRectGetMaxY(drawn), offset + kWindowHeight);
  XCTAssertLessThan(drawn.size.height, kWindowHeight * 3.5);
}

// A line clamp or truncation mode change lays the text out again with no edit (the layout manager
// invalidates its display).
- (void)testALineClampChangeRedrawsTheTiles
{
  EnrichedMarkdownInternalText *segment = [self segmentWithMarkdown:ENRMParagraphs(200) onScreen:YES];
  NSArray<UIView *> *tiles = ENRMTiles(segment.textView);
  XCTAssertGreaterThan(tiles.count, 0u);
  for (UIView *tile in tiles) {
    [tile.layer displayIfNeeded];
  }
  segment.textView.textContainer.maximumNumberOfLines = 2;
  segment.textView.textContainer.lineBreakMode = NSLineBreakByTruncatingMiddle;
  [segment.textView layoutIfNeeded];
  for (UIView *tile in tiles) {
    XCTAssertTrue(tile.layer.needsDisplay);
  }
}

// Dark mode: the tiles draw again, as UIKit's canvas would.
- (void)testAnAppearanceChangeRedrawsTheTiles
{
  EnrichedMarkdownInternalText *segment = [self segmentWithMarkdown:ENRMParagraphs(200) onScreen:YES];
  NSArray<UIView *> *tiles = ENRMTiles(segment.textView);
  XCTAssertGreaterThan(tiles.count, 0u);
  for (UIView *tile in tiles) {
    [tile.layer displayIfNeeded];
    XCTAssertFalse(tile.layer.needsDisplay);
  }
  _window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
  [_window layoutIfNeeded];
  for (UIView *tile in tiles) {
    XCTAssertTrue(tile.layer.needsDisplay);
  }
}

// A streaming effect redraws the tiles holding the text's end, not the ones above.
- (void)testAStreamingEffectRedrawsTheTileHoldingTheEnd
{
  EnrichedMarkdownInternalText *segment = [self segmentWithMarkdown:ENRMParagraphs(200) onScreen:YES];
  _scrollView.contentOffset = CGPointMake(0, segment.bounds.size.height - kWindowHeight);
  [segment layoutIfNeeded];
  NSArray<UIView *> *tiles = [ENRMTiles(segment.textView) sortedArrayUsingComparator:^(UIView *a, UIView *b) {
    return [@([a convertRect:a.bounds toView:nil].origin.y) compare:@([b convertRect:b.bounds toView:nil].origin.y)];
  }];
  XCTAssertGreaterThan(tiles.count, 1u);
  for (UIView *tile in tiles) {
    [tile.layer displayIfNeeded];
  }
  ENRMMarkdownTextView *textView = (ENRMMarkdownTextView *)segment.textView;
  NSUInteger length = textView.textStorage.length;
  [textView.streamingEffects configureType:ENRMStreamingEffectGradient
                                  duration:0.2
                                    length:20
                                startColor:nil
                                  endColor:nil];
  [textView.streamingEffects noteArrivalIn:textView.textStorage.string
                                      from:length - 40
                                        to:length
                                        at:CACurrentMediaTime()];
  [textView streamingEffectsChanged];
  [textView layoutIfNeeded];
  XCTAssertTrue(tiles.lastObject.layer.needsDisplay);
  XCTAssertFalse(tiles.firstObject.layer.needsDisplay);
}

static CGFloat ENRMStrongestAlpha(UIView *view)
{
  size_t width = view.bounds.size.width;
  size_t height = ceil(view.bounds.size.height);
  NSMutableData *pixels = [NSMutableData dataWithLength:width * height * 4];
  CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
  CGContextRef context = CGBitmapContextCreate(pixels.mutableBytes, width, height, 8, width * 4, colorSpace,
                                               kCGImageAlphaPremultipliedLast);
  [view.layer renderInContext:context];
  CGContextRelease(context);
  CGColorSpaceRelease(colorSpace);
  const uint8_t *bytes = (const uint8_t *)pixels.bytes;
  uint8_t strongest = 0;
  for (size_t i = 3; i < pixels.length; i += 4) {
    strongest = MAX(strongest, bytes[i]);
  }
  return strongest / 255.0;
}

- (void)testAStreamingEffectFadesAnAttachment
{
  [_config setThematicBreakColor:UIColor.redColor];
  [_config setThematicBreakHeight:8];
  EnrichedMarkdownInternalText *segment = [self segmentWithMarkdown:@"---" onScreen:YES];
  ENRMMarkdownTextView *textView = (ENRMMarkdownTextView *)segment.textView;
  XCTAssertEqualWithAccuracy(ENRMStrongestAlpha(textView), 1, 0.01);

  const CFTimeInterval duration = 1000;
  [textView.streamingEffects configureType:ENRMStreamingEffectFade
                                  duration:duration
                                    length:20
                                startColor:nil
                                  endColor:nil];
  [textView.streamingEffects noteArrivalIn:textView.textStorage.string
                                      from:0
                                        to:textView.textStorage.length
                                        at:CACurrentMediaTime() - duration * (1 - sqrt(0.5))];
  XCTAssertEqualWithAccuracy(ENRMStrongestAlpha(textView), 0.5, 0.02);
}

- (void)testAGradientKeepsTheMarkerOfAnItemStartingWithAnAttachment
{
  [_config setListStyleBulletColor:UIColor.redColor];
  [_config setListStyleBulletSize:12];
  [_config setListStyleMarginLeft:24];
  [_config setImageHeight:40];
  [_config setInlineImageSize:40];
  EnrichedMarkdownInternalText *segment = [self segmentWithMarkdown:@"- ![a](http://localhost/a.png)" onScreen:YES];
  ENRMMarkdownTextView *textView = (ENRMMarkdownTextView *)segment.textView;
  XCTAssertEqualWithAccuracy(ENRMStrongestAlpha(textView), 1, 0.01);
  [textView.streamingEffects configureType:ENRMStreamingEffectGradient
                                  duration:0.2
                                    length:20
                                startColor:nil
                                  endColor:nil];
  [textView.streamingEffects noteArrivalIn:textView.textStorage.string
                                      from:0
                                        to:textView.textStorage.length
                                        at:CACurrentMediaTime() - 10];
  XCTAssertEqualWithAccuracy(ENRMStrongestAlpha(textView), 1, 0.01);
}

- (void)testMeasurementAndAccessibilityCoverTheWholeText
{
  NSString *markdown = ENRMParagraphs(200);
  EnrichedMarkdownInternalText *sliced = [self segmentWithMarkdown:markdown onScreen:YES];
  EnrichedMarkdownInternalText *whole = [self segmentWithMarkdown:markdown onScreen:NO];
  XCTAssertLessThan(ENRMDrawnRect(sliced.textView).size.height, sliced.bounds.size.height);

  XCTAssertTrue(CGSizeEqualToSize([sliced measureSize:kWidth], [whole measureSize:kWidth]));

  NSArray *slicedElements = sliced.accessibilityElements;
  NSArray *wholeElements = whole.accessibilityElements;
  XCTAssertEqual(slicedElements.count, wholeElements.count);
  XCTAssertGreaterThan(slicedElements.count, 200u);
  for (NSUInteger i = 0; i < slicedElements.count; i++) {
    CGRect slicedFrame = [slicedElements[i] accessibilityFrameInContainerSpace];
    CGRect wholeFrame = [wholeElements[i] accessibilityFrameInContainerSpace];
    XCTAssertTrue(CGRectEqualToRect(slicedFrame, wholeFrame), @"element %lu: %@ vs %@", (unsigned long)i,
                  NSStringFromCGRect(slicedFrame), NSStringFromCGRect(wholeFrame));
  }
}

// Measuring at the width shown keeps the container, and with it the layout.
- (void)testMeasuringKeepsTheTextViewsLayout
{
  EnrichedMarkdownInternalText *segment = [self segmentWithMarkdown:ENRMParagraphs(200) onScreen:YES];
  CGSize containerSize = segment.textView.textContainer.size;
  [segment measureSize:kWidth];
  XCTAssertTrue(CGSizeEqualToSize(segment.textView.textContainer.size, containerSize));
}

- (void)testATextInsideTheDrawnAreaIsDrawnWhole
{
  EnrichedMarkdownInternalText *segment = [self segmentWithMarkdown:ENRMParagraphs(4) onScreen:YES];
  XCTAssertLessThan(segment.bounds.size.height, kWindowHeight);
  XCTAssertTrue(CGRectEqualToRect(ENRMDrawnRect(segment.textView), segment.bounds));
}

// Off screen, a text draws nothing; back on screen, the part shown.
- (void)testALongTextScrolledAwayDrawsNothing
{
  EnrichedMarkdownInternalText *segment = [self segmentWithMarkdown:ENRMParagraphs(200) onScreen:YES];
  CGFloat height = segment.bounds.size.height;
  _scrollView.contentSize = CGSizeMake(kWidth, height + kWindowHeight * 3);
  _scrollView.contentOffset = CGPointMake(0, height + kWindowHeight * 2);
  XCTAssertEqual(ENRMTiles(segment.textView).count, 0u);

  _scrollView.contentOffset = CGPointMake(0, height - kWindowHeight);
  XCTAssertEqual(CGRectGetMaxY(ENRMDrawnRect(segment.textView)), height);
}

- (void)testAShortTextOffScreenDrawsNothing
{
  EnrichedMarkdownInternalText *segment = [self segmentWithMarkdown:ENRMParagraphs(4) onScreen:YES];
  _scrollView.contentSize = CGSizeMake(kWidth, kWindowHeight * 4);
  _scrollView.contentOffset = CGPointMake(0, kWindowHeight * 3);
  XCTAssertEqual(ENRMTiles(segment.textView).count, 0u);

  _scrollView.contentOffset = CGPointZero;
  XCTAssertTrue(CGRectEqualToRect(ENRMDrawnRect(segment.textView), segment.bounds));
}

// An edit at the end redraws the tiles from its line down, not the ones above it.
- (void)testAnEditRedrawsTheTilesFromItsLine
{
  EnrichedMarkdownInternalText *segment = [self segmentWithMarkdown:ENRMParagraphs(200) onScreen:YES];
  CGFloat height = segment.bounds.size.height;
  _scrollView.contentOffset = CGPointMake(0, height - kWindowHeight);
  NSArray<UIView *> *tiles = ENRMTiles(segment.textView);
  XCTAssertGreaterThan(tiles.count, 2u);
  for (UIView *tile in tiles) {
    [tile.layer displayIfNeeded];
  }

  NSTextStorage *storage = segment.textView.textStorage;
  [segment applyAttributedTextPatch:[[NSAttributedString alloc] initWithString:@" more"] from:storage.length];
  [segment.textView layoutIfNeeded];
  XCTAssertFalse(tiles.firstObject.layer.needsDisplay);
  XCTAssertTrue(tiles.lastObject.layer.needsDisplay);
}

// The streaming fade recolors the tail inside an editing session: no glyph may be generated then.
- (void)testAnAttributeEditRedrawsItsTile
{
  EnrichedMarkdownInternalText *segment = [self segmentWithMarkdown:ENRMParagraphs(200) onScreen:YES];
  CGFloat height = segment.bounds.size.height;
  _scrollView.contentOffset = CGPointMake(0, height - kWindowHeight);
  NSArray<UIView *> *tiles = ENRMTiles(segment.textView);
  for (UIView *tile in tiles) {
    [tile.layer displayIfNeeded];
  }

  NSTextStorage *storage = segment.textView.textStorage;
  [storage beginEditing];
  [storage addAttribute:NSForegroundColorAttributeName
                  value:[UIColor redColor]
                  range:NSMakeRange(storage.length - 10, 10)];
  [segment.textView.layoutManager invalidateDisplayForCharacterRange:NSMakeRange(storage.length - 10, 10)];
  [storage endEditing];
  [segment.textView layoutIfNeeded];
  XCTAssertFalse(tiles.firstObject.layer.needsDisplay);
  XCTAssertTrue(tiles.lastObject.layer.needsDisplay);
}

// An image that settles asks the layout manager to redraw its characters outside any edit, after
// its tile was drawn.
- (void)testADisplayInvalidationRedrawsItsTile
{
  EnrichedMarkdownInternalText *segment = [self segmentWithMarkdown:ENRMParagraphs(200) onScreen:YES];
  CGFloat height = segment.bounds.size.height;
  _scrollView.contentOffset = CGPointMake(0, height - kWindowHeight);
  NSArray<UIView *> *tiles = ENRMTiles(segment.textView);
  for (UIView *tile in tiles) {
    [tile.layer displayIfNeeded];
  }

  NSUInteger length = segment.textView.textStorage.length;
  [segment.textView.layoutManager invalidateDisplayForCharacterRange:NSMakeRange(length - 10, 10)];
  [segment.textView layoutIfNeeded];
  XCTAssertFalse(tiles.firstObject.layer.needsDisplay);
  XCTAssertTrue(tiles.lastObject.layer.needsDisplay);
}

// A streamed text grows at the end: the lines above keep their layout (a text container resize
// would drop it all).
- (void)testGrowingKeepsTheLayout
{
  EnrichedMarkdownInternalText *segment = [self segmentWithMarkdown:ENRMParagraphs(200) onScreen:YES];
  CGFloat height = segment.bounds.size.height;
  _scrollView.contentOffset = CGPointMake(0, height - kWindowHeight);
  UITextView *textView = segment.textView;
  NSLayoutManager *layoutManager = textView.layoutManager;
  [layoutManager ensureLayoutForTextContainer:textView.textContainer];
  NSUInteger length = textView.textStorage.length;

  CGFloat grown = height + 1200;
  segment.frame = CGRectMake(0, 0, kWidth, grown);
  [segment layoutIfNeeded];
  XCTAssertEqual(textView.textContainer.size.height, CGFLOAT_MAX);
  XCTAssertEqual(layoutManager.firstUnlaidCharacterIndex, length);
}

// UIKit sizes a text view's container to its frame on every frame change, which would drop the
// layout of a growing text each time.
- (void)testAFrameChangeLeavesTheContainerAlone
{
  EnrichedMarkdownInternalText *segment = [self segmentWithMarkdown:ENRMParagraphs(200) onScreen:YES];
  UITextView *textView = segment.textView;
  CGSize containerSize = textView.textContainer.size;
  textView.frame = CGRectInset(textView.frame, 0, 100);
  XCTAssertTrue(CGSizeEqualToSize(textView.textContainer.size, containerSize));
}

- (void)testSpoilerOverlaysStayAcrossScrolling
{
  EnrichedMarkdownInternalText *segment = [[EnrichedMarkdownInternalText alloc] initWithConfig:_config];
  NSMutableAttributedString *text = ENRMRenderMarkdown(ENRMParagraphs(200), _config);
  NSRange paragraph = [text.string rangeOfString:@"Paragraph 100 runs"];
  [text addAttribute:SpoilerAttributeName value:@YES range:paragraph];
  [segment applyAttributedText:text context:nil];
  CGFloat height = [segment measureHeight:kWidth];
  segment.frame = CGRectMake(0, 0, kWidth, height);
  _scrollView.contentSize = CGSizeMake(kWidth, height);
  [_scrollView addSubview:segment];
  [segment layoutIfNeeded];

  NSArray<UIView *> * (^overlays)(void) = ^{
    NSMutableArray<UIView *> *found = [NSMutableArray array];
    for (UIView *subview in segment.textView.subviews) {
      if ([subview isKindOfClass:[ENRMSpoilerOverlayView class]]) {
        [found addObject:subview];
      }
    }
    return found;
  };
  UITextView *textView = segment.textView;
  CGFloat paragraphY =
      [textView.layoutManager boundingRectForGlyphRange:[textView.layoutManager glyphRangeForCharacterRange:paragraph
                                                                                       actualCharacterRange:NULL]
                                        inTextContainer:textView.textContainer]
          .origin.y;
  _scrollView.contentOffset = CGPointMake(0, paragraphY - 300);
  NSArray<UIView *> *before = overlays();
  XCTAssertGreaterThan(before.count, 0u);
  CGRect drawnBefore = ENRMDrawnRect(textView);

  _scrollView.contentOffset = CGPointMake(0, paragraphY - 300 + 512);
  XCTAssertFalse(CGRectEqualToRect(ENRMDrawnRect(textView), drawnBefore));
  XCTAssertEqualObjects(overlays(), before);
}

// UIKit places the selection, its handles and the caret from the text view's own geometry: on the
// drawn text.
- (void)testSelectionGeometryIsOnTheDrawnText
{
  EnrichedMarkdownInternalText *segment = [self segmentWithMarkdown:ENRMParagraphs(200) onScreen:YES];
  _scrollView.contentOffset = CGPointMake(0, round(segment.bounds.size.height / 2));
  UITextView *textView = segment.textView;
  XCTAssertGreaterThan(CGRectGetMinY(ENRMDrawnRect(textView)), 0);

  NSRange word = [textView.text rangeOfString:@"Paragraph 120 runs"];
  NSRange glyphs = [textView.layoutManager glyphRangeForCharacterRange:word actualCharacterRange:NULL];
  CGRect inText = [textView.layoutManager boundingRectForGlyphRange:glyphs inTextContainer:textView.textContainer];
  UITextPosition *start = [textView positionFromPosition:textView.beginningOfDocument offset:word.location];
  UITextPosition *end = [textView positionFromPosition:start offset:word.length];
  CGRect selection = [textView firstRectForRange:[textView textRangeFromPosition:start toPosition:end]];
  CGRect inSegment = [textView convertRect:selection toView:segment];
  XCTAssertEqualWithAccuracy(CGRectGetMinY(inSegment), CGRectGetMinY(inText), 2);
  XCTAssertEqualWithAccuracy(CGRectGetMinX(inSegment), CGRectGetMinX(inText), 2);
}

// UIKit resizes its canvas on frame and text changes; it stays empty.
- (void)testTheCanvasStaysEmptyAcrossChanges
{
  EnrichedMarkdownInternalText *segment = [self segmentWithMarkdown:ENRMParagraphs(200) onScreen:YES];
  UITextView *textView = segment.textView;
  UIView *canvas = ENRMSubviewOfClass(ENRMSubviewOfClass(textView, @"_UITextContainerView"), @"_UITextViewCanvasView");
  XCTAssertNotNil(canvas);
  segment.frame = CGRectMake(0, 0, kWidth, segment.bounds.size.height + 300);
  [segment layoutIfNeeded];
  XCTAssertEqual(canvas.frame.size.height, 0);
  [segment applyAttributedTextPatch:[[NSAttributedString alloc] initWithString:@" more"]
                               from:textView.textStorage.length];
  [segment layoutIfNeeded];
  XCTAssertEqual(canvas.frame.size.height, 0);
  [segment applyAttributedText:ENRMRenderMarkdown(ENRMParagraphs(150), _config) context:nil];
  [segment layoutIfNeeded];
  XCTAssertEqual(canvas.frame.size.height, 0);
}

// Dragging a selection handle maps the finger through the text container view: on the text.
- (void)testATouchInTheMiddleHitsTheTextUnderIt
{
  EnrichedMarkdownInternalText *segment = [self segmentWithMarkdown:ENRMParagraphs(200) onScreen:YES];
  CGFloat offset = round(segment.bounds.size.height / 2);
  _scrollView.contentOffset = CGPointMake(0, offset);
  UITextView *textView = segment.textView;
  CGPoint point = CGPointMake(40, offset + kWindowHeight / 2);
  UITextPosition *position = [textView closestPositionToPoint:point];
  NSInteger index = [textView offsetFromPosition:textView.beginningOfDocument toPosition:position];
  NSUInteger expected = [textView.layoutManager characterIndexForPoint:point
                                                       inTextContainer:textView.textContainer
                              fractionOfDistanceBetweenInsertionPoints:NULL];
  XCTAssertEqualWithAccuracy((double)index, (double)expected, 1);
  UIView *container = ENRMSubviewOfClass(textView, @"_UITextContainerView");
  CGPoint inContainer = [textView convertPoint:point toView:container];
  XCTAssertTrue(CGRectContainsPoint(container.bounds, inContainer));
}

// Out of the window a text draws nothing, and drops what it drew; back in, the part on screen.
- (void)testATextOutOfTheWindowDrawsNothing
{
  EnrichedMarkdownInternalText *segment = [self segmentWithMarkdown:ENRMParagraphs(200) onScreen:YES];
  XCTAssertGreaterThan(ENRMTiles(segment.textView).count, 0u);
  [segment removeFromSuperview];
  XCTAssertEqual(ENRMTiles(segment.textView).count, 0u);

  [_scrollView addSubview:segment];
  [segment layoutIfNeeded];
  CGRect drawn = ENRMDrawnRect(segment.textView);
  XCTAssertEqual(CGRectGetMinY(drawn), 0);
  XCTAssertLessThan(CGRectGetMaxY(drawn), kWindowHeight * 2.5);
}

/// The spoiler overlays of `segment`'s text view, top to bottom.
static NSArray<ENRMSpoilerOverlayView *> *ENRMSpoilerOverlays(EnrichedMarkdownInternalText *segment)
{
  NSMutableArray<ENRMSpoilerOverlayView *> *found = [NSMutableArray array];
  for (UIView *subview in segment.textView.subviews) {
    if ([subview isKindOfClass:[ENRMSpoilerOverlayView class]]) {
      [found addObject:(ENRMSpoilerOverlayView *)subview];
    }
  }
  [found sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
    return a.frame.origin.y < b.frame.origin.y ? NSOrderedAscending : NSOrderedDescending;
  }];
  return found;
}

static CAEmitterLayer *ENRMEmitterLayer(UIView *overlay)
{
  for (CALayer *layer in overlay.layer.sublayers) {
    if ([layer isKindOfClass:[CAEmitterLayer class]]) {
      return (CAEmitterLayer *)layer;
    }
  }
  return nil;
}

/// Whether the overlay shows particles: a paused overlay hides its emitter.
static BOOL ENRMHasEmitter(UIView *overlay)
{
  CAEmitterLayer *emitter = ENRMEmitterLayer(overlay);
  return emitter != nil && !emitter.hidden;
}

/// A long text segment in the scroll view with a spoiler in its first and in its hundredth paragraph.
- (EnrichedMarkdownInternalText *)segmentWithSpoilersAtTheTopAndFarBelow
{
  EnrichedMarkdownInternalText *segment = [[EnrichedMarkdownInternalText alloc] initWithConfig:_config];
  NSMutableAttributedString *text = ENRMRenderMarkdown(ENRMParagraphs(200), _config);
  for (NSString *paragraph in @[ @"Paragraph 0 runs", @"Paragraph 100 runs" ]) {
    [text addAttribute:SpoilerAttributeName value:@YES range:[text.string rangeOfString:paragraph]];
  }
  [segment applyAttributedText:text context:nil];
  CGFloat height = [segment measureHeight:kWidth];
  segment.frame = CGRectMake(0, 0, kWidth, height);
  _scrollView.contentSize = CGSizeMake(kWidth, height);
  [_scrollView addSubview:segment];
  [segment layoutIfNeeded];
  return segment;
}

- (void)testASpoilerFarFromTheScreenStopsItsParticlesAndKeepsCoveringItsText
{
  EnrichedMarkdownInternalText *segment = [self segmentWithSpoilersAtTheTopAndFarBelow];
  NSArray<ENRMSpoilerOverlayView *> *overlays = ENRMSpoilerOverlays(segment);
  XCTAssertEqual(overlays.count, 2u);
  ENRMSpoilerOverlayView *top = overlays.firstObject;
  ENRMSpoilerOverlayView *below = overlays.lastObject;

  XCTAssertFalse(top.paused);
  XCTAssertTrue(ENRMHasEmitter(top));
  XCTAssertTrue(below.paused);
  XCTAssertFalse(ENRMHasEmitter(below));
  // Still there, over its text.
  XCTAssertEqual(below.superview, segment.textView);
  XCTAssertTrue(below.layer.backgroundColor != NULL);
}

- (void)testScrollingToASpoilerStartsItsParticlesAndScrollingAwayStopsThem
{
  EnrichedMarkdownInternalText *segment = [self segmentWithSpoilersAtTheTopAndFarBelow];
  ENRMSpoilerOverlayView *top = ENRMSpoilerOverlays(segment).firstObject;
  ENRMSpoilerOverlayView *below = ENRMSpoilerOverlays(segment).lastObject;

  _scrollView.contentOffset = CGPointMake(0, CGRectGetMinY(below.frame) - 300);
  XCTAssertFalse(below.paused);
  XCTAssertTrue(ENRMHasEmitter(below));
  XCTAssertTrue(top.paused);
  XCTAssertFalse(ENRMHasEmitter(top));

  _scrollView.contentOffset = CGPointZero;
  XCTAssertTrue(below.paused);
  XCTAssertFalse(ENRMHasEmitter(below));
  XCTAssertFalse(top.paused);
  XCTAssertTrue(ENRMHasEmitter(top));
  // The same overlays throughout.
  XCTAssertEqualObjects(ENRMSpoilerOverlays(segment), (@[ top, below ]));
}

- (void)testASpoilerInATextOutOfTheWindowStopsItsParticles
{
  EnrichedMarkdownInternalText *segment = [self segmentWithSpoilersAtTheTopAndFarBelow];
  ENRMSpoilerOverlayView *top = ENRMSpoilerOverlays(segment).firstObject;

  [segment removeFromSuperview];
  XCTAssertTrue(top.paused);
  XCTAssertFalse(ENRMHasEmitter(top));

  [_scrollView addSubview:segment];
  [segment layoutIfNeeded];
  XCTAssertFalse(top.paused);
  XCTAssertTrue(ENRMHasEmitter(top));
}

- (void)testASpoilerInATextViewWithoutAViewportKeepsItsParticles
{
  ENRMMarkdownTextView *textView = [[ENRMMarkdownTextView alloc] initWithFrame:CGRectMake(0, 0, kWidth, 200)];
  ENRMSpoilerOverlayView *overlay = [ENRMSpoilerOverlayView overlayWithMode:ENRMSpoilerOverlayParticles
                                                                     config:_config
                                                                  charRange:NSMakeRange(0, 4)];
  overlay.frame = CGRectMake(0, 150, 80, 20);
  [textView addSubview:overlay];

  XCTAssertFalse(overlay.paused);
  XCTAssertTrue(ENRMHasEmitter(overlay));
}

- (void)testASolidSpoilerFarFromTheScreenStillCoversItsText
{
  EnrichedMarkdownInternalText *segment = [[EnrichedMarkdownInternalText alloc] initWithConfig:_config];
  segment.spoilerOverlay = ENRMSpoilerOverlaySolid;
  NSMutableAttributedString *text = ENRMRenderMarkdown(ENRMParagraphs(200), _config);
  [text addAttribute:SpoilerAttributeName value:@YES range:[text.string rangeOfString:@"Paragraph 100 runs"]];
  [segment applyAttributedText:text context:nil];
  CGFloat height = [segment measureHeight:kWidth];
  segment.frame = CGRectMake(0, 0, kWidth, height);
  _scrollView.contentSize = CGSizeMake(kWidth, height);
  [_scrollView addSubview:segment];
  [segment layoutIfNeeded];

  ENRMSpoilerOverlayView *below = ENRMSpoilerOverlays(segment).firstObject;
  XCTAssertNotNil(below);
  XCTAssertTrue(below.paused);
  XCTAssertEqual(below.superview, segment.textView);
  XCTAssertFalse(below.hidden);
  XCTAssertEqual(below.alpha, 1);
}

/// A text segment whose very first line is a spoiler, at `y` in the scroll view.
- (EnrichedMarkdownInternalText *)segmentStartingWithASpoilerAtY:(CGFloat)y
{
  EnrichedMarkdownInternalText *segment = [[EnrichedMarkdownInternalText alloc] initWithConfig:_config];
  NSMutableAttributedString *text = ENRMRenderMarkdown(@"Hidden words open this text, and then it goes on.", _config);
  [text addAttribute:SpoilerAttributeName value:@YES range:[text.string rangeOfString:@"Hidden words"]];
  [segment applyAttributedText:text context:nil];
  CGFloat height = [segment measureHeight:kWidth];
  segment.frame = CGRectMake(0, y, kWidth, height);
  _scrollView.contentSize = CGSizeMake(kWidth, y + height + kWindowHeight);
  [_scrollView addSubview:segment];
  [segment layoutIfNeeded];
  return segment;
}

- (void)testASpoilerOnTheFirstLineOfATextFarBelowTheScreenStopsItsParticles
{
  EnrichedMarkdownInternalText *segment = [self segmentStartingWithASpoilerAtY:10000];
  ENRMSpoilerOverlayView *overlay = ENRMSpoilerOverlays(segment).firstObject;
  XCTAssertNotNil(overlay);
  XCTAssertEqual(CGRectGetMinY(overlay.frame), 0);
  XCTAssertTrue(overlay.paused);
  XCTAssertFalse(ENRMHasEmitter(overlay));

  _scrollView.contentOffset = CGPointMake(0, 10000 - 300);
  XCTAssertFalse(overlay.paused);
  XCTAssertTrue(ENRMHasEmitter(overlay));
}

- (void)testASpoilerOnTheFirstLineOfATextOutOfTheWindowStopsItsParticles
{
  EnrichedMarkdownInternalText *segment = [self segmentStartingWithASpoilerAtY:0];
  ENRMSpoilerOverlayView *overlay = ENRMSpoilerOverlays(segment).firstObject;
  XCTAssertFalse(overlay.paused);

  [segment removeFromSuperview];
  XCTAssertTrue(overlay.paused);
  XCTAssertFalse(ENRMHasEmitter(overlay));
}

- (void)testACaptureOfTheTextStartsTheParticlesOfTheSpoilersItShowsUntilItEnds
{
  EnrichedMarkdownInternalText *segment = [self segmentWithSpoilersAtTheTopAndFarBelow];
  ENRMSpoilerOverlayView *below = ENRMSpoilerOverlays(segment).lastObject;
  XCTAssertTrue(below.paused);
  // The paused overlay keeps its emitter, hidden: shown again, it is full of particles at once.
  CAEmitterLayer *emitter = ENRMEmitterLayer(below);
  XCTAssertNotNil(emitter);
  // As ENRMCapture calls the text's tiles around a capture of the scroll view.
  id<ENRMCaptureParticipant> tiles = [segment.textView valueForKey:@"_tiles"];

  // Particles started for the capture: it commits them.
  XCTAssertEqual([tiles beginCaptureOfView:segment], ENRMCaptureCoverageAdded);
  XCTAssertFalse(below.paused);
  XCTAssertTrue(ENRMHasEmitter(below));
  XCTAssertEqual(ENRMEmitterLayer(below), emitter);

  [tiles endCapture];
  XCTAssertTrue(below.paused);
  XCTAssertFalse(ENRMHasEmitter(below));
  XCTAssertEqual(ENRMEmitterLayer(below), emitter);
}

- (void)testASpoilerInATextWithoutTilesKeepsItsParticles
{
  // As when the tiles are turned off (EnrichedMarkdownDisableTextTiles) or UIKit has no canvas to
  // find: the text view draws all of its text, and a capture could not start a paused spoiler.
  EnrichedMarkdownInternalText *segment = [[EnrichedMarkdownInternalText alloc] initWithConfig:_config];
  for (UIView *subview in [segment.textView.subviews copy]) {
    if ([NSStringFromClass([subview class]) isEqualToString:@"_UITextContainerView"]) {
      [subview removeFromSuperview];
    }
  }
  NSMutableAttributedString *text = ENRMRenderMarkdown(ENRMParagraphs(200), _config);
  [text addAttribute:SpoilerAttributeName value:@YES range:[text.string rangeOfString:@"Paragraph 100 runs"]];
  [segment applyAttributedText:text context:nil];
  CGFloat height = [segment measureHeight:kWidth];
  segment.frame = CGRectMake(0, 0, kWidth, height);
  _scrollView.contentSize = CGSizeMake(kWidth, height);
  [_scrollView addSubview:segment];
  [segment layoutIfNeeded];

  ENRMSpoilerOverlayView *below = ENRMSpoilerOverlays(segment).firstObject;
  XCTAssertNotNil(below);
  // No tiles: ENRMTextTiles found no canvas.
  XCTAssertNil([[segment.textView valueForKey:@"_tiles"] valueForKey:@"_tiles"]);
  XCTAssertFalse(below.paused);
  XCTAssertTrue(ENRMHasEmitter(below));
}

- (void)testASpoilerRevealedWhilePausedShowsItsRevealWhenScrolledTo
{
  EnrichedMarkdownInternalText *segment = [self segmentWithSpoilersAtTheTopAndFarBelow];
  ENRMSpoilerOverlayView *below = ENRMSpoilerOverlays(segment).lastObject;
  XCTAssertTrue(below.paused);
  CAEmitterLayer *emitter = ENRMEmitterLayer(below);

  [below animateRevealWithCompletion:nil];
  XCTAssertTrue(below.revealing);
  // Scrolling to it mid-reveal leaves the reveal alone, through its next layout and attach too.
  _scrollView.contentOffset = CGPointMake(0, CGRectGetMinY(below.frame) - 300);
  XCTAssertFalse(below.paused);
  [below setNeedsLayout];
  [below layoutIfNeeded];
  UIView *host = below.superview;
  [below removeFromSuperview];
  [host addSubview:below];
  // Its own emitter, scattering for the reveal (no new one, which would not).
  XCTAssertEqual(ENRMEmitterLayer(below), emitter);
  XCTAssertTrue(ENRMHasEmitter(below));
  XCTAssertEqual(emitter.birthRate, 0.0f);
}

- (void)testASpoilerPausedWhileItRevealsKeepsItsParticlesForTheReveal
{
  EnrichedMarkdownInternalText *segment = [self segmentWithSpoilersAtTheTopAndFarBelow];
  ENRMSpoilerOverlayView *top = ENRMSpoilerOverlays(segment).firstObject;
  XCTAssertTrue(ENRMHasEmitter(top));

  CAEmitterLayer *emitter = ENRMEmitterLayer(top);
  [top animateRevealWithCompletion:nil];
  _scrollView.contentOffset = CGPointMake(0, 20000);
  XCTAssertTrue(top.paused);
  XCTAssertEqual(ENRMEmitterLayer(top), emitter);

  _scrollView.contentOffset = CGPointZero;
  XCTAssertTrue(ENRMHasEmitter(top));
  XCTAssertEqual(ENRMEmitterLayer(top), emitter);
}

- (void)testANewWidthLaysTheTextOutOnlyAtThatWidth
{
  EnrichedMarkdownInternalText *segment = [self segmentWithMarkdown:ENRMParagraphs(20) onScreen:YES];
  UITextView *textView = segment.textView;
  XCTAssertEqual(textView.textContainer.size.width, kWidth);

  // As the document does on a width change: measure at the new width, frame the segment there, and
  // move what it draws before the segment's own layout pass.
  CGFloat narrow = 300;
  CGFloat height = [segment measureHeight:narrow];
  segment.frame = CGRectMake(0, 0, narrow, height);
  [segment updateViewport];

  XCTAssertEqual(textView.textContainer.size.width, narrow);
  XCTAssertEqual(textView.frame.size.width, narrow);
  [segment layoutIfNeeded];
  XCTAssertEqual(textView.textContainer.size.width, narrow);
}

- (void)testATextInAQuoteFramedAtANewWidthIsLaidOutOnlyAtThatWidth
{
  NSMutableArray<NSString *> *lines = [NSMutableArray array];
  for (int i = 0; i < 12; i++) {
    [lines addObject:[NSString stringWithFormat:@"> Line %d of a quote that runs over a few lines of the view.", i]];
  }
  MarkdownASTNode *ast = [[[ENRMMarkdownParser alloc] init]
      parseMarkdown:[[lines componentsJoinedByString:@"\n"] stringByAppendingString:@"\n>\n> > A nested quote.\n"]
              flags:[ENRMMd4cFlags defaultFlags]
              isGFM:YES];
  ENRMBlockquoteContainerView *quote = [[ENRMBlockquoteContainerView alloc] initWithConfig:_config];
  [quote applyBlockquoteNode:ast.children.firstObject taskIndexOffset:0];
  quote.frame = CGRectMake(0, 0, kWidth, [quote measureHeight:kWidth]);
  _scrollView.contentSize = CGSizeMake(kWidth, quote.frame.size.height);
  [_scrollView addSubview:quote];
  [quote layoutIfNeeded];

  NSMutableArray<EnrichedMarkdownInternalText *> *texts = [NSMutableArray array];
  __block void (^collect)(UIView *) = ^(UIView *view) {
    for (UIView *subview in view.subviews) {
      if ([subview isKindOfClass:[EnrichedMarkdownInternalText class]]) {
        [texts addObject:(EnrichedMarkdownInternalText *)subview];
      } else if ([subview isKindOfClass:[ENRMContainerNodeView class]]) {
        collect(subview);
      }
    }
  };
  collect(quote);
  collect = nil;
  XCTAssertGreaterThanOrEqual(texts.count, 2u);

  // As the document does on a width change: measure at the new width, frame there, frame the
  // quote's children, and move what the texts draw before the quote's own layout pass.
  CGFloat narrow = 300;
  quote.frame = CGRectMake(0, 0, narrow, [quote measureHeight:narrow]);
  [quote frameChildren];
  for (EnrichedMarkdownInternalText *text in texts) {
    CGFloat measured = text.textView.textContainer.size.width;
    [text updateViewport];
    XCTAssertLessThanOrEqual(text.textView.textContainer.size.width, narrow);
    XCTAssertLessThan(text.textView.textContainer.size.width, kWidth);
    XCTAssertEqual(text.textView.textContainer.size.width, measured);
    XCTAssertEqual(text.bounds.size.width, measured);
  }
}

- (void)testWideningATextWithInlineIconLinksShrinksItsMeasuredHeight
{
  StyleConfig *cfg = [[StyleConfig alloc] init];
  [cfg setParagraphFontSize:15];
  [cfg setParagraphLineHeight:22];
  [cfg setParagraphMarginBottom:8];
  [cfg setListStyleFontSize:15];
  [cfg setListStyleLineHeight:22];
  [cfg setListStyleMarginBottom:8];
  [cfg setListStyleMarginLeft:24];
  [cfg setListStyleGapWidth:12];
  [cfg setListStyleBulletSize:6];

  LinkVariantConfig *variant = [[LinkVariantConfig alloc] init];
  variant.pattern = @"(?i)^https?://example\\.com/";
  variant.color = [UIColor systemBlueColor];
  variant.inlineIcon = [[LinkInlineIconConfig alloc] init];
  variant.inlineIcon.iconUri = @"https://example.com/icon.png";
  [cfg setLinkVariants:@[ variant ]];

  NSString *md =
      @"- **Conversation used:** [Dec 18, 2026](https://example.com/doc) (9:50 AM ET note asking to sort columns).";
  MarkdownASTNode *ast = [[[ENRMMarkdownParser alloc] init] parseMarkdown:md
                                                                    flags:[ENRMMd4cFlags defaultFlags]
                                                                    isGFM:YES];
  ENRMRenderResult *res = ENRMRenderASTNodes(ast.children, cfg, NO, YES, 0, NSLineBreakStrategyStandard, 0);

  EnrichedMarkdownInternalText *segment = [[EnrichedMarkdownInternalText alloc] initWithConfig:cfg];
  [segment applyAttributedText:res.attributedText context:res.context];
  CGFloat initialHeight = [segment measureHeight:465];
  segment.frame = CGRectMake(0, 0, 465, initialHeight);
  [_scrollView addSubview:segment];
  [segment layoutIfNeeded];

  // Squeeze into a narrow column and refresh layout there (as happens when a split view temporarily
  // narrows and grows taller), then widen back. TextKit 1 can keep the narrow height cached in
  // NSLayoutManager's container usedRect even after all line fragments re-lay out at the wider width.
  CGFloat narrowHeight = [segment measureHeight:85];
  XCTAssertGreaterThan(narrowHeight, initialHeight * 3);
  segment.frame = CGRectMake(0, 0, 85, narrowHeight);
  [segment layoutIfNeeded];
  [segment refreshAfterWindowAttach];

  CGFloat widenedHeight = [segment measureHeight:422];
  EnrichedMarkdownInternalText *fresh = [[EnrichedMarkdownInternalText alloc] initWithConfig:cfg];
  [fresh applyAttributedText:res.attributedText context:res.context];
  CGFloat freshWideHeight = [fresh measureHeight:422];
  XCTAssertEqualWithAccuracy(widenedHeight, freshWideHeight, 1.0);
}

@end
