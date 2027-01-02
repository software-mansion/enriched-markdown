#import "../../ios/EnrichedMarkdown.h"
#import "../../ios/EnrichedMarkdownText.h"
#import "../../ios/segments/ENRMCodeBlockContainerView.h"
#import "../../ios/segments/ENRMDroppableContent.h"
#import "../../ios/utils/ENRMAccessibilityLabels.h"
#import "../../ios/utils/ENRMAsyncRenderCoordinator.h"
#import "../../ios/utils/ENRMFeatureFlags.h"
#if ENRICHED_MARKDOWN_MATH
#import "../../ios/segments/ENRMMathContainerView.h"
#endif
#import "../../ios/parser/ENRMMarkdownParser.h"
#import "../../ios/parser/MarkdownASTNode.h"
#import "../../ios/renderer/ListItemRenderer.h"
#import "../../ios/renderer/RenderContext.h"
#import "../../ios/segments/ENRMListContainerView.h"
#import "../../ios/segments/RenderedMarkdownSegment.h"
#import "../../ios/segments/SegmentRenderer.h"
#import "../../ios/segments/TableContainerView.h"
#import "../../ios/styles/StyleConfig.h"
#import "../../ios/utils/ENRMSpoilerTapUtils.h"
#import "../../ios/utils/ENRMTextRenderer.h"
#import "../../ios/utils/ListMarkerDrawer.h"
#import "../../ios/utils/TaskListTapUtils.h"
#import "../../ios/views/EnrichedMarkdownInternalText.h"
#import <XCTest/XCTest.h>

static MarkdownASTNode *ENRMTestNode(MarkdownNodeType type, NSArray<MarkdownASTNode *> *children)
{
  MarkdownASTNode *node = [[MarkdownASTNode alloc] initWithType:type];
  [node.children addObjectsFromArray:children];
  return node;
}

static MarkdownASTNode *ENRMTestParagraph(NSString *text)
{
  MarkdownASTNode *node = ENRMTestNode(MarkdownNodeTypeText, @[]);
  node.content = text;
  return ENRMTestNode(MarkdownNodeTypeParagraph, @[ node ]);
}

static MarkdownASTNode *ENRMTestTable(void)
{
  MarkdownASTNode *header = ENRMTestNode(MarkdownNodeTypeTableHeaderCell, @[ ENRMTestParagraph(@"Service") ]);
  MarkdownASTNode *cell = ENRMTestNode(MarkdownNodeTypeTableCell, @[ ENRMTestParagraph(@"API") ]);
  return ENRMTestNode(MarkdownNodeTypeTable, @[
    ENRMTestNode(MarkdownNodeTypeTableHead, @[ ENRMTestNode(MarkdownNodeTypeTableRow, @[ header ]) ]),
    ENRMTestNode(MarkdownNodeTypeTableBody, @[ ENRMTestNode(MarkdownNodeTypeTableRow, @[ cell ]) ])
  ]);
}

static void ENRMCollectViews(UIView *view, Class type, NSMutableArray *result)
{
  if ([view isKindOfClass:type])
    [result addObject:view];
  for (UIView *child in view.subviews)
    ENRMCollectViews(child, type, result);
}

static void ENRMCollectBitmapOwners(UIView *view, NSMutableArray<UIView *> *result)
{
  if ([view conformsToProtocol:@protocol(ENRMDroppableContent)])
    [result addObject:view];
  for (UIView *child in view.subviews)
    ENRMCollectBitmapOwners(child, result);
}

@interface ENRMListContainerView (ENRMListClipboardTesting)
- (void)copyPlainTextToPasteboard;
- (void)textTapped:(UITapGestureRecognizer *)tap;
@end

@interface EnrichedMarkdown (ENRMTaskActivationTesting)
- (void)renderMarkdownContent:(NSString *)markdown;
- (void)emitTaskListItemPress:(NSInteger)index checked:(BOOL)checked text:(NSString *)text;
- (void)textTapped:(UITapGestureRecognizer *)tap;
- (void)emitTextPress:(NSInteger)index text:(NSString *)text;
- (void)emitLinkPress:(NSString *)url;
- (void)emitStreamingEndIfPending;
@end

@interface ENRMTaskEventsDocument : EnrichedMarkdown
@property (nonatomic, strong) NSMutableArray<NSNumber *> *taskStates;
@property (nonatomic) NSUInteger textPressCount;
@property (nonatomic) NSUInteger linkPressCount;
@property (nonatomic, copy) void (^onRenderApplied)(void);
@end
@implementation ENRMTaskEventsDocument
- (void)emitStreamingEndIfPending
{
  [super emitStreamingEndIfPending];
  if (self.onRenderApplied)
    self.onRenderApplied();
}
- (void)emitTextPress:(NSInteger)index text:(NSString *)text
{
  self.textPressCount++;
}
- (void)emitLinkPress:(NSString *)url
{
  self.linkPressCount++;
}
- (void)emitTaskListItemPress:(NSInteger)index checked:(BOOL)checked text:(NSString *)text
{
  [self.taskStates addObject:@(checked)];
}
@end

@interface ENRMListReviewTap : UITapGestureRecognizer
@property (nonatomic) CGPoint point;
@end
@implementation ENRMListReviewTap
- (CGPoint)locationInView:(UIView *)view
{
  return self.point;
}
@end

static ENRMListReviewTap *ENRMListReviewTapAtCharacter(UITextView *text, NSUInteger character)
{
  [text.layoutManager ensureLayoutForTextContainer:text.textContainer];
  NSRange glyph = [text.layoutManager glyphRangeForCharacterRange:NSMakeRange(character, 1) actualCharacterRange:NULL];
  CGRect rect = [text.layoutManager boundingRectForGlyphRange:glyph inTextContainer:text.textContainer];
  ENRMListReviewTap *tap = [ENRMListReviewTap new];
  tap.point = CGPointMake(CGRectGetMinX(rect) + rect.size.width / 4 + text.textContainerInset.left,
                          CGRectGetMidY(rect) + text.textContainerInset.top);
  [text addGestureRecognizer:tap];
  return tap;
}

@interface EnrichedMarkdownText (ENRMTaskFlagTesting)
- (void)textTapped:(UITapGestureRecognizer *)recognizer;
@end

@interface ENRMTaskEventsTextDocument : EnrichedMarkdownText
@property (nonatomic, strong) NSMutableArray<NSNumber *> *taskStates;
@end
@implementation ENRMTaskEventsTextDocument
- (void)emitTaskListItemPress:(NSInteger)index checked:(BOOL)checked text:(NSString *)text
{
  [self.taskStates addObject:@(checked)];
}
@end

@interface ENRMNestedTableListTests : XCTestCase
@end

@interface ENRMContainerNodeView (ENRMListBaselineTesting)
- (CGFloat)markerBaseline;
@end

@implementation ENRMNestedTableListTests {
  ENRMTaskEventsDocument *_taskDocument;
  ENRMAsyncRenderCoordinator *_taskCoordinator;
  dispatch_semaphore_t _releaseTaskRender;
}

- (void)tearDown
{
  if (_taskCoordinator) {
    [_taskCoordinator invalidate];
    dispatch_semaphore_signal(_releaseTaskRender);
    XCTestExpectation *drained = [self expectationWithDescription:@"task renders drained"];
    [_taskCoordinator scheduleRender:^BOOL { return YES; } apply:^{ [drained fulfill]; }];
    [self waitForExpectations:@[ drained ] timeout:5];
  }
  [super tearDown];
}

