#import "../../ios/EnrichedMarkdown.h"
#import "../../ios/parser/ENRMMarkdownParser.h"
#import "../../ios/parser/MarkdownASTNode.h"
#import "../../ios/segments/TableContainerView.h"
#import "../../ios/styles/StyleConfig.h"
#import "../../ios/utils/ENRMSpoilerOverlayView.h"
#import "../../ios/views/EnrichedMarkdownInternalText.h"
#import <XCTest/XCTest.h>
#include <memory>
#include <react/renderer/components/EnrichedMarkdownTextSpec/Props.h>
#include <react/renderer/core/LayoutMetrics.h>

static const CGFloat kENRMBlockTestWidth = 390;
static const CGFloat kENRMBlockTestWindowHeight = 844;

// What layoutSubviews runs once Fabric gave the view its content frame.
@interface EnrichedMarkdown (ENRMBlockBitmapTesting)
- (CGSize)computeSegmentLayoutForWidth:(CGFloat)width applyFrames:(BOOL)applyFrames;
@end

static NSString *ENRMBlockTestMarkdown(void)
{
  NSString *block = @"```swift\nlet answer = 42\n```\n\n| a | b |\n|---|---|\n| 1 | 2 |";
  NSMutableArray<NSString *> *parts = [NSMutableArray arrayWithObject:block];
  for (NSUInteger i = 0; i < 200; i++) {
    [parts addObject:[NSString stringWithFormat:@"Paragraph %lu runs over a few lines of the view so that the "
                                                @"document gets long, as a long answer does.",
                                                (unsigned long)i]];
  }
  [parts addObject:block];
  return [parts componentsJoinedByString:@"\n\n"];
}

// By name: the views that draw their own bitmap (ENRMDroppableContent). A code block draws its code
// in tiles of its own near the screen (ENRMCodeBlockTilesTests), and only its header label here.
static void ENRMCollectBitmapViews(UIView *view, NSMutableArray<UIView *> *views)
{
  static NSSet<NSString *> *names;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    names = [NSSet setWithArray:@[ @"ENRMCodeBlockHeaderLabelView", @"ENRMTableIOSGridView" ]];
  });
  if ([names containsObject:NSStringFromClass([view class])]) {
    [views addObject:view];
  }
  for (UIView *subview in view.subviews) {
    ENRMCollectBitmapViews(subview, views);
  }
}

static NSArray<UIView *> *ENRMBitmapViews(NSArray<UIView *> *segments)
{
  NSMutableArray<UIView *> *views = [NSMutableArray array];
  for (UIView *segment in segments) {
    ENRMCollectBitmapViews(segment, views);
  }
  return views;
}

// What Core Animation's commit does to a view that needs display.
static void ENRMDrawBitmaps(NSArray<UIView *> *views)
{
  for (UIView *view in views) {
    [view.layer setNeedsDisplay];
    [view.layer displayIfNeeded];
  }
}

// The part of a text view its tiles draw (ENRMTextTiles); CGRectNull when none does.
static CGRect ENRMBlockTestDrawnTextRect(UIView *view, UIView *textView)
{
  CGRect drawn = CGRectNull;
  for (UIView *subview in view.subviews) {
    if ([NSStringFromClass([subview class]) isEqualToString:@"ENRMTextTileView"]) {
      drawn = CGRectUnion(drawn, [subview convertRect:subview.bounds toView:textView]);
    } else {
      drawn = CGRectUnion(drawn, ENRMBlockTestDrawnTextRect(subview, textView));
    }
  }
  return drawn;
}

@interface ENRMBlockBitmapTests : XCTestCase
@end

@implementation ENRMBlockBitmapTests {
  UIWindow *_window;
  UIScrollView *_scrollView;
  EnrichedMarkdown *_document;
  // The code block and the table above the text, and the ones below it.
  NSArray<UIView *> *_topBlocks;
  NSArray<UIView *> *_bottomBlocks;
}

- (void)setUp
{
  _window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, kENRMBlockTestWidth, kENRMBlockTestWindowHeight)];
  _window.hidden = NO;
  _scrollView = [[UIScrollView alloc] initWithFrame:_window.bounds];
  [_window addSubview:_scrollView];
  [self showDocument:[self documentInScrollView:_scrollView]];
}

