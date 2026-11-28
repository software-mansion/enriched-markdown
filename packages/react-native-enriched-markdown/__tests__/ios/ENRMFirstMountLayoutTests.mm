#import "../../ios/EnrichedMarkdown.h"
#import "../../ios/parser/ENRMMarkdownParser.h"
#import "../../ios/styles/StyleConfig.h"
#import "../../ios/utils/ENRMTextRenderer.h"
#import "../../ios/views/EnrichedMarkdownInternalText.h"
#import <XCTest/XCTest.h>
#import <objc/runtime.h>
#include <react/renderer/components/EnrichedMarkdownTextSpec/Props.h>
#include <react/renderer/core/LayoutMetrics.h>

#include <memory>

static const CGFloat kENRMFirstMountWidth = 390;

static NSString *ENRMFirstMountParagraphs(NSUInteger count, NSString *word)
{
  NSMutableArray<NSString *> *paragraphs = [NSMutableArray array];
  for (NSUInteger i = 0; i < count; i++) {
    [paragraphs addObject:[NSString stringWithFormat:@"## %@ %lu\n\nA paragraph that wraps over a few lines of the "
                                                     @"view, as the paragraphs of a long answer do.",
                                                     word, (unsigned long)i]];
  }
  return [paragraphs componentsJoinedByString:@"\n\n"];
}

static NSMutableAttributedString *ENRMFirstMountRender(NSString *markdown, StyleConfig *config)
{
  MarkdownASTNode *ast = [[[ENRMMarkdownParser alloc] init] parseMarkdown:markdown
                                                                    flags:[ENRMMd4cFlags defaultFlags]
                                                                    isGFM:YES];
  return ENRMRenderASTNodes(ast.children, config, NO, YES, 0, NSLineBreakStrategyStandard, 0).attributedText;
}

/// Counts the passes that lay a text container out to its end, in every text it is the delegate of.
@interface ENRMFirstMountPassCounter : NSObject <NSLayoutManagerDelegate>
@property (nonatomic) NSUInteger completedPasses;
- (NSUInteger)passesOf:(NSLayoutManager *)layoutManager;
@end

@implementation ENRMFirstMountPassCounter {
  NSMapTable<NSLayoutManager *, NSNumber *> *_passesByLayoutManager;
}

- (instancetype)init
{
  if (self = [super init]) {
    _passesByLayoutManager = [NSMapTable strongToStrongObjectsMapTable];
  }
  return self;
}

- (NSUInteger)passesOf:(NSLayoutManager *)layoutManager
{
  return [_passesByLayoutManager objectForKey:layoutManager].unsignedIntegerValue;
}

- (void)layoutManager:(NSLayoutManager *)layoutManager
    didCompleteLayoutForTextContainer:(NSTextContainer *)textContainer
                                atEnd:(BOOL)layoutFinishedFlag
{
  if (layoutFinishedFlag) {
    self.completedPasses += 1;
    [_passesByLayoutManager setObject:@([self passesOf:layoutManager] + 1) forKey:layoutManager];
  }
}
@end

/// A new text is laid out once on its first mount: at the width it is measured at, not first at no width.
@interface ENRMFirstMountLayoutTests : XCTestCase
@end

@implementation ENRMFirstMountLayoutTests {
  StyleConfig *_config;
  UIWindow *_window;
  ENRMFirstMountPassCounter *_counter;
  Method _applyMethod;
  IMP _originalApply;
}

- (void)setUp
{
  [super setUp];
  _config = [[StyleConfig alloc] init];
  _window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, kENRMFirstMountWidth, 844)];
  _window.hidden = NO;
  _counter = [[ENRMFirstMountPassCounter alloc] init];
}

- (void)tearDown
{
  if (_applyMethod != NULL) {
    IMP counting = method_setImplementation(_applyMethod, _originalApply);
    imp_removeBlock(counting);
    _applyMethod = NULL;
  }
  _window.hidden = YES;
  _window = nil;
  [super tearDown];
}