- (UIView *)taskTargetWithMarkdown:(NSString *)markdown
{
  _taskDocument = [[ENRMTaskEventsDocument alloc] initWithFrame:CGRectMake(0, 0, 320, 0)];
  _taskDocument.config = [StyleConfig new];
  _taskDocument.taskStates = [NSMutableArray array];
  [_taskDocument setValue:@YES forKey:@"enableTaskListItemToggle"];
  [_taskDocument renderMarkdownSynchronously:markdown];
  NSMutableArray<ENRMListContainerView *> *lists = [NSMutableArray array];
  ENRMCollectViews(_taskDocument, [ENRMListContainerView class], lists);
  lists.firstObject.dynamicProps.enableTaskListItemToggle = YES;
  NSMutableArray<UIView *> *targets = [NSMutableArray array];
  ENRMCollectViews(_taskDocument, NSClassFromString(@"ENRMListTaskTarget"), targets);
  XCTAssertEqual(targets.count, 1u);
  _taskCoordinator = [_taskDocument valueForKey:@"renderCoordinator"];
  _taskCoordinator.blockAsyncRender = NO;
  _releaseTaskRender = dispatch_semaphore_create(0);
  dispatch_semaphore_t started = dispatch_semaphore_create(0);
  dispatch_semaphore_t release = _releaseTaskRender;
  [_taskCoordinator
      scheduleRender:^BOOL {
        dispatch_semaphore_signal(started);
        dispatch_semaphore_wait(release, DISPATCH_TIME_FOREVER);
        return YES;
      }
               apply:^{}];
  XCTAssertEqual(dispatch_semaphore_wait(started, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)), 0L);
  return targets.firstObject;
}

- (void)testPendingTaskInsertionDoesNotToggleAnEarlierTask
{
  NSString *markdown = @"- [ ] A\n\n  | value |\n  |---|\n  | 1 |\n";
  UIView *target = [self taskTargetWithMarkdown:markdown];
  NSString *pending = [@"- [ ] B\n\n" stringByAppendingString:markdown];
  [_taskDocument renderMarkdownContent:pending];
  XCTAssertFalse([target accessibilityActivate]);
  XCTAssertFalse((target.accessibilityTraits & UIAccessibilityTraitSelected) != 0);
  XCTAssertEqualObjects([_taskDocument valueForKey:@"cachedMarkdown"], pending);
  XCTAssertEqual(_taskDocument.taskStates.count, 0u);
}

- (void)testTaskActivationRejectsAnUnchangedSourceAfterParserFlagsChange
{
  NSString *markdown = @"- [ ] A\n\n  | value |\n  |---|\n  | 1 |\n";
  UIView *target = [self taskTargetWithMarkdown:markdown];
  [_taskDocument setValue:@NO forKey:@"isGFM"];
  XCTAssertFalse([target accessibilityActivate]);
  XCTAssertEqualObjects([_taskDocument valueForKey:@"cachedMarkdown"], markdown);
  XCTAssertEqual(_taskDocument.taskStates.count, 0u);
  XCTAssertFalse((target.accessibilityTraits & UIAccessibilityTraitSelected) != 0);
}

- (void)testTextViewTaskTapUsesItsRenderingFlagsAndRejectsAnUnchangedSource
{
  NSString *markdown = @"$$\n- [ ] first\n$$\n\n- [ ] second";
  ENRMTaskEventsTextDocument *document = [[ENRMTaskEventsTextDocument alloc] initWithFrame:CGRectMake(0, 0, 320, 240)];
  document.config = [StyleConfig new];
  document.taskStates = [NSMutableArray array];
  ENRMMd4cFlags *flags = [ENRMMd4cFlags defaultFlags];
  flags.latexMath = NO;
  [document setValue:flags forKey:@"md4cFlags"];
  [document setValue:@YES forKey:@"isGFM"];
  [document setValue:@YES forKey:@"enableTaskListItemToggle"];
  [document renderMarkdownSynchronously:markdown];
  UITextView *text = [document valueForKey:@"textView"];
  text.frame = CGRectMake(0, 0, 320, 240);
  text.textContainer.size = text.bounds.size;
  NSUInteger index = [text.attributedText.string rangeOfString:@"first"].location;
  XCTAssertNotEqual(index, NSNotFound);
  ENRMListReviewTap *tap = ENRMListReviewTapAtCharacter(text, index);
  tap.point = CGPointMake(1, tap.point.y);
  XCTAssertTrue(taskListHitTest(text, tap).found);
  [document textTapped:tap];
  NSString *expected = [markdown stringByReplacingOccurrencesOfString:@"[ ] first" withString:@"[x] first"];
  XCTAssertEqualObjects([document valueForKey:@"cachedMarkdown"], expected);
  XCTAssertEqualObjects(document.taskStates, (@[ @YES ]));
  [document setValue:@NO forKey:@"isGFM"];
  [document textTapped:tap];
  XCTAssertEqualObjects([document valueForKey:@"cachedMarkdown"], expected);
  XCTAssertEqualObjects(document.taskStates, (@[ @YES ]));
}

- (void)testTextViewTaskLookupPreservesItsBlankLineFlagAfterVideoPromotion
{
  NSString *markdown = @"- [ ]\n  <video src=\"https://example.com/clip.mp4\"></video>\n\n- [ ] actual";
  ENRMTaskEventsTextDocument *document = [[ENRMTaskEventsTextDocument alloc] initWithFrame:CGRectMake(0, 0, 320, 240)];
  document.config = [StyleConfig new];
  document.taskStates = [NSMutableArray array];
  ENRMMd4cFlags *flags = [ENRMMd4cFlags defaultFlags];
  flags.preserveBlankLines = YES;
  [document setValue:flags forKey:@"md4cFlags"];
  [document setValue:@YES forKey:@"isGFM"];
  [document setValue:@YES forKey:@"enableTaskListItemToggle"];
  [document renderMarkdownSynchronously:markdown];
  UITextView *text = [document valueForKey:@"textView"];
  text.frame = CGRectMake(0, 0, 320, 240);
  text.textContainer.size = text.bounds.size;
  NSUInteger character = [text.attributedText.string rangeOfString:@"actual"].location;
  ENRMListReviewTap *tap = ENRMListReviewTapAtCharacter(text, character);
  tap.point = CGPointMake(1, tap.point.y);
  XCTAssertEqual(taskListHitTest(text, tap).index, 1);
  [document textTapped:tap];
  XCTAssertEqualObjects([document valueForKey:@"cachedMarkdown"],
                        [markdown stringByReplacingOccurrencesOfString:@"[ ] actual" withString:@"[x] actual"]);
  XCTAssertEqualObjects(document.taskStates, (@[ @YES ]));
}

- (void)testTwoTaskActivationsBeforeRenderingRestoreTheUncheckedState
{
  NSString *markdown = @"- [ ] A\n\n  | value |\n  |---|\n  | 1 |\n";
  UIView *target = [self taskTargetWithMarkdown:markdown];
  [target accessibilityActivate];
  [target accessibilityActivate];
  XCTAssertEqualObjects(_taskDocument.taskStates, (@[ @YES, @NO ]));
  XCTAssertEqualObjects([_taskDocument valueForKey:@"cachedMarkdown"], markdown);
  XCTAssertFalse((target.accessibilityTraits & UIAccessibilityTraitSelected) != 0);
}

