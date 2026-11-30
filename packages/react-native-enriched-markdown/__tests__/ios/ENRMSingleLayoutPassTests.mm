#import "../../ios/EnrichedMarkdownText.h"
#import "../../ios/parser/ENRMMarkdownParser.h"
#import "../../ios/styles/StyleConfig.h"
#import "../../ios/utils/ENRMTextRenderer.h"
#import "../../ios/views/EnrichedMarkdownInternalText.h"
#import <XCTest/XCTest.h>
#include <react/renderer/components/EnrichedMarkdownTextSpec/Props.h>
#include <react/renderer/core/LayoutMetrics.h>

#include <memory>

static const CGFloat kENRMSingleLayoutWidth = 390;

static NSMutableAttributedString *ENRMSingleLayoutRender(NSString *markdown, StyleConfig *config)
{
  MarkdownASTNode *ast = [[[ENRMMarkdownParser alloc] init] parseMarkdown:markdown
                                                                    flags:[ENRMMd4cFlags defaultFlags]
                                                                    isGFM:YES];
  return ENRMRenderASTNodes(ast.children, config, NO, YES, 0, NSLineBreakStrategyStandard, 0).attributedText;
}

static NSString *ENRMSingleLayoutParagraphs(NSUInteger count, NSString *word)
{
  NSMutableArray<NSString *> *paragraphs = [NSMutableArray array];
  for (NSUInteger i = 0; i < count; i++) {
    [paragraphs addObject:[NSString stringWithFormat:@"## %@ %lu\n\nA paragraph that wraps over a few lines of the "
                                                     @"view, as the paragraphs of a long answer do.",
                                                     word, (unsigned long)i]];
  }
  return [paragraphs componentsJoinedByString:@"\n\n"];
}

static UITextView *ENRMSingleLayoutTextView(UIView *view)
{
  if ([view isKindOfClass:[UITextView class]]) {
    return (UITextView *)view;
  }
  for (UIView *subview in view.subviews) {
    UITextView *found = ENRMSingleLayoutTextView(subview);
    if (found != nil) {
      return found;
    }
  }
  return nil;
}

/// Counts the passes that lay a text container out to its end, while `block` runs. TextKit 1 reports
/// each full pass once through didCompleteLayoutForTextContainer:atEnd:YES.
@interface ENRMLayoutPassCounter : NSObject <NSLayoutManagerDelegate>
@property (nonatomic) NSUInteger completedPasses;
+ (NSUInteger)passesOf:(NSLayoutManager *)layoutManager during:(void (^)(void))block;
@end

@implementation ENRMLayoutPassCounter
+ (NSUInteger)passesOf:(NSLayoutManager *)layoutManager during:(void (^)(void))block
{
  ENRMLayoutPassCounter *counter = [[ENRMLayoutPassCounter alloc] init];
  id<NSLayoutManagerDelegate> previous = layoutManager.delegate;
  layoutManager.delegate = counter;
  block();
  layoutManager.delegate = previous;
  return counter.completedPasses;
}

- (void)layoutManager:(NSLayoutManager *)layoutManager
    didCompleteLayoutForTextContainer:(NSTextContainer *)textContainer
                                atEnd:(BOOL)layoutFinishedFlag
{
  if (layoutFinishedFlag) {
    self.completedPasses += 1;
  }
}
@end

/// New text is laid out once: setting it invalidates the old layout, and nothing should throw away the
/// layout UIKit makes then, which would lay a long text out twice per apply. Each test also checks the
/// one layout is right, against a view that never showed other text.
@interface ENRMSingleLayoutPassTests : XCTestCase
@end

@implementation ENRMSingleLayoutPassTests {
  StyleConfig *_config;
  UIWindow *_window;
}

- (void)setUp
{
  _config = [[StyleConfig alloc] init];
  _window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, kENRMSingleLayoutWidth, 844)];
  _window.hidden = NO;
}

- (void)tearDown
{
  _window.hidden = YES;
  _window = nil;
}

/// A segment in the window, showing `markdown` at its measured height.
- (EnrichedMarkdownInternalText *)segmentWithMarkdown:(NSString *)markdown
{
  EnrichedMarkdownInternalText *segment = [[EnrichedMarkdownInternalText alloc] initWithConfig:_config];
  [_window addSubview:segment];
  [self apply:markdown to:segment width:kENRMSingleLayoutWidth];
  return segment;
}

/// What the document does with a segment's new text: apply it, measure it, lay the segment out.
- (CGFloat)apply:(NSString *)markdown to:(EnrichedMarkdownInternalText *)segment width:(CGFloat)width
{
  [segment applyAttributedText:ENRMSingleLayoutRender(markdown, _config) context:nil];
  CGFloat height = [segment measureHeight:width];
  segment.frame = CGRectMake(0, 0, width, height);
  [segment layoutIfNeeded];
  return height;
}

/// The height of `markdown` in a segment that never showed anything else.
- (CGFloat)freshHeightOf:(NSString *)markdown width:(CGFloat)width
{
  EnrichedMarkdownInternalText *segment = [[EnrichedMarkdownInternalText alloc] initWithConfig:_config];
  [_window addSubview:segment];
  CGFloat height = [self apply:markdown to:segment width:width];
  [segment removeFromSuperview];
  return height;
}