- (void)showDocument:(EnrichedMarkdown *)document
{
  [_document removeFromSuperview];
  _document = document;
  NSMutableArray<UIView *> *blocks = [NSMutableArray array];
  for (UIView *subview in document.subviews) {
    NSString *name = NSStringFromClass([subview class]);
    if ([name isEqualToString:@"ENRMCodeBlockContainerView"] || [name isEqualToString:@"TableContainerView"]) {
      [blocks addObject:subview];
    }
  }
  XCTAssertEqual(blocks.count, 4u);
  _topBlocks = [blocks subarrayWithRange:NSMakeRange(0, 2)];
  _bottomBlocks = [blocks subarrayWithRange:NSMakeRange(2, 2)];
}

- (void)tearDown
{
  _window.hidden = YES;
  _window = nil;
}

- (EnrichedMarkdown *)documentInScrollView:(UIScrollView *)scrollView
{
  EnrichedMarkdown *document = [[EnrichedMarkdown alloc] initWithFrame:CGRectMake(0, 0, kENRMBlockTestWidth, 0)];
  document.config = [[StyleConfig alloc] init];
  [scrollView addSubview:document];
  [document renderMarkdownSynchronously:ENRMBlockTestMarkdown()];
  CGSize size = [document computeSegmentLayoutForWidth:kENRMBlockTestWidth applyFrames:YES];
  document.frame = CGRectMake(0, 0, kENRMBlockTestWidth, size.height);
  scrollView.contentSize = CGSizeMake(kENRMBlockTestWidth, size.height);
  [document layoutIfNeeded];
  return document;
}

- (void)scrollToTheEnd
{
  _scrollView.contentOffset = CGPointMake(0, _document.bounds.size.height - kENRMBlockTestWindowHeight);
}

- (void)testABlockScrolledPastTheMarginDropsItsBitmap
{
  XCTAssertGreaterThan(_document.bounds.size.height, kENRMBlockTestWindowHeight * 4);
  NSArray<UIView *> *views = ENRMBitmapViews(_topBlocks);
  XCTAssertEqual(views.count, 2u);
  ENRMDrawBitmaps(views);
  for (UIView *view in views) {
    XCTAssertNotNil(view.layer.contents, @"%@", view);
  }

  [self scrollToTheEnd];
  for (UIView *view in views) {
    XCTAssertNil(view.layer.contents, @"%@", view);
  }
}

- (void)testABlockScrolledBackNearDrawsAgain
{
  NSArray<UIView *> *views = ENRMBitmapViews(_topBlocks);
  ENRMDrawBitmaps(views);
  [self scrollToTheEnd];

  _scrollView.contentOffset = CGPointZero;
  for (UIView *view in views) {
    XCTAssertTrue(view.layer.needsDisplay, @"%@", view);
    [view.layer displayIfNeeded];
    XCTAssertNotNil(view.layer.contents, @"%@", view);
  }
}

// A block just below the screen, within the margin, keeps its bitmap for when it scrolls in.
- (void)testABlockWithinTheMarginKeepsItsBitmap
{
  NSArray<UIView *> *views = ENRMBitmapViews(_bottomBlocks);
  [self scrollToTheEnd];
  ENRMDrawBitmaps(views);
  CGFloat blocksTop = CGRectGetMinY(_bottomBlocks.firstObject.frame);
  _scrollView.contentOffset = CGPointMake(0, blocksTop - kENRMBlockTestWindowHeight - 100);
  for (UIView *view in views) {
    XCTAssertNotNil(view.layer.contents, @"%@", view);
  }
}

// A new block draws when the run loop turn commits, after the document dropped what it had not drawn
// yet: it drops that too.
- (void)testABlockCreatedOffScreenStaysEmptyAfterARunLoopTurn
{
  // Made here, so that no run loop turn ran since.
  [self showDocument:[self documentInScrollView:_scrollView]];
  NSArray<UIView *> *views = ENRMBitmapViews(_bottomBlocks);
  XCTAssertEqual(views.count, 2u);
  // Drawn by hand: a test's run loop turn commits without drawing, so this checks that the drop
  // runs in that turn, not that it follows Core Animation's commit.
  ENRMDrawBitmaps(views);
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5];
  while ([views indexOfObjectPassingTest:^BOOL(UIView *view, NSUInteger index, BOOL *stop) {
           return view.layer.contents != nil;
         }] != NSNotFound &&
         deadline.timeIntervalSinceNow > 0) {
    [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  }
  for (UIView *view in views) {
    XCTAssertNil(view.layer.contents, @"%@", view);
  }

  [self scrollToTheEnd];
  for (UIView *view in views) {
    XCTAssertTrue(view.layer.needsDisplay, @"%@", view);
  }
}