- (void)testTaskActivationDuringAnAppendOnlyUpdateKeepsTheAppendedContent
{
  NSString *markdown = @"- [ ] A\n\n  | value |\n  |---|\n  | 1 |\n";
  UIView *target = [self taskTargetWithMarkdown:markdown];
  NSString *pending = [markdown stringByAppendingString:@"\nTail"];
  [_taskDocument renderMarkdownContent:pending];
  [target accessibilityActivate];
  XCTAssertEqualObjects(_taskDocument.taskStates, (@[ @YES ]));
  XCTAssertEqualObjects([_taskDocument valueForKey:@"cachedMarkdown"],
                        [pending stringByReplacingOccurrencesOfString:@"[ ] A" withString:@"[x] A"]);
}

- (void)testRootTaskToggleKeepsTheNextNativeTaskActivatable
{
  NSString *markdown = @"- [ ] Root\n\nParagraph\n\n- [ ] Nested\n\n  | value |\n  |---|\n  | 1 |\n";
  UIView *target = [self taskTargetWithMarkdown:markdown];
  NSMutableArray<EnrichedMarkdownInternalText *> *leaves = [NSMutableArray array];
  ENRMCollectViews(_taskDocument, [EnrichedMarkdownInternalText class], leaves);
  UITextView *text = leaves.firstObject.textView;
  text.frame = CGRectMake(0, 0, 320, 80);
  text.textContainer.size = text.bounds.size;
  ENRMListReviewTap *tap = ENRMListReviewTapAtCharacter(text, 0);
  tap.point = CGPointMake(1, tap.point.y);
  TaskListHitTestResult hit = taskListHitTest(text, tap);
  XCTAssertTrue(hit.found);
  XCTAssertEqual(hit.index, 0);
  [_taskDocument textTapped:tap];
  XCTAssertTrue([[text.attributedText attribute:TaskCheckedAttribute atIndex:0 effectiveRange:NULL] boolValue]);
  XCTAssertEqualObjects(_taskDocument.taskStates, (@[ @YES ]));
  XCTAssertTrue([target accessibilityActivate]);
  XCTAssertEqualObjects(_taskDocument.taskStates, (@[ @YES, @YES ]));
  XCTAssertEqualObjects([_taskDocument valueForKey:@"cachedMarkdown"],
                        [markdown stringByReplacingOccurrencesOfString:@"[ ]" withString:@"[x]"]);
}

- (void)testPendingRenderCannotRestoreTheSourceBeforeAnAcceptedRootToggle
{
  NSString *markdown = @"- [ ] Root\n\nParagraph\n\n- [ ] Nested\n\n  | value |\n  |---|\n  | 1 |\n";
  UIView *target = [self taskTargetWithMarkdown:markdown];
  NSMutableArray<EnrichedMarkdownInternalText *> *leaves = [NSMutableArray array];
  ENRMCollectViews(_taskDocument, [EnrichedMarkdownInternalText class], leaves);
  UITextView *text = leaves.firstObject.textView;
  text.frame = CGRectMake(0, 0, 320, 80);
  text.textContainer.size = text.bounds.size;
  ENRMListReviewTap *tap = ENRMListReviewTapAtCharacter(text, 0);
  tap.point = CGPointMake(1, tap.point.y);
  XCTestExpectation *applied = [self expectationWithDescription:@"pending task render applied"];
  _taskDocument.onRenderApplied = ^{ [applied fulfill]; };
  [_taskDocument renderMarkdownContent:markdown];
  [_taskDocument textTapped:tap];
  NSString *accepted = [markdown stringByReplacingOccurrencesOfString:@"[ ] Root" withString:@"[x] Root"];
  XCTAssertEqualObjects([_taskDocument valueForKey:@"cachedMarkdown"], accepted);
  dispatch_semaphore_signal(_releaseTaskRender);
  [self waitForExpectations:@[ applied ] timeout:5];
  _taskDocument.onRenderApplied = nil;
  XCTAssertEqualObjects([_taskDocument valueForKey:@"taskListMarkdown"], accepted);
  XCTAssertTrue([[text.attributedText attribute:TaskCheckedAttribute atIndex:0 effectiveRange:NULL] boolValue]);
  XCTAssertTrue([target accessibilityActivate]);
  XCTAssertEqualObjects(_taskDocument.taskStates, (@[ @YES, @YES ]));
}

- (void)testRootTaskTapDuringPendingInsertionKeepsThePendingSource
{
  NSString *markdown = @"- [ ] Root\n\nParagraph\n\n- [ ] Nested\n\n  | value |\n  |---|\n  | 1 |\n";
  UIView *target = [self taskTargetWithMarkdown:markdown];
  NSMutableArray<EnrichedMarkdownInternalText *> *leaves = [NSMutableArray array];
  ENRMCollectViews(_taskDocument, [EnrichedMarkdownInternalText class], leaves);
  UITextView *text = leaves.firstObject.textView;
  text.frame = CGRectMake(0, 0, 320, 80);
  text.textContainer.size = text.bounds.size;
  ENRMListReviewTap *tap = ENRMListReviewTapAtCharacter(text, 0);
  tap.point = CGPointMake(1, tap.point.y);
  NSString *pending = [@"- [ ] Inserted\n\n" stringByAppendingString:markdown];
  [_taskDocument renderMarkdownContent:pending];
  [_taskDocument textTapped:tap];
  XCTAssertEqualObjects([_taskDocument valueForKey:@"cachedMarkdown"], pending);
  XCTAssertEqual(_taskDocument.taskStates.count, 0u);
  XCTAssertFalse([target accessibilityActivate]);
}

- (void)testHostedNativeListSpoilerTapRevealsBeforeLinkOrTextPress
{
  ENRMTaskEventsDocument *document = [[ENRMTaskEventsDocument alloc] initWithFrame:CGRectMake(0, 0, 320, 400)];
  document.config = [StyleConfig new];
  [document setValue:@YES forKey:@"enableTextPress"];
  [document renderMarkdownSynchronously:@"- ||[secret](https://example.com)||\n\n  | value |\n  |---|\n  | 1 |\n"];
  NSMutableArray<ENRMListContainerView *> *lists = [NSMutableArray array];
  ENRMCollectViews(document, [ENRMListContainerView class], lists);
  ENRMListContainerView *list = lists.firstObject;
  XCTAssertNotNil(list);
  if (!list)
    return;
  XCTAssertNotNil(list.createLeafView);
  list.frame = CGRectMake(0, 0, 320, [list measureHeight:320]);
  [list layoutIfNeeded];
  NSMutableArray<EnrichedMarkdownInternalText *> *leaves = [NSMutableArray array];
  ENRMCollectViews(list, [EnrichedMarkdownInternalText class], leaves);
  UITextView *text = leaves.firstObject.textView;
  NSRange secret = [text.attributedText.string rangeOfString:@"secret"];
  XCTAssertNotEqual(secret.location, NSNotFound);
  if (secret.location == NSNotFound)
    return;
  XCTAssertNotNil([text.attributedText attribute:SpoilerAttributeName atIndex:secret.location effectiveRange:NULL]);
  ENRMListReviewTap *tap = ENRMListReviewTapAtCharacter(text, secret.location);
  [document textTapped:tap];
  XCTAssertNil([text.attributedText attribute:SpoilerAttributeName atIndex:secret.location effectiveRange:NULL]);
  XCTAssertGreaterThan(CGColorGetAlpha(((UIColor *)[text.attributedText attribute:NSForegroundColorAttributeName
                                                                          atIndex:secret.location
                                                                   effectiveRange:NULL])
                                           .CGColor),
                       0);
  XCTAssertEqual(document.linkPressCount, 0u);
  XCTAssertEqual(document.textPressCount, 0u);
  [document textTapped:tap];
  XCTAssertEqual(document.linkPressCount, 1u);
}