/// Counts every segment's passes from just before its first text is set, wherever the segment was made.
- (void)countPassesOfEverySegment
{
  if (_applyMethod != NULL) {
    return;
  }
  _applyMethod = class_getInstanceMethod([EnrichedMarkdownInternalText class], @selector(applyAttributedText:context:));
  _originalApply = method_getImplementation(_applyMethod);
  IMP original = _originalApply;
  ENRMFirstMountPassCounter *counter = _counter;
  method_setImplementation(_applyMethod, imp_implementationWithBlock(^(EnrichedMarkdownInternalText *segment,
                                                                       NSMutableAttributedString *text, id context) {
                             segment.textView.layoutManager.delegate = counter;
                             ((void (*)(id, SEL, NSMutableAttributedString *, id))original)(
                                 segment, @selector(applyAttributedText:context:), text, context);
                           }));
}

- (NSUInteger)passesOfSegmentPreparedFor:(CGFloat)preparedWidth measuredAtWidth:(CGFloat)width height:(CGFloat *)height
{
  EnrichedMarkdownInternalText *segment = [[EnrichedMarkdownInternalText alloc] initWithConfig:_config];
  [_window addSubview:segment];
  segment.textView.layoutManager.delegate = _counter;
  _counter.completedPasses = 0;
  [segment prepareForWidth:preparedWidth];
  [segment applyAttributedText:ENRMFirstMountRender(ENRMFirstMountParagraphs(40, @"Prepared"), _config) context:nil];
  *height = [segment measureHeight:width];
  segment.frame = CGRectMake(0, 0, width, *height);
  [segment layoutIfNeeded];
  segment.textView.layoutManager.delegate = nil;
  [segment removeFromSuperview];
  return _counter.completedPasses;
}

- (void)testASegmentPreparedForItsWidthLaysItsFirstTextOutOnce
{
  // How UIKit behaves without a width, for contrast: it lays the first text out at none, and again when
  // the text is measured.
  CGFloat unprepared = 0;
  XCTAssertGreaterThan([self passesOfSegmentPreparedFor:0 measuredAtWidth:kENRMFirstMountWidth height:&unprepared], 1u);

  CGFloat prepared = 0;
  XCTAssertEqual(
      [self passesOfSegmentPreparedFor:kENRMFirstMountWidth measuredAtWidth:kENRMFirstMountWidth height:&prepared], 1u);
  XCTAssertEqualWithAccuracy(prepared, unprepared, 0.5);
}

- (void)testASegmentMeasuredAtAnotherWidthThanItWasPreparedForMeasuresAtThatWidth
{
  CGFloat narrow = kENRMFirstMountWidth / 2;
  CGFloat expected = 0;
  [self passesOfSegmentPreparedFor:0 measuredAtWidth:narrow height:&expected];

  CGFloat height = 0;
  // Laid out at the prepared width, then at the measured one: no worse than without a width.
  XCTAssertLessThanOrEqual([self passesOfSegmentPreparedFor:kENRMFirstMountWidth measuredAtWidth:narrow height:&height],
                           2u);

  XCTAssertEqualWithAccuracy(height, expected, 0.5);
}

- (void)testASegmentFramedAtAnotherWidthThanItWasPreparedForLaysOutAtItsFrame
{
  EnrichedMarkdownInternalText *segment = [[EnrichedMarkdownInternalText alloc] initWithConfig:_config];
  [_window addSubview:segment];
  [segment prepareForWidth:kENRMFirstMountWidth];
  [segment applyAttributedText:ENRMFirstMountRender(ENRMFirstMountParagraphs(5, @"Framed"), _config) context:nil];

  // Framed without being measured first: the frame alone sizes the text container again.
  CGFloat narrow = kENRMFirstMountWidth / 2;
  segment.frame = CGRectMake(0, 0, narrow, 400);
  [segment layoutIfNeeded];

  XCTAssertEqual(segment.textView.textContainer.size.width, narrow);
  [segment removeFromSuperview];
}

/// Props showing `markdown`, with blockquotes inset from the text around them.
static std::shared_ptr<const facebook::react::EnrichedMarkdownProps> ENRMFirstMountProps(NSString *markdown)
{
  auto props = std::make_shared<facebook::react::EnrichedMarkdownProps>();
  props->markdown = std::string(markdown.UTF8String);
  props->markdownStyle.blockquote.borderWidth = 4;
  props->markdownStyle.blockquote.gapWidth = 12;
  props->markdownStyle.blockquote.padding = 8;
  return props;
}