- (void)testASegmentLaysNewTextOutOnce
{
  EnrichedMarkdownInternalText *segment = [self segmentWithMarkdown:ENRMSingleLayoutParagraphs(40, @"First")];
  NSString *next = ENRMSingleLayoutParagraphs(40, @"Second");

  __block CGFloat height = 0;
  NSUInteger passes =
      [ENRMLayoutPassCounter passesOf:segment.textView.layoutManager
                               during:^{ height = [self apply:next to:segment width:kENRMSingleLayoutWidth]; }];

  XCTAssertEqual(passes, 1u);
  XCTAssertEqualWithAccuracy(height, [self freshHeightOf:next width:kENRMSingleLayoutWidth], 0.5);
}

- (void)testShorterAndRepeatedTextMeasureLikeAFreshSegment
{
  EnrichedMarkdownInternalText *segment = [self segmentWithMarkdown:ENRMSingleLayoutParagraphs(40, @"Long")];
  NSString *shorter = ENRMSingleLayoutParagraphs(3, @"Short");
  CGFloat expected = [self freshHeightOf:shorter width:kENRMSingleLayoutWidth];

  XCTAssertEqualWithAccuracy([self apply:shorter to:segment width:kENRMSingleLayoutWidth], expected, 0.5);
  // The same content again, as a re-render with unchanged markdown sends it: laid out again, once.
  __block CGFloat again = 0;
  NSUInteger passes =
      [ENRMLayoutPassCounter passesOf:segment.textView.layoutManager
                               during:^{ again = [self apply:shorter to:segment width:kENRMSingleLayoutWidth]; }];
  XCTAssertEqual(passes, 1u);
  XCTAssertEqualWithAccuracy(again, expected, 0.5);
}

- (void)testTextMeasuredAtAnotherWidthMeasuresLikeAFreshSegment
{
  EnrichedMarkdownInternalText *segment = [self segmentWithMarkdown:ENRMSingleLayoutParagraphs(10, @"Wide")];
  NSString *next = ENRMSingleLayoutParagraphs(10, @"Narrow");
  CGFloat narrow = kENRMSingleLayoutWidth / 2;

  CGFloat height = [self apply:next to:segment width:narrow];

  XCTAssertGreaterThan(height, [self freshHeightOf:next width:kENRMSingleLayoutWidth]);
  XCTAssertEqualWithAccuracy(height, [self freshHeightOf:next width:narrow], 0.5);
}

/// The single-text component, mounted the way Fabric does it: layout metrics give it its width, then
/// props and finalizeUpdates give it its markdown.
- (void)testTheSingleTextViewLaysNewTextOutOnce
{
  using namespace facebook::react;
  EnrichedMarkdownText *view = [[EnrichedMarkdownText alloc] initWithFrame:CGRectZero];
  [_window addSubview:view];
  LayoutMetrics metrics;
  metrics.frame = {{0, 0}, {kENRMSingleLayoutWidth, 844}};
  [view updateLayoutMetrics:metrics oldLayoutMetrics:EmptyLayoutMetrics];
  __block std::shared_ptr<const EnrichedMarkdownTextProps> props = std::make_shared<const EnrichedMarkdownTextProps>();
  BOOL (^show)(NSString *) = ^BOOL(NSString *markdown) {
    auto next = std::make_shared<EnrichedMarkdownTextProps>(*props);
    next->markdown = std::string(markdown.UTF8String);
    std::shared_ptr<const EnrichedMarkdownTextProps> applied = next;
    [view updateProps:applied oldProps:props];
    [view finalizeUpdates:RNComponentViewUpdateMaskProps];
    props = applied;
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5];
    while (![view hasRenderedMarkdown:markdown] && deadline.timeIntervalSinceNow > 0) {
      [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    }
    [view layoutIfNeeded];
    return [view hasRenderedMarkdown:markdown];
  };

  XCTAssertTrue(show(ENRMSingleLayoutParagraphs(40, @"First")));
  UITextView *textView = ENRMSingleLayoutTextView(view);
  XCTAssertNotNil(textView);
  XCTAssertEqual(textView.frame.size.width, kENRMSingleLayoutWidth);

  // Not an extension of the first text, so it replaces it in full rather than patching its tail. The
  // view measures itself after applying it, at its width.
  NSString *next = ENRMSingleLayoutParagraphs(40, @"Second");
  __block BOOL shown = NO;
  NSUInteger passes = [ENRMLayoutPassCounter passesOf:textView.layoutManager during:^{ shown = show(next); }];
  XCTAssertTrue(shown);
  CGFloat height = [view measureSize:kENRMSingleLayoutWidth].height;

  XCTAssertEqual(passes, 1u);
  // The same props as the mounted view, so that it renders with the same style.
  EnrichedMarkdownText *fresh = [[EnrichedMarkdownText alloc] initWithFrame:CGRectZero];
  [fresh updateProps:props oldProps:std::make_shared<const EnrichedMarkdownTextProps>()];
  [fresh renderMarkdownSynchronously:next];
  XCTAssertEqualWithAccuracy(height, [fresh measureSize:kENRMSingleLayoutWidth].height, 0.5);
}

@end