- (void)testNativeListSpoilerTapRevealsBeforeLinkOrTextPress
{
  ENRMTaskEventsDocument *document = [[ENRMTaskEventsDocument alloc] initWithFrame:CGRectMake(0, 0, 320, 400)];
  document.config = [StyleConfig new];
  [document setValue:@YES forKey:@"enableTextPress"];
  [document renderMarkdownSynchronously:@"- ||[secret](https://example.com)||\n\n  | value |\n  |---|\n  | 1 |\n"];
  NSMutableArray<ENRMListContainerView *> *lists = [NSMutableArray array];
  ENRMCollectViews(document, [ENRMListContainerView class], lists);
  ENRMListContainerView *list = lists.firstObject;
  XCTAssertNotNil(list);
  if (!list)
    return;
  ENRMListSegment *segment = [list valueForKey:@"listSegment"];
  list = [[ENRMListContainerView alloc] initWithConfig:document.config];
  list.onLinkPress = ^(NSString *url) { document.linkPressCount++; };
  list.onTextPress = ^(NSInteger index, NSString *text) { document.textPressCount++; };
  [list applyListSegment:segment];
  XCTAssertNil(list.createLeafView);
  list.frame = CGRectMake(0, 0, 320, [list measureHeight:320]);
  [list layoutIfNeeded];
  NSMutableArray<EnrichedMarkdownInternalText *> *leaves = [NSMutableArray array];
  ENRMCollectViews(list, [EnrichedMarkdownInternalText class], leaves);
  UITextView *text = leaves.firstObject.textView;
  NSRange secret = [text.attributedText.string rangeOfString:@"secret"];
  XCTAssertNotEqual(secret.location, NSNotFound);
  if (secret.location == NSNotFound)
    return;
  XCTAssertNotNil([text.attributedText attribute:SpoilerAttributeName atIndex:secret.location effectiveRange:NULL]);
  ENRMListReviewTap *tap = ENRMListReviewTapAtCharacter(text, secret.location);
  [list textTapped:tap];
  XCTAssertNil([text.attributedText attribute:SpoilerAttributeName atIndex:secret.location effectiveRange:NULL]);
  XCTAssertGreaterThan(CGColorGetAlpha(((UIColor *)[text.attributedText attribute:NSForegroundColorAttributeName
                                                                          atIndex:secret.location
                                                                   effectiveRange:NULL])
                                           .CGColor),
                       0);
  XCTAssertEqual(document.linkPressCount, 0u);
  XCTAssertEqual(document.textPressCount, 0u);
  [list textTapped:tap];
  XCTAssertEqual(document.linkPressCount, 1u);
}

- (void)testEmptyItemKeepsItsMarkerAndMatchesViewFreeHeight
{
  for (NSNumber *rtl in @[ @NO, @YES ]) {
    StyleConfig *config = [StyleConfig new];
    [config setListStyleFontSize:18];
    NSString *markdown = @"1.\n2. Body\n\n   | a | b |\n   |---|---|\n   | 1 | 2 |\n";
    MarkdownASTNode *ast = [[[ENRMMarkdownParser alloc] init] parseMarkdown:markdown
                                                                      flags:[ENRMMd4cFlags defaultFlags]
                                                                      isGFM:YES];
    ENRMListSegment *segment =
        ENRMRenderSegmentsFromAST(ast, config, NO, YES, 0, NSLineBreakStrategyNone, NO, 0).firstObject.listSegment;
    XCTAssertNotNil(segment);
    if (!segment)
      return;
    segment.writingDirectionMode = rtl.boolValue ? ENRMWritingDirectionModeRTL : ENRMWritingDirectionModeLTR;
    ENRMListContainerView *list = [[ENRMListContainerView alloc] initWithConfig:config];
    [list applyListSegment:segment];
    CGFloat height = [list measureHeight:320];
    list.frame = CGRectMake(0, 0, 320, height);
    [list layoutIfNeeded];
    ENRMContainerNodeView *empty = (ENRMContainerNodeView *)list.segmentViews.firstObject;
    XCTAssertEqual(empty.segmentViews.count, 0u);
    XCTAssertGreaterThanOrEqual(empty.bounds.size.height, UIFontLineHeight(config.listStyleFont));
    UIView *marker = [empty valueForKey:@"markerView"];
    XCTAssertFalse(CGRectIsEmpty(marker.bounds));
    CGFloat measured = [ENRMListContainerView measureListSegment:segment
                                                          config:config
                                                           width:320
                                                pointScaleFactor:UIScreen.mainScreen.scale
                                                allowFontScaling:YES
                                               lineBreakStrategy:NSLineBreakStrategyNone
                                                      wrapCursor:nil
                                                    slotMeasurer:nil
                                                          origin:CGPointZero];
    XCTAssertEqualWithAccuracy(height, measured, 1);
  }
}

- (void)testMarkerBitmapSizeDoesNotGrowWithItsItem
{
  for (NSNumber *variant in @[ @0, @1, @2, @3, @4, @5 ]) {
    NSInteger shape = variant.integerValue % 3;
    BOOL rightToLeft = variant.integerValue >= 3;
    MarkdownASTNode *item = ENRMTestNode(MarkdownNodeTypeListItem, @[
      ENRMTestParagraph([@"" stringByPaddingToLength:20000 withString:@"long content " startingAtIndex:0]),
      ENRMTestTable()
    ]);
    item.attributes[@"isTask"] = shape == 2 ? @"true" : @"false";
    MarkdownASTNode *list =
        ENRMTestNode(shape == 1 ? MarkdownNodeTypeOrderedList : MarkdownNodeTypeUnorderedList, @[ item ]);
    list.attributes[@"start"] = @"12345";
    StyleConfig *config = [StyleConfig new];
    [config setListStyleFontSize:18];
    [config setListStyleBulletSize:6];
    [config setListStyleBulletColor:UIColor.blackColor];
    [config setListStyleMarkerColor:UIColor.blackColor];
    [config setTaskListCheckboxSize:16];
    [config setTaskListBorderColor:UIColor.blackColor];
    ENRMRenderedSegment *segment = ENRMRenderSegmentsFromAST(ENRMTestNode(MarkdownNodeTypeDocument, @[ list ]), config,
                                                             NO, YES, 0, NSLineBreakStrategyNone, NO, 0)
                                       .firstObject;
    ENRMApplySegmentWritingDirection(@[ segment ],
                                     rightToLeft ? ENRMWritingDirectionModeRTL : ENRMWritingDirectionModeLTR,
                                     NSWritingDirectionLeftToRight);
    ENRMListContainerView *view = [[ENRMListContainerView alloc] initWithConfig:config];
    [view applyListSegment:segment.listSegment];
    view.frame = CGRectMake(0, 0, 360, [view measureHeight:360]);
    [view layoutIfNeeded];
    XCTAssertGreaterThan(view.bounds.size.height, 1000);
    NSMutableArray<UIView *> *owners = [NSMutableArray array];
    ENRMCollectBitmapOwners(view, owners);
    XCTAssertEqual(owners.count, 2u);
    for (UIView *owner in owners) {
      XCTAssertGreaterThan(owner.bounds.size.height, 0);
      XCTAssertLessThan(owner.bounds.size.height, 128, @"%@", owner);
    }
    UIView *itemView = view.segmentViews.firstObject;
    UIView *markerView = [itemView valueForKey:@"markerView"];
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(360, 128)
                                                                               format:format];
    UIImage *expected = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
      [UIColor.whiteColor setFill];
      UIRectFill(CGRectMake(0, 0, 360, 128));
      ListMarkerDrawer *drawer = [itemView valueForKey:@"markerDrawer"];
      [drawer drawMarker:[itemView valueForKey:@"marker"]
               boundaryX:[[itemView valueForKey:@"markerBoundary"] doubleValue]
               baselineY:[[itemView valueForKey:@"markerBaseline"] doubleValue]
                    font:config.listStyleFont
                   isRTL:rightToLeft];
    }];
    UIImage *blank = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
      [UIColor.whiteColor setFill];
      UIRectFill(CGRectMake(0, 0, 360, 128));
    }];
    XCTAssertNotEqualObjects(UIImagePNGRepresentation(expected), UIImagePNGRepresentation(blank));
    UIImage *actual = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
      [UIColor.whiteColor setFill];
      UIRectFill(CGRectMake(0, 0, 360, 128));
      CGContextTranslateCTM(context.CGContext, markerView.frame.origin.x, markerView.frame.origin.y);
      CGContextClipToRect(context.CGContext, markerView.bounds);
      [markerView drawRect:markerView.bounds];
    }];
    XCTAssertEqualObjects(UIImagePNGRepresentation(actual), UIImagePNGRepresentation(expected), @"variant %@", variant);
  }
}