/// The GitHub-flavor component showing `markdown`, mounted the way Fabric mounts a new view: props, then
/// layout metrics (its width), then finalizeUpdates. Returns its measured height.
- (CGFloat)mountDocument:(EnrichedMarkdown *)view markdown:(NSString *)markdown
{
  using namespace facebook::react;
  [_window addSubview:view];
  [view updateProps:ENRMFirstMountProps(markdown) oldProps:std::make_shared<const EnrichedMarkdownProps>()];
  LayoutMetrics metrics;
  metrics.frame = {{0, 0}, {kENRMFirstMountWidth, 844}};
  [view updateLayoutMetrics:metrics oldLayoutMetrics:EmptyLayoutMetrics];
  [view finalizeUpdates:RNComponentViewUpdateMaskProps];
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5];
  while (![view hasRenderedMarkdown:markdown] && deadline.timeIntervalSinceNow > 0) {
    [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
  }
  XCTAssertTrue([view hasRenderedMarkdown:markdown]);
  [view layoutIfNeeded];
  return [view measureSize:kENRMFirstMountWidth].height;
}

- (void)collectTextSegmentsIn:(UIView *)view into:(NSMutableArray<EnrichedMarkdownInternalText *> *)segments
{
  for (UIView *subview in view.subviews) {
    if ([subview isKindOfClass:[EnrichedMarkdownInternalText class]]) {
      [segments addObject:(EnrichedMarkdownInternalText *)subview];
    } else {
      [self collectTextSegmentsIn:subview into:segments];
    }
  }
}

/// Mounts `markdown` and checks each new text segment, wherever it is, was laid out once, and that the
/// document measures as one rendered synchronously does.
- (NSArray<EnrichedMarkdownInternalText *> *)checkEachTextSegmentOfADocumentIsLaidOutOnce:(NSString *)markdown
{
  [self countPassesOfEverySegment];
  EnrichedMarkdown *view = [[EnrichedMarkdown alloc] initWithFrame:CGRectZero];
  CGFloat height = [self mountDocument:view markdown:markdown];
  NSMutableArray<EnrichedMarkdownInternalText *> *segments = [NSMutableArray array];
  [self collectTextSegmentsIn:view into:segments];
  for (EnrichedMarkdownInternalText *segment in segments) {
    XCTAssertEqual([_counter passesOf:segment.textView.layoutManager], 1u, @"%@", segment.textView.text);
  }

  EnrichedMarkdown *fresh = [[EnrichedMarkdown alloc] initWithFrame:CGRectZero];
  [fresh updateProps:ENRMFirstMountProps(markdown)
            oldProps:std::make_shared<const facebook::react::EnrichedMarkdownProps>()];
  [fresh renderMarkdownSynchronously:markdown];
  XCTAssertEqualWithAccuracy(height, [fresh measureSize:kENRMFirstMountWidth].height, 0.5);
  return segments;
}

- (void)testTheDocumentLaysEachNewTextSegmentOutOnce
{
  // A table splits the text into two segments.
  NSArray<EnrichedMarkdownInternalText *> *segments = [self
      checkEachTextSegmentOfADocumentIsLaidOutOnce:[NSString
                                                       stringWithFormat:@"%@\n\n| A | B |\n| - | - |\n| 1 | 2 |\n\n%@",
                                                                        ENRMFirstMountParagraphs(20, @"First"),
                                                                        ENRMFirstMountParagraphs(20, @"Second")]];
  XCTAssertEqual(segments.count, 2u);
  for (EnrichedMarkdownInternalText *segment in segments) {
    XCTAssertEqual(segment.frame.size.width, kENRMFirstMountWidth);
  }
}