// The text segments follow the document's visible area, not one of their own.
- (void)testTheTextFollowsTheDocumentsArea
{
  EnrichedMarkdownInternalText *text = nil;
  for (UIView *subview in _document.subviews) {
    if ([NSStringFromClass([subview class]) isEqualToString:@"EnrichedMarkdownInternalText"]) {
      text = (EnrichedMarkdownInternalText *)subview;
    }
  }
  XCTAssertNotNil(text.visibleArea);

  CGFloat offset = round(_document.bounds.size.height / 2);
  _scrollView.contentOffset = CGPointMake(0, offset);
  CGRect drawn = ENRMBlockTestDrawnTextRect(text.textView, text.textView);
  CGFloat shownTop = offset - CGRectGetMinY(text.frame);
  XCTAssertGreaterThan(CGRectGetMinY(drawn), 0);
  XCTAssertLessThanOrEqual(CGRectGetMinY(drawn), shownTop);
  XCTAssertGreaterThanOrEqual(CGRectGetMaxY(drawn), shownTop + kENRMBlockTestWindowHeight);
}

// While the document is in a window its visible area holds the scroll views above it, which hold the
// document: leaving the window lets them go.
- (void)testLeavingTheWindowReleasesTheScrollViews
{
  __weak UIScrollView *weakScrollView;
  @autoreleasepool {
    UIScrollView *scrollView = [[UIScrollView alloc] initWithFrame:_window.bounds];
    [_window addSubview:scrollView];
    [self documentInScrollView:scrollView];
    weakScrollView = scrollView;
    [scrollView removeFromSuperview];
  }
  XCTAssertNil(weakScrollView);
}

@end

// The spoiler overlays in a view, top to bottom.
static NSArray<ENRMSpoilerOverlayView *> *ENRMTableTestSpoilerOverlays(UIView *view)
{
  NSMutableArray<ENRMSpoilerOverlayView *> *found = [NSMutableArray array];
  if ([view isKindOfClass:[ENRMSpoilerOverlayView class]]) {
    [found addObject:(ENRMSpoilerOverlayView *)view];
  }
  for (UIView *subview in view.subviews) {
    [found addObjectsFromArray:ENRMTableTestSpoilerOverlays(subview)];
  }
  return found;
}

/// Whether the overlay shows particles: a paused overlay hides its emitter.
static BOOL ENRMTableTestHasEmitter(UIView *overlay)
{
  for (CALayer *layer in overlay.layer.sublayers) {
    if ([layer isKindOfClass:[CAEmitterLayer class]] && !layer.hidden) {
      return YES;
    }
  }
  return NO;
}

static NSString *ENRMTableSpoilerTestMarkdown(void)
{
  NSString *table = @"| a | b |\n|---|---|\n| 1 | ||hidden|| |";
  NSMutableArray<NSString *> *parts = [NSMutableArray arrayWithObject:table];
  for (NSUInteger i = 0; i < 200; i++) {
    [parts addObject:[NSString stringWithFormat:@"Paragraph %lu runs over a few lines of the view so that the "
                                                @"document gets long, as a long answer does.",
                                                (unsigned long)i]];
  }
  [parts addObject:table];
  return [parts componentsJoinedByString:@"\n\n"];
}

// Spoilers in table cells sit in the table, outside the document's text views: their particles stop
// with the table's bitmap while the table is far off screen.
@interface ENRMTableSpoilerPauseTests : XCTestCase
@end

@implementation ENRMTableSpoilerPauseTests {
  UIWindow *_window;
  UIScrollView *_scrollView;
  EnrichedMarkdown *_document;
  NSArray<UIView *> *_tables;
}

- (void)setUp
{
  _window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, kENRMBlockTestWidth, kENRMBlockTestWindowHeight)];
  _window.hidden = NO;
  _scrollView = [[UIScrollView alloc] initWithFrame:_window.bounds];
  [_window addSubview:_scrollView];
  _document = [[EnrichedMarkdown alloc] initWithFrame:CGRectMake(0, 0, kENRMBlockTestWidth, 0)];
  _document.config = [[StyleConfig alloc] init];
  // No props reach this view, and codegen's default for every flag is off.
  [_document setValue:[ENRMMd4cFlags defaultFlags] forKey:@"md4cFlags"];
  [_scrollView addSubview:_document];
  [self render:ENRMTableSpoilerTestMarkdown()];
}