- (void)testListForwardsChangedAccessibilityLabelsToCodeAndMath
{
  MarkdownASTNode *code = ENRMTestNode(MarkdownNodeTypeCodeBlock, @[]);
  code.content = @"const x = 1;";
  NSMutableArray *children = [NSMutableArray arrayWithArray:@[ ENRMTestTable(), code ]];
#if ENRICHED_MARKDOWN_MATH
  MarkdownASTNode *math = ENRMTestNode(MarkdownNodeTypeLatexMathDisplay, @[]);
  math.content = @"x";
  [children addObject:math];
#endif
  MarkdownASTNode *document = ENRMTestNode(
      MarkdownNodeTypeDocument,
      @[ ENRMTestNode(MarkdownNodeTypeUnorderedList, @[ ENRMTestNode(MarkdownNodeTypeListItem, children) ]) ]);
  StyleConfig *config = [StyleConfig new];
  ENRMRenderedSegment *segment =
      ENRMRenderSegmentsFromAST(document, config, NO, YES, 0, NSLineBreakStrategyNone, NO, 0).firstObject;
  ENRMListContainerView *list = [[ENRMListContainerView alloc] initWithConfig:config];
  list.accessibilityLabels = [ENRMAccessibilityLabels new];
  [list applyListSegment:segment.listSegment];
  ENRMAccessibilityLabels *labels = [ENRMAccessibilityLabels new];
  labels.codeBlockWrap = @"Wrap updated";
  labels.mathEquation = @"Equation updated: {latex}";
  NSMutableArray<ENRMCodeBlockContainerView *> *codes = [NSMutableArray array];
  ENRMCollectViews(list, [ENRMCodeBlockContainerView class], codes);
  XCTAssertEqual(codes.count, 1u);
  codes.firstObject.showsWrapButton = YES;
  list.accessibilityLabels = labels;
  XCTAssertEqual(codes.firstObject.accessibilityLabels, labels);
  XCTAssertTrue([[codes.firstObject.accessibilityCustomActions valueForKey:@"name"] containsObject:@"Wrap updated"]);
#if ENRICHED_MARKDOWN_MATH
  NSMutableArray<ENRMMathContainerView *> *maths = [NSMutableArray array];
  ENRMCollectViews(list, [ENRMMathContainerView class], maths);
  XCTAssertEqual(maths.count, 1u);
  XCTAssertEqual(maths.firstObject.accessibilityLabels, labels);
  XCTAssertEqualObjects(maths.firstObject.accessibilityLabel, @"Equation updated: x");
#endif
}

- (void)testNestedTableKeepsItsNativeSegmentAndListTextMetadata
{
  MarkdownASTNode *table = ENRMTestNode(MarkdownNodeTypeTable, @[]);
  MarkdownASTNode *item =
      ENRMTestNode(MarkdownNodeTypeListItem, @[ ENRMTestParagraph(@"Before"), table, ENRMTestParagraph(@"After") ]);
  MarkdownASTNode *list = ENRMTestNode(MarkdownNodeTypeOrderedList, @[ item ]);
  list.attributes[@"start"] = @"7";
  MarkdownASTNode *document = ENRMTestNode(MarkdownNodeTypeDocument, @[ list ]);
  StyleConfig *config = [StyleConfig new];
  NSArray<ENRMRenderedSegment *> *root =
      ENRMRenderSegmentsFromAST(document, config, NO, YES, 0, NSLineBreakStrategyNone, NO, 0);
  XCTAssertEqual(root.count, 1u);
  XCTAssertEqual(root.firstObject.kind, ENRMSegmentKindList);
  ENRMListMarkerDescriptor *marker = [ENRMListMarkerDescriptor new];
  marker.listType = ListTypeOrdered;
  marker.number = 7;
  NSArray<ENRMRenderedSegment *> *body =
      ENRMRenderListItemSegments(item, config, root.firstObject.listSegment, marker, YES, NSLineBreakStrategyNone);
  XCTAssertEqual(body.count, 3u);
  XCTAssertEqual(body[1].kind, ENRMSegmentKindTable);
  XCTAssertEqual(body[1].tableSegment.tableNode, table);
  for (ENRMRenderedSegment *segment in @[ body[0], body[2] ]) {
    NSAttributedString *text = segment.textResult.attributedText;
    XCTAssertEqualObjects([text attribute:ListItemNumberAttribute atIndex:0 effectiveRange:NULL], @7);
    XCTAssertNil([text attribute:ListItemMarkerStartAttribute atIndex:0 effectiveRange:NULL]);
    XCTAssertEqual(segment.textResult.context.listItemRanges.count, 1u);
  }
}

- (void)testOrdinaryListsKeepTheirTextRenderer
{
  MarkdownASTNode *item = ENRMTestNode(MarkdownNodeTypeListItem, @[ ENRMTestParagraph(@"Plain item") ]);
  MarkdownASTNode *list = ENRMTestNode(MarkdownNodeTypeUnorderedList, @[ item ]);
  MarkdownASTNode *document = ENRMTestNode(MarkdownNodeTypeDocument, @[ list ]);
  NSArray<ENRMRenderedSegment *> *segments =
      ENRMRenderSegmentsFromAST(document, [StyleConfig new], NO, YES, 0, NSLineBreakStrategyNone, NO, 0);
  XCTAssertEqual(segments.firstObject.kind, ENRMSegmentKindText);
}

- (void)testListBodyUsesOneFontScale
{
  StyleConfig *config = [StyleConfig new];
  [config setListStyleFontSize:18];
  [config setListStyleLineHeight:26];
  [config setFontScaleMultiplier:1.5];
  StyleConfig *body = [config configForListItemBody];
  XCTAssertEqualWithAccuracy(body.paragraphFontSize, config.listStyleFontSize, 0.01);
  XCTAssertEqualWithAccuracy(body.paragraphLineHeight, config.listStyleLineHeight, 0.01);
}