- (void)testTheTextOfABlockquoteAndANestedOneIsLaidOutOnce
{
  NSString *markdown =
      [NSString stringWithFormat:@"%@\n\n> %@\n>\n> > %@", ENRMFirstMountParagraphs(5, @"Before"),
                                 [ENRMFirstMountParagraphs(5, @"Quoted") stringByReplacingOccurrencesOfString:@"\n"
                                                                                                   withString:@"\n> "],
                                 @"A nested quote that wraps over a few lines of the view, as "
                                 @"quotes in a long answer do."];
  NSArray<EnrichedMarkdownInternalText *> *segments = [self checkEachTextSegmentOfADocumentIsLaidOutOnce:markdown];
  XCTAssertEqual(segments.count, 3u);
  // The quotes' text is narrower than the document's.
  XCTAssertLessThan(segments.lastObject.frame.size.width, segments[1].frame.size.width);
  XCTAssertLessThan(segments[1].frame.size.width, kENRMFirstMountWidth);
}

// A right-to-left quote has its insets the other way round, but as wide in all.
- (void)testTheTextOfARightToLeftBlockquoteIsLaidOutOnce
{
  NSString *quote =
      @"\u05e9\u05dc\u05d5\u05dd \u05e2\u05d5\u05dc\u05dd, \u05d6\u05d4\u05d5 "
      @"\u05e6\u05d9\u05d8\u05d5\u05d8 \u05d0\u05e8\u05d5\u05da \u05e9\u05e2\u05d5\u05d1\u05e8 "
      @"\u05db\u05de\u05d4 \u05e9\u05d5\u05e8\u05d5\u05ea.";
  NSString *markdown =
      [NSString stringWithFormat:@"%@\n\n> %@ %@ %@", ENRMFirstMountParagraphs(3, @"Before"), quote, quote, quote];
  NSArray<EnrichedMarkdownInternalText *> *segments = [self checkEachTextSegmentOfADocumentIsLaidOutOnce:markdown];
  XCTAssertEqual(segments.count, 2u);
  XCTAssertLessThan(segments[1].frame.size.width, kENRMFirstMountWidth);
}

// A quote already on screen that gains a nested quote, as a streamed answer does, after the document
// narrowed: the new text takes the quote's width now, not the one it was created for.
- (void)testTextAddedToABlockquoteOnScreenIsLaidOutOnceAtItsCurrentWidth
{
  using namespace facebook::react;
  NSString *quoted = [ENRMFirstMountParagraphs(3, @"Quoted") stringByReplacingOccurrencesOfString:@"\n"
                                                                                       withString:@"\n> "];
  NSString *first = [NSString stringWithFormat:@"%@\n\n> %@", ENRMFirstMountParagraphs(3, @"Before"), quoted];
  [self countPassesOfEverySegment];
  EnrichedMarkdown *view = [[EnrichedMarkdown alloc] initWithFrame:CGRectZero];
  [self mountDocument:view markdown:first];
  NSMutableArray<EnrichedMarkdownInternalText *> *before = [NSMutableArray array];
  [self collectTextSegmentsIn:view into:before];
  CGFloat narrow = kENRMFirstMountWidth - 90;
  LayoutMetrics wide;
  wide.frame = {{0, 0}, {kENRMFirstMountWidth, 844}};
  LayoutMetrics narrowed;
  narrowed.frame = {{0, 0}, {narrow, 844}};
  [view updateLayoutMetrics:narrowed oldLayoutMetrics:wide];
  [view layoutIfNeeded];

  NSString *next = [NSString stringWithFormat:
                                 @"%@\n>\n> > A nested quote that wraps over a few lines of the view, as "
                                 @"quotes in a long answer do.",
                                 first];
  [view updateProps:ENRMFirstMountProps(next) oldProps:ENRMFirstMountProps(first)];
  [view finalizeUpdates:RNComponentViewUpdateMaskProps];
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5];
  while (![view hasRenderedMarkdown:next] && deadline.timeIntervalSinceNow > 0) {
    [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
  }
  XCTAssertTrue([view hasRenderedMarkdown:next]);
  [view layoutIfNeeded];
  [view measureSize:narrow];

  NSMutableArray<EnrichedMarkdownInternalText *> *after = [NSMutableArray array];
  [self collectTextSegmentsIn:view into:after];
  XCTAssertEqual(after.count, before.count + 1);
  EnrichedMarkdownInternalText *added = after.lastObject;
  XCTAssertFalse([before containsObject:added]);
  XCTAssertEqual([_counter passesOf:added.textView.layoutManager], 1u);
  XCTAssertLessThan(added.frame.size.width, after[1].frame.size.width);
}

@end