- (void)render:(NSString *)markdown
{
  [_document renderMarkdownSynchronously:markdown];
  CGSize size = [_document computeSegmentLayoutForWidth:kENRMBlockTestWidth applyFrames:YES];
  _document.frame = CGRectMake(0, 0, kENRMBlockTestWidth, size.height);
  _scrollView.contentSize = CGSizeMake(kENRMBlockTestWidth, size.height);
  [_document layoutIfNeeded];
  NSMutableArray<UIView *> *tables = [NSMutableArray array];
  for (UIView *subview in _document.subviews) {
    if ([NSStringFromClass([subview class]) isEqualToString:@"TableContainerView"]) {
      [tables addObject:subview];
    }
  }
  XCTAssertEqual(tables.count, 2u);
  _tables = tables;
}

- (void)tearDown
{
  _window.hidden = YES;
  _window = nil;
}

- (ENRMSpoilerOverlayView *)overlayInTable:(NSUInteger)index
{
  NSArray<ENRMSpoilerOverlayView *> *overlays = ENRMTableTestSpoilerOverlays(_tables[index]);
  XCTAssertEqual(overlays.count, 1u);
  return overlays.firstObject;
}

- (void)testATableFarBelowPausesItsSpoilers
{
  ENRMSpoilerOverlayView *top = [self overlayInTable:0];
  ENRMSpoilerOverlayView *below = [self overlayInTable:1];

  XCTAssertFalse(top.paused);
  XCTAssertTrue(ENRMTableTestHasEmitter(top));
  XCTAssertTrue(below.paused);
  XCTAssertFalse(ENRMTableTestHasEmitter(below));
  // Still in its cell, covering the text.
  XCTAssertNotNil(below.superview);
  XCTAssertFalse(below.hidden);
  XCTAssertTrue(below.layer.backgroundColor != NULL);
}

- (void)testScrollingToATableStartsItsSpoilersAndScrollingAwayStopsThem
{
  ENRMSpoilerOverlayView *top = [self overlayInTable:0];
  ENRMSpoilerOverlayView *below = [self overlayInTable:1];

  _scrollView.contentOffset = CGPointMake(0, _document.bounds.size.height - kENRMBlockTestWindowHeight);
  XCTAssertTrue(top.paused);
  XCTAssertFalse(ENRMTableTestHasEmitter(top));
  XCTAssertFalse(below.paused);
  XCTAssertTrue(ENRMTableTestHasEmitter(below));

  _scrollView.contentOffset = CGPointZero;
  XCTAssertFalse(top.paused);
  XCTAssertTrue(ENRMTableTestHasEmitter(top));
  XCTAssertTrue(below.paused);
}

// Overlays rebuilt in a table far off screen (another spoilerOverlay) are added to its paused cells:
// they start paused.
- (void)testOverlaysRebuiltInATableFarBelowStartPaused
{
  TableContainerView *table = (TableContainerView *)_tables[1];
  ENRMSpoilerOverlayView *old = [self overlayInTable:1];
  XCTAssertTrue(old.paused);

  table.spoilerOverlay = ENRMSpoilerOverlaySolid;
  table.spoilerOverlay = ENRMSpoilerOverlayParticles;
  ENRMSpoilerOverlayView *rebuilt = [self overlayInTable:1];
  XCTAssertNotEqual(rebuilt, old);
  XCTAssertTrue(rebuilt.paused);
  XCTAssertFalse(ENRMTableTestHasEmitter(rebuilt));

  _scrollView.contentOffset = CGPointMake(0, _document.bounds.size.height - kENRMBlockTestWindowHeight);
  XCTAssertFalse(rebuilt.paused);
  XCTAssertTrue(ENRMTableTestHasEmitter(rebuilt));
}

// A cell that gets a new spoiler in a table far off screen gets a new cell, paused like the others.
- (void)testANewSpoilerCellInATableFarBelowStartsPaused
{
  TableContainerView *table = (TableContainerView *)_tables[1];
  MarkdownASTNode *ast =
      [[[ENRMMarkdownParser alloc] init] parseMarkdown:@"| a | b |\n|---|---|\n| ||one|| | ||hidden|| and ||more|| |\n"
                                                 flags:[ENRMMd4cFlags defaultFlags]
                                                 isGFM:YES];
  MarkdownASTNode *tableNode = nil;
  for (MarkdownASTNode *node in ast.children) {
    if (node.type == MarkdownNodeTypeTable) {
      tableNode = node;
    }
  }
  XCTAssertNotNil(tableNode);
  [table applyTableNode:tableNode];
  [table layoutIfNeeded];
  XCTAssertEqual(table.superview, _document);

  NSArray<ENRMSpoilerOverlayView *> *overlays = ENRMTableTestSpoilerOverlays(table);
  XCTAssertEqual(overlays.count, 3u);
  for (ENRMSpoilerOverlayView *overlay in overlays) {
    XCTAssertTrue(overlay.paused);
    XCTAssertFalse(ENRMTableTestHasEmitter(overlay));
  }
}