- (void)testNativeLayoutAndViewFreeHeightAgreeForNestedTableLists
{
  StyleConfig *config = [StyleConfig new];
  [config setListStyleFontSize:18];
  [config setListStyleMarginLeft:32];
  [config setListStyleItemSpacing:8];
  [config setTableFontSize:16];
  [config setTableCellPaddingVertical:12];
  [config setTableCellPaddingHorizontal:12];
  [config setTableBorderWidth:1];
  for (NSInteger scenario = 0; scenario < 12; scenario++) {
    NSInteger shape = scenario % 4;
    BOOL rtl = scenario >= 8;
    [config setFontScaleMultiplier:scenario >= 4 ? 1.7 : 1];
    MarkdownASTNode *table = ENRMTestTable();
    MarkdownASTNode *block = shape == 1   ? ENRMTestNode(MarkdownNodeTypeUnorderedList,
                                                         @[ ENRMTestNode(MarkdownNodeTypeListItem, @[ table ]) ])
                             : shape == 2 ? ENRMTestNode(MarkdownNodeTypeBlockquote, @[ table ])
                                          : table;
    NSArray *children = shape == 3
                            ? @[ block, ENRMTestParagraph(@"After") ]
                            : @[ ENRMTestParagraph(rtl ? @"أصل" : @"Before"), block, ENRMTestParagraph(@"After") ];
    MarkdownASTNode *list = ENRMTestNode(MarkdownNodeTypeOrderedList, @[
      ENRMTestNode(MarkdownNodeTypeListItem, children),
      ENRMTestNode(MarkdownNodeTypeListItem, @[ ENRMTestParagraph(@"Next") ])
    ]);
    list.attributes[@"start"] = @"999";
    ENRMListSegment *segment = ENRMRenderSegmentsFromAST(ENRMTestNode(MarkdownNodeTypeDocument, @[ list ]), config, NO,
                                                         YES, 0, NSLineBreakStrategyNone, NO, 0)
                                   .firstObject.listSegment;
    ENRMListContainerView *view = [[ENRMListContainerView alloc] initWithConfig:config];
    [view applyListSegment:segment];
    ENRMContainerNodeView *bodyView = (ENRMContainerNodeView *)view.segmentViews.firstObject;
    XCTAssertNotNil(bodyView.segmentViewRegistry);
    XCTAssertGreaterThan(bodyView.segmentViews.count, 0u, @"body nodes %@", list.children.firstObject.children);
    CGFloat height = [view measureHeight:360];
    CGFloat measured = [ENRMListContainerView measureListSegment:segment
                                                          config:config
                                                           width:360
                                                pointScaleFactor:UIScreen.mainScreen.scale
                                                allowFontScaling:YES
                                               lineBreakStrategy:NSLineBreakStrategyNone
                                                      wrapCursor:nil
                                                    slotMeasurer:nil
                                                          origin:CGPointZero];
    XCTAssertGreaterThan(height, 0);
    XCTAssertEqualWithAccuracy(height, measured, 1, @"shape %ld", (long)shape);
    view.frame = CGRectMake(0, 0, 360, height);
    [view layoutIfNeeded];
    NSMutableArray *tables = [NSMutableArray array];
    ENRMCollectViews(view, [TableContainerView class], tables);
    XCTAssertEqual(tables.count, 1u);
    XCTAssertGreaterThan(((UIView *)tables.firstObject).bounds.size.height, 0);
    ENRMContainerNodeView *first = (ENRMContainerNodeView *)view.segmentViews.firstObject;
    XCTAssertGreaterThan(rtl && shape != 3 ? first.contentInsets.right : first.contentInsets.left, 0);
    [view applyListSegment:segment];
    XCTAssertEqual(view.segmentViews.firstObject, first);
  }
}

- (void)testNativeTaskUsesGlobalIndexAndLiveToggleGate
{
  for (NSString *label in @[ @"Task", @"Task\uFFFC", @"Read docs", @"Read docs\uFFFC", @"" ]) {
    StyleConfig *config = [StyleConfig new];
    MarkdownASTNode *paragraph = ENRMTestParagraph(@"Task");
    if ([label hasPrefix:@"Read docs"]) {
      MarkdownASTNode *linkText = ENRMTestNode(MarkdownNodeTypeText, @[]);
      linkText.content = @"docs";
      MarkdownASTNode *link = ENRMTestNode(MarkdownNodeTypeLink, @[ linkText ]);
      link.attributes[@"url"] = @"https://example.com/docs";
      paragraph = ENRMTestParagraph(@"  Read ");
      [paragraph.children addObject:link];
      LinkVariantConfig *variant = [LinkVariantConfig new];
      variant.pattern = @"^https://example\\.com/";
      variant.pill = [LinkPillConfig new];
      [config setLinkVariants:@[ variant ]];
    }
    if ([label containsString:@"\uFFFC"]) {
      MarkdownASTNode *image = ENRMTestNode(MarkdownNodeTypeImage, @[]);
      image.attributes[@"url"] = @"file:///task-icon.png";
      [paragraph.children addObject:image];
    }
    NSArray *children = label.length > 0 ? @[ paragraph, ENRMTestParagraph(@"More detail"), ENRMTestTable() ]
                                         : @[ ENRMTestTable(), ENRMTestParagraph(@"Details") ];
    MarkdownASTNode *item = ENRMTestNode(MarkdownNodeTypeListItem, children);
    item.attributes[@"isTask"] = @"true";
    ENRMListSegment *segment = [ENRMListSegment new];
    segment.node = ENRMTestNode(MarkdownNodeTypeUnorderedList, @[ item ]);
    segment.taskIndexOffset = 3;
    ENRMListContainerView *view = [[ENRMListContainerView alloc] initWithConfig:config];
    __block NSInteger calledIndex = -1;
    __block BOOL checked = NO;
    __block NSString *eventText = nil;
    view.onTaskListItemPress = ^BOOL(NSInteger index, BOOL state, NSString *text) {
      calledIndex = index;
      checked = state;
      eventText = text;
      return YES;
    };
    [view applyListSegment:segment];
    if ([label hasPrefix:@"Read docs"]) {
      ENRMContainerNodeView *itemView = (ENRMContainerNodeView *)view.segmentViews.firstObject;
      EnrichedMarkdownInternalText *leaf = (EnrichedMarkdownInternalText *)itemView.segmentViews.firstObject;
      XCTAssertTrue([leaf.textView.attributedText.string containsString:@"Read \uFFFC"]);
    }
    UIView *target = ((ENRMContainerNodeView *)view.segmentViews.firstObject).accessibilityElements.firstObject;
    XCTAssertEqualObjects(target.accessibilityLabel, label);
    view.dynamicProps.enableTaskListItemToggle = NO;
    XCTAssertTrue((target.accessibilityTraits & UIAccessibilityTraitNotEnabled) != 0);
    [target accessibilityActivate];
    XCTAssertEqual(calledIndex, -1);
    view.dynamicProps.enableTaskListItemToggle = YES;
    XCTAssertFalse((target.accessibilityTraits & UIAccessibilityTraitNotEnabled) != 0);
    [target accessibilityActivate];
    XCTAssertEqual(calledIndex, 3);
    XCTAssertTrue(checked);
    XCTAssertEqualObjects(eventText, label);
  }
}

- (void)testTaskOffsetIncludesEarlierTextSegmentsAndNestedLists
{
  MarkdownASTNode *before = ENRMTestNode(MarkdownNodeTypeListItem, @[ ENRMTestParagraph(@"Earlier task") ]);
  before.attributes[@"isTask"] = @"true";
  MarkdownASTNode *task = ENRMTestNode(MarkdownNodeTypeListItem, @[ ENRMTestTable() ]);
  task.attributes[@"isTask"] = @"true";
  MarkdownASTNode *list = ENRMTestNode(MarkdownNodeTypeOrderedList, @[ task ]);
  MarkdownASTNode *document =
      ENRMTestNode(MarkdownNodeTypeDocument, @[ ENRMTestNode(MarkdownNodeTypeUnorderedList, @[ before ]), list ]);
  NSArray<ENRMRenderedSegment *> *segments =
      ENRMRenderSegmentsFromAST(document, [StyleConfig new], NO, YES, 0, NSLineBreakStrategyNone, NO, 0);
  XCTAssertEqual(segments.count, 2u);
  XCTAssertEqual(segments[1].listSegment.taskIndexOffset, 1);
}

- (void)testNestedLeavesUseHostCreationAndUpdates
{
  StyleConfig *config = [StyleConfig new];
  MarkdownASTNode *paragraph = ENRMTestParagraph(@"Before");
  ENRMListSegment *segment = [ENRMListSegment new];
  segment.node = ENRMTestNode(MarkdownNodeTypeUnorderedList,
                              @[ ENRMTestNode(MarkdownNodeTypeListItem, @[ paragraph, ENRMTestTable() ]) ]);
  ENRMListContainerView *view = [[ENRMListContainerView alloc] initWithConfig:config];
  __block NSInteger created = 0;
  __block NSInteger updated = 0;
  view.createLeafView = ^UIView *(ENRMRenderedSegment *part, CGFloat width) {
    if (part.kind != ENRMSegmentKindText)
      return nil;
    created++;
    EnrichedMarkdownInternalText *text = [[EnrichedMarkdownInternalText alloc] initWithConfig:config];
    text.textView.selectable = NO;
    [text applyAttributedText:part.textResult.attributedText context:part.textResult.context];
    return text;
  };
  view.updateLeafView = ^BOOL(UIView *child, ENRMRenderedSegment *part) {
    if (part.kind != ENRMSegmentKindText)
      return NO;
    updated++;
    [(EnrichedMarkdownInternalText *)child applyAttributedText:part.textResult.attributedText
                                                       context:part.textResult.context];
    return YES;
  };
  [view applyListSegment:segment];
  XCTAssertEqual(created, 1);
  EnrichedMarkdownInternalText *text =
      (EnrichedMarkdownInternalText *)((ENRMContainerNodeView *)view.segmentViews.firstObject).segmentViews.firstObject;
  XCTAssertFalse(text.textView.selectable);
  segment.node =
      ENRMTestNode(MarkdownNodeTypeUnorderedList,
                   @[ ENRMTestNode(MarkdownNodeTypeListItem, @[ ENRMTestParagraph(@"Updated"), ENRMTestTable() ]) ]);
  [view applyListSegment:segment];
  XCTAssertEqual(updated, 1);
  XCTAssertEqualObjects(text.textView.text, @"Updated");
}

- (void)testAttachmentFirstItemKeepsTheTextBaselineWhenASiblingContainsATable
{
  StyleConfig *config = [StyleConfig new];
  ENRMListSegment *segment = [ENRMListSegment new];
  segment.node = ENRMTestNode(MarkdownNodeTypeUnorderedList, @[
    ENRMTestNode(MarkdownNodeTypeListItem, @[ ENRMTestParagraph(@"Attachment") ]),
    ENRMTestNode(MarkdownNodeTypeListItem, @[ ENRMTestTable() ])
  ]);
  ENRMListContainerView *view = [[ENRMListContainerView alloc] initWithConfig:config];
  NSTextAttachment *attachment = [NSTextAttachment new];
  attachment.bounds = CGRectMake(0, -12, 20, 32);
  view.createLeafView = ^UIView *(ENRMRenderedSegment *part, CGFloat width) {
    if (part.kind != ENRMSegmentKindText)
      return nil;
    EnrichedMarkdownInternalText *text = [[EnrichedMarkdownInternalText alloc] initWithConfig:config];
    NSMutableAttributedString *value = [[NSAttributedString attributedStringWithAttachment:attachment] mutableCopy];
    [value addAttribute:NSFontAttributeName value:config.listStyleFont range:NSMakeRange(0, value.length)];
    [text applyAttributedText:value context:part.textResult.context];
    return text;
  };
  [view applyListSegment:segment];
  view.frame = CGRectMake(0, 0, 320, [view measureHeight:320]);
  [view layoutIfNeeded];
  ENRMContainerNodeView *item = (ENRMContainerNodeView *)view.segmentViews.firstObject;
  [item layoutIfNeeded];
  EnrichedMarkdownInternalText *leaf = (EnrichedMarkdownInternalText *)item.segmentViews.firstObject;
  UITextView *text = leaf.textView;
  [text.layoutManager ensureLayoutForTextContainer:text.textContainer];
  CGRect line = [text.layoutManager lineFragmentRectForGlyphAtIndex:0 effectiveRange:NULL];
  CGPoint glyph = [text.layoutManager locationForGlyphAtIndex:0];
  CGFloat expected =
      leaf.frame.origin.y + text.frame.origin.y + text.textContainerInset.top + line.origin.y + glyph.y - 12;
  XCTAssertEqualWithAccuracy([item markerBaseline], expected, 0.01);
}

- (void)testExplicitWritingDirectionControlsNativeMarkerAndBody
{
  StyleConfig *config = [StyleConfig new];
  [config setListStyleFontSize:18];
  MarkdownASTNode *list =
      ENRMTestNode(MarkdownNodeTypeOrderedList,
                   @[ ENRMTestNode(MarkdownNodeTypeListItem, @[ ENRMTestParagraph(@"English"), ENRMTestTable() ]) ]);
  NSArray *rendered = ENRMRenderSegmentsFromAST(ENRMTestNode(MarkdownNodeTypeDocument, @[ list ]), config, NO, YES, 0,
                                                NSLineBreakStrategyNone, NO, 0);
  ENRMApplySegmentWritingDirection(rendered, ENRMWritingDirectionModeRTL, NSWritingDirectionLeftToRight);
  ENRMListContainerView *view = [[ENRMListContainerView alloc] initWithConfig:config];
  [view applyListSegment:((ENRMRenderedSegment *)rendered.firstObject).listSegment];
  ENRMContainerNodeView *item = (ENRMContainerNodeView *)view.segmentViews.firstObject;
  XCTAssertGreaterThan(item.contentInsets.right, 0);
  XCTAssertEqual(item.contentInsets.left, 0);
  EnrichedMarkdownInternalText *text = (EnrichedMarkdownInternalText *)item.segmentViews.firstObject;
  NSParagraphStyle *style = [text.textView.attributedText attribute:NSParagraphStyleAttributeName
                                                            atIndex:0
                                                     effectiveRange:NULL];
  XCTAssertEqual(style.baseWritingDirection, NSWritingDirectionRightToLeft);
}

- (void)testListSignatureTracksDescendantImageSourceOverrides
{
  StyleConfig *config = [StyleConfig new];
  MarkdownASTNode *image = ENRMTestNode(MarkdownNodeTypeImage, @[]);
  image.attributes[@"imageOccurrenceId"] = @"image-1";
  MarkdownASTNode *document =
      ENRMTestNode(MarkdownNodeTypeDocument,
                   @[ ENRMTestNode(MarkdownNodeTypeUnorderedList,
                                   @[ ENRMTestNode(MarkdownNodeTypeListItem, @[ ENRMTestTable(), image ]) ]) ]);
  ENRMImageSourceOverride *source = [ENRMImageSourceOverride new];
  source.uri = @"https://example.com/first.png";
  source.headers = @{};
  [config setImageSourceOverrides:@{@"image-1" : source}];
  uint64_t first =
      ENRMRenderSegmentsFromAST(document, config, NO, YES, 0, NSLineBreakStrategyNone, NO, 0).firstObject.signature;
  source.uri = @"https://example.com/second.png";
  uint64_t second =
      ENRMRenderSegmentsFromAST(document, config, NO, YES, 0, NSLineBreakStrategyNone, NO, 0).firstObject.signature;
  XCTAssertNotEqual(first, second);
}