// A quote far off screen that gains a spoiler table when the document renders again keeps the quote view:
// the new table's spoilers start paused too.
- (void)testASpoilerTableAddedToAQuoteFarBelowStartsPaused
{
  using namespace facebook::react;
  NSMutableArray<NSString *> *paragraphs = [NSMutableArray array];
  for (NSUInteger i = 0; i < 200; i++) {
    [paragraphs addObject:[NSString stringWithFormat:@"Paragraph %lu runs over a few lines of the view so that the "
                                                     @"document gets long, as a long answer does.",
                                                     (unsigned long)i]];
  }
  NSString *body = [paragraphs componentsJoinedByString:@"\n\n"];
  NSString *first = [body stringByAppendingString:@"\n\n> A quote at the end."];
  NSString *next = [body stringByAppendingString:@"\n\n> A quote at the end.\n>\n> | a |\n> |---|\n> | ||hidden|| |"];

  EnrichedMarkdown *document = [[EnrichedMarkdown alloc] initWithFrame:CGRectZero];
  [_scrollView addSubview:document];
  [self mountDocument:document markdown:first oldMarkdown:nil];
  UIView *quote = [self quoteIn:document];
  XCTAssertNotNil(quote);
  XCTAssertGreaterThan(CGRectGetMinY(quote.frame), kENRMBlockTestWindowHeight * 3);

  [self mountDocument:document markdown:next oldMarkdown:first];
  XCTAssertEqual([self quoteIn:document], quote);
  NSArray<ENRMSpoilerOverlayView *> *overlays = ENRMTableTestSpoilerOverlays(quote);
  XCTAssertEqual(overlays.count, 1u);
  XCTAssertTrue(overlays.firstObject.paused);
  XCTAssertFalse(ENRMTableTestHasEmitter(overlays.firstObject));

  _scrollView.contentOffset = CGPointMake(0, document.bounds.size.height - kENRMBlockTestWindowHeight);
  XCTAssertFalse(overlays.firstObject.paused);
}

- (UIView *)quoteIn:(EnrichedMarkdown *)document
{
  for (UIView *subview in document.subviews) {
    if ([NSStringFromClass([subview class]) isEqualToString:@"ENRMBlockquoteContainerView"]) {
      return subview;
    }
  }
  return nil;
}

// Renders `markdown` the way Fabric updates a mounted view: props, layout metrics, finalizeUpdates.
- (void)mountDocument:(EnrichedMarkdown *)document markdown:(NSString *)markdown oldMarkdown:(nullable NSString *)old
{
  using namespace facebook::react;
  auto props = std::make_shared<EnrichedMarkdownProps>();
  props->markdown = std::string(markdown.UTF8String);
  props->md4cFlags.spoilers = true;
  auto oldProps = std::make_shared<EnrichedMarkdownProps>();
  oldProps->md4cFlags.spoilers = true;
  if (old != nil) {
    oldProps->markdown = std::string(old.UTF8String);
  }
  [document updateProps:props oldProps:oldProps];
  if (old == nil) {
    LayoutMetrics metrics;
    metrics.frame = {{0, 0}, {kENRMBlockTestWidth, kENRMBlockTestWindowHeight}};
    [document updateLayoutMetrics:metrics oldLayoutMetrics:EmptyLayoutMetrics];
  }
  [document finalizeUpdates:RNComponentViewUpdateMaskProps];
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5];
  while (![document hasRenderedMarkdown:markdown] && deadline.timeIntervalSinceNow > 0) {
    [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
  }
  XCTAssertTrue([document hasRenderedMarkdown:markdown]);
  CGSize size = [document computeSegmentLayoutForWidth:kENRMBlockTestWidth applyFrames:YES];
  document.frame = CGRectMake(0, 0, kENRMBlockTestWidth, size.height);
  _scrollView.contentSize = CGSizeMake(kENRMBlockTestWidth, size.height);
  [document layoutIfNeeded];
}

@end