- (void)testQuoteSignatureTracksInheritedTaskOffsetAndCheckedState
{
  MarkdownASTNode *task = ENRMTestNode(MarkdownNodeTypeListItem, @[ ENRMTestParagraph(@"Quoted") ]);
  task.attributes[@"isTask"] = @"true";
  MarkdownASTNode *quote =
      ENRMTestNode(MarkdownNodeTypeBlockquote, @[ ENRMTestNode(MarkdownNodeTypeUnorderedList, @[ task ]) ]);
  MarkdownASTNode *item = ENRMTestNode(MarkdownNodeTypeListItem, @[ ENRMTestTable(), quote ]);
  ENRMListSegment *parent = [ENRMListSegment new];
  parent.node = ENRMTestNode(MarkdownNodeTypeUnorderedList, @[ item ]);
  ENRMListMarkerDescriptor *marker = [ENRMListMarkerDescriptor new];
  marker.isTask = YES;
  marker.taskIndex = 0;
  uint64_t first = ENRMRenderListItemSegments(item, [StyleConfig new], parent, marker, YES, NSLineBreakStrategyNone)
                       .lastObject.signature;
  marker.taskIndex = 1;
  uint64_t shifted = ENRMRenderListItemSegments(item, [StyleConfig new], parent, marker, YES, NSLineBreakStrategyNone)
                         .lastObject.signature;
  XCTAssertNotEqual(first, shifted);
  marker.isChecked = YES;
  uint64_t checked = ENRMRenderListItemSegments(item, [StyleConfig new], parent, marker, YES, NSLineBreakStrategyNone)
                         .lastObject.signature;
  XCTAssertNotEqual(shifted, checked);
}
- (void)testListCopyHonorsLiveCopyLinksAsSetting
{
  MarkdownASTNode *label = ENRMTestNode(MarkdownNodeTypeText, @[]);
  label.content = @"Docs";
  MarkdownASTNode *link = ENRMTestNode(MarkdownNodeTypeLink, @[ label ]);
  link.attributes[@"url"] = @"https://example.com/docs";
  MarkdownASTNode *item =
      ENRMTestNode(MarkdownNodeTypeListItem, @[ ENRMTestNode(MarkdownNodeTypeParagraph, @[ link ]), ENRMTestTable() ]);
  MarkdownASTNode *document =
      ENRMTestNode(MarkdownNodeTypeDocument, @[ ENRMTestNode(MarkdownNodeTypeUnorderedList, @[ item ]) ]);
  StyleConfig *config = [StyleConfig new];
  ENRMRenderedSegment *segment =
      ENRMRenderSegmentsFromAST(document, config, NO, YES, 0, NSLineBreakStrategyNone, NO, 0).firstObject;
  ENRMListContainerView *view = [[ENRMListContainerView alloc] initWithConfig:config];
  [view applyListSegment:segment.listSegment];
  UIPasteboard *pasteboard = UIPasteboard.generalPasteboard;
  NSArray *originalItems = pasteboard.items;
  @try {
    for (NSNumber *enabled in @[ @NO, @YES, @NO ]) {
      [config setCopyLinksAsMarkdown:enabled.boolValue];
      [view copyPlainTextToPasteboard];
      NSString *copied = pasteboard.string;
      XCTAssertTrue([copied containsString:@"Docs"]);
      XCTAssertEqual([copied containsString:@"[Docs](https://example.com/docs)"], enabled.boolValue);
    }
  } @finally {
    pasteboard.items = originalItems;
  }
}

- (void)testNestedTaskMarkerCanvasContainsItsWholeCheckbox
{
  for (NSNumber *rtl in @[ @NO, @YES ]) {
    NSString *markdown = @"- [ ] Parent\n\n  | value |\n  |---|\n  | 1 |\n\n  - [ ] Child\n";
    StyleConfig *config = [StyleConfig new];
    [config setListStyleMarginLeft:24];
    [config setListStyleGapWidth:12];
    [config setTaskListCheckboxSize:14];
    MarkdownASTNode *ast = [[ENRMMarkdownParser new] parseMarkdown:markdown
                                                             flags:[ENRMMd4cFlags defaultFlags]
                                                             isGFM:YES];
    NSArray *segments = ENRMRenderSegmentsFromAST(ast, config, NO, YES, 0, NSLineBreakStrategyNone, NO, 0);
    ENRMApplySegmentWritingDirection(segments,
                                     rtl.boolValue ? ENRMWritingDirectionModeRTL : ENRMWritingDirectionModeLTR,
                                     NSWritingDirectionLeftToRight);
    ENRMListContainerView *view = [[ENRMListContainerView alloc] initWithConfig:config];
    [view applyListSegment:((ENRMRenderedSegment *)segments.firstObject).listSegment];
    view.frame = CGRectMake(0, 0, 320, [view measureHeight:320]);
    [view layoutIfNeeded];
    NSMutableArray<UIView *> *targets = [NSMutableArray array];
    ENRMCollectViews(view, NSClassFromString(@"ENRMListTaskTarget"), targets);
    XCTAssertEqual(targets.count, 2u);
    for (UIView *target in targets) {
      UIView *marker = [target.superview valueForKey:@"markerView"];
      CGRect checkbox = CGRectMake(target.frame.origin.x, CGRectGetMidY(target.frame) - 7, 14, 14);
      XCTAssertTrue(CGRectContainsRect(marker.frame, checkbox), @"marker %@ checkbox %@ RTL %@",
                    NSStringFromCGRect(marker.frame), NSStringFromCGRect(checkbox), rtl);
      XCTAssertLessThan(marker.bounds.size.height, 128);
    }
  }
}

- (void)testNestedListKeepsTheRootSelectionCopyMenu
{
  NSString *source = @"- Intro **bold** text\n\n  | Header |\n  |---|\n  | Cell |\n";
  EnrichedMarkdown *document = [[EnrichedMarkdown alloc] initWithFrame:CGRectMake(0, 0, 320, 240)];
  document.config = [StyleConfig new];
  [document renderMarkdownSynchronously:source];
  NSMutableArray<EnrichedMarkdownInternalText *> *leaves = [NSMutableArray array];
  ENRMCollectViews(document, EnrichedMarkdownInternalText.class, leaves);
  UITextView *text = leaves.firstObject.textView;
  BOOL supported = [text.delegate respondsToSelector:@selector(textView:editMenuForTextInRange:suggestedActions:)];
  XCTAssertTrue(supported);
  if (!supported)
    return;
  UIMenu *menu = [text.delegate textView:text
                  editMenuForTextInRange:[text.text rangeOfString:@"bold"]
                        suggestedActions:@[]];
  UIAction *copy = nil;
  NSMutableArray<UIMenuElement *> *elements = [NSMutableArray arrayWithArray:menu.children];
  while (elements.count) {
    UIMenuElement *element = elements.lastObject;
    [elements removeLastObject];
    if ([element isKindOfClass:UIMenu.class])
      [elements addObjectsFromArray:((UIMenu *)element).children];
    else if ([element isKindOfClass:UIAction.class] &&
             [((UIAction *)element).identifier isEqualToString:@"com.swmansion.enriched.markdown.copyMarkdown"])
      copy = (UIAction *)element;
  }
  XCTAssertNotNil(copy);
  if (copy) {
    UIPasteboard.generalPasteboard.string = @"before selected copy";
    UIActionHandler handler = [copy valueForKey:@"handler"];
    handler(copy);
    XCTAssertEqualObjects(UIPasteboard.generalPasteboard.string, @"- **bold**");
  }
}

@end
