#import "../../ios/input/ENRMBlockRange.h"
#import "../../ios/input/ENRMBlockStore.h"
#import "../../ios/input/ENRMInputBlockType.h"
#import "../../ios/input/ENRMInputFormatterStyle.h"
#import "../../ios/input/ENRMInputTextView.h"
#import "../../ios/utils/PasteboardUtils.h"
#import <XCTest/XCTest.h>

@protocol ENRMHorizontalRuleInput <NSObject>
- (void)setValue:(NSString *)markdown;
- (NSString *)currentMarkdown;
- (void)insertHorizontalRule;
- (void)insertText:(NSString *)text;
- (void)pasteMarkdown:(NSString *)markdown;
- (void)toggleHeading:(NSInteger)level;
- (void)toggleUnorderedList;
- (void)toggleCodeBlock;
- (nullable NSString *)markdownForSelectedRange;
- (NSString *)plainTextForSelectedRange;
- (CGSize)measureSize:(CGFloat)maxWidth;
- (BOOL)textView:(UITextView *)textView shouldChangeTextInRange:(NSRange)range replacementText:(NSString *)text;
- (void)textViewDidChange:(UITextView *)textView;
- (void)textViewDidChangeSelection:(UITextView *)textView;
@end

@interface ENRMInputHorizontalRuleTests : XCTestCase
@end

@implementation ENRMInputHorizontalRuleTests {
  UIView<ENRMHorizontalRuleInput> *_input;
  UITextView *_textView;
  ENRMBlockStore *_blockStore;
}

- (void)setUp
{
  [super setUp];
  _input = [[NSClassFromString(@"EnrichedMarkdownTextInput") alloc] initWithFrame:CGRectMake(0, 0, 320, 300)];
  _textView = [_input valueForKey:@"contentView"];
  _textView.frame = _input.bounds;
  _textView.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
  _blockStore = [_input valueForKey:@"blockStore"];
  ENRMInputFormatterStyle *style = [_input valueForKey:@"formatterStyle"];
  style.thematicBreakColor = [UIColor redColor];
  style.thematicBreakHeight = 2;
  style.thematicBreakMarginTop = 8;
  style.thematicBreakMarginBottom = 8;
}

- (NSString *)rule
{
  return [NSString stringWithCharacters:&kENRMHorizontalRulePlaceholder length:1];
}

- (NSString *)text:(NSString *)format
{
  return [format stringByReplacingOccurrencesOfString:@"|" withString:[self rule]];
}

- (NSArray<NSNumber *> *)ruleStarts
{
  NSMutableArray<NSNumber *> *starts = [NSMutableArray array];
  for (ENRMBlockRange *block in _blockStore.allRanges) {
    if (block.type == ENRMInputBlockTypeHorizontalRule) {
      [starts addObject:@(block.range.location)];
    }
  }
  return starts;
}

- (nullable ENRMBlockRange *)blockAt:(NSUInteger)location
{
  return [_blockStore blockStartingAtLocation:location];
}

- (void)select:(NSRange)range
{
  _textView.selectedRange = range;
  [_input textViewDidChangeSelection:_textView];
}

- (void)finishEdit
{
  NSInteger phase = [[[_input valueForKey:@"editSession"] valueForKey:@"phase"] integerValue];
  if (phase != 0) {
    [_input textViewDidChange:_textView];
  }
  [_input textViewDidChangeSelection:_textView];
}

- (void)typeText:(NSString *)text
{
  if ([_input textView:_textView shouldChangeTextInRange:_textView.selectedRange replacementText:text]) {
    [_textView insertText:text];
    [self finishEdit];
  }
}

- (void)pressBackspace
{
  NSRange selection = _textView.selectedRange;
  NSRange deleted = selection.length > 0 ? selection : NSMakeRange(selection.location - 1, 1);
  if ([_input textView:_textView shouldChangeTextInRange:deleted replacementText:@""]) {
    [_textView deleteBackward];
    [self finishEdit];
  }
}

- (void)pressForwardDelete
{
  NSUInteger caret = _textView.selectedRange.location;
  if ([_input textView:_textView shouldChangeTextInRange:NSMakeRange(caret, 1) replacementText:@""]) {
    [_textView.textStorage replaceCharactersInRange:NSMakeRange(caret, 1) withString:@""];
    _textView.selectedRange = NSMakeRange(caret, 0);
    [self finishEdit];
  }
}

- (void)assertCaretAt:(NSUInteger)location
{
  XCTAssertTrue(NSEqualRanges(_textView.selectedRange, NSMakeRange(location, 0)), @"caret at %@",
                NSStringFromRange(_textView.selectedRange));
}

#pragma mark - Loading and saving

- (void)testALoadedRuleIsALineHoldingOnlyItsPlaceholderAndSavesAsThreeDashes
{
  [_input setValue:@"a\n\n---\n\nb"];

  NSRange placeholder = [_textView.text rangeOfString:[self rule]];
  XCTAssertNotEqual(placeholder.location, NSNotFound);
  XCTAssertEqualObjects([self ruleStarts], @[ @(placeholder.location) ]);
  XCTAssertTrue([[_textView.textStorage attribute:NSAttachmentAttributeName
                                          atIndex:placeholder.location
                                   effectiveRange:NULL] isKindOfClass:NSClassFromString(@"ENRMInputRuleAttachment")]);
  XCTAssertEqualObjects([_input currentMarkdown], @"a\n\n---\n\nb");
}

- (void)testOtherRuleSpellingsSaveAsThreeDashes
{
  [_input setValue:@"***"];
  XCTAssertEqualObjects(_textView.text, [self rule]);
  XCTAssertEqualObjects([_input currentMarkdown], @"---");

  [_input setValue:@"___"];
  XCTAssertEqualObjects([_input currentMarkdown], @"---");
}

#pragma mark - Typing beside a rule

- (void)testTextTypedAfterARuleGoesOnANewLineBelow
{
  [_input setValue:@"---"];
  [self select:NSMakeRange(1, 0)];

  [self typeText:@"x"];

  XCTAssertEqualObjects(_textView.text, [self text:@"|\nx"]);
  XCTAssertEqualObjects([self ruleStarts], @[ @0 ]);
  XCTAssertNil([self blockAt:2]);
  [self assertCaretAt:3];
  XCTAssertEqualObjects([_input currentMarkdown], @"---\nx");
}

- (void)testTextTypedBeforeARuleGoesOnANewLineAbove
{
  [_input setValue:@"---"];
  [self select:NSMakeRange(0, 0)];

  [self typeText:@"x"];

  XCTAssertEqualObjects(_textView.text, [self text:@"x\n|"]);
  XCTAssertEqualObjects([self ruleStarts], @[ @2 ]);
  [self assertCaretAt:1];
  XCTAssertEqualObjects([_input currentMarkdown], @"x\n\n---");
}

- (void)testReturnAfterARuleAddsAnEmptyLineBelow
{
  [_input setValue:@"---"];
  [self select:NSMakeRange(1, 0)];

  [self typeText:@"\n"];

  XCTAssertEqualObjects(_textView.text, [self text:@"|\n"]);
  XCTAssertEqualObjects([self ruleStarts], @[ @0 ]);
  [self assertCaretAt:2];
}

- (void)testReturnBeforeARuleAddsAnEmptyLineAbove
{
  [_input setValue:@"---"];
  [self select:NSMakeRange(0, 0)];

  [self typeText:@"\n"];

  XCTAssertEqualObjects(_textView.text, [self text:@"\n|"]);
  XCTAssertEqualObjects([self ruleStarts], @[ @1 ]);
  [self assertCaretAt:1];
}

#pragma mark - insertHorizontalRule

- (void)testInsertOnAnEmptyLastLineMakesItTheRuleAndAddsALine
{
  [_input setValue:@"a"];
  [self select:NSMakeRange(1, 0)];
  [self typeText:@"\n"];

  [_input insertHorizontalRule];

  XCTAssertEqualObjects(_textView.text, [self text:@"a\n|\n"]);
  XCTAssertEqualObjects([self ruleStarts], @[ @2 ]);
  [self assertCaretAt:4];
}

- (void)testInsertIntoAnEmptyInput
{
  [_input insertHorizontalRule];

  XCTAssertEqualObjects(_textView.text, [self text:@"|\n"]);
  XCTAssertEqualObjects([self ruleStarts], @[ @0 ]);
  [self assertCaretAt:2];
  XCTAssertEqualObjects([_input currentMarkdown], @"---\n");
}

- (void)testInsertOnAnEmptyLineInTheMiddleMakesItTheRule
{
  [_input setValue:@"a"];
  [self select:NSMakeRange(1, 0)];
  [self typeText:@"\n"];
  [self typeText:@"\n"];
  [self typeText:@"b"];
  XCTAssertEqualObjects(_textView.text, @"a\n\nb");
  [self select:NSMakeRange(2, 0)];

  [_input insertHorizontalRule];

  XCTAssertEqualObjects(_textView.text, [self text:@"a\n|\nb"]);
  XCTAssertEqualObjects([self ruleStarts], @[ @2 ]);
  [self assertCaretAt:4];
}

- (void)testInsertAtTheStartOfALineAddsTheRuleAboveIt
{
  [_input setValue:@"- [x] ab"];
  [self select:NSMakeRange(0, 0)];

  [_input insertHorizontalRule];

  XCTAssertEqualObjects(_textView.text, [self text:@"|\nab"]);
  XCTAssertEqualObjects([self ruleStarts], @[ @0 ]);
  XCTAssertEqual([self blockAt:2].type, ENRMInputBlockTypeTaskListItem);
  XCTAssertTrue([self blockAt:2].checked);
  [self assertCaretAt:2];
}

- (void)testInsertAtTheEndOfALineAddsTheRuleAndAnEmptyLineBelow
{
  [_input setValue:@"# ab\nc"];
  [self select:NSMakeRange(2, 0)];

  [_input insertHorizontalRule];

  XCTAssertEqualObjects(_textView.text, [self text:@"ab\n|\n\nc"]);
  XCTAssertEqual([self blockAt:0].type, ENRMInputBlockTypeHeading1);
  XCTAssertEqualObjects([self ruleStarts], @[ @3 ]);
  XCTAssertNil([self blockAt:5]);
  [self assertCaretAt:5];
}

- (void)testInsertInTheMiddleOfAListItemContinuesTheItemBelowTheRule
{
  [_input setValue:@"- [x] abcd"];
  [self select:NSMakeRange(2, 0)];

  [_input insertHorizontalRule];

  XCTAssertEqualObjects(_textView.text, [self text:@"ab\n|\ncd"]);
  XCTAssertEqual([self blockAt:0].type, ENRMInputBlockTypeTaskListItem);
  XCTAssertTrue([self blockAt:0].checked);
  XCTAssertEqualObjects([self ruleStarts], @[ @3 ]);
  XCTAssertEqual([self blockAt:5].type, ENRMInputBlockTypeTaskListItem);
  XCTAssertFalse([self blockAt:5].checked);
  [self assertCaretAt:5];
}

- (void)testInsertKeepsAHeadingOnBothHalves
{
  [_input setValue:@"## abcd"];
  [self select:NSMakeRange(2, 0)];

  [_input insertHorizontalRule];

  XCTAssertEqual([self blockAt:0].type, ENRMInputBlockTypeHeading2);
  XCTAssertEqual([self blockAt:5].type, ENRMInputBlockTypeHeading2);
}

- (void)testInsertReplacesTheSelectionFirst
{
  [_input setValue:@"abcd"];
  [self select:NSMakeRange(1, 2)];

  [_input insertHorizontalRule];

  XCTAssertEqualObjects(_textView.text, [self text:@"a\n|\nd"]);
  [self assertCaretAt:4];
}

- (void)testInsertDoesNothingOnACodeLine
{
  [_input setValue:@"```\nab\n```"];
  [self select:NSMakeRange(1, 0)];

  [_input insertHorizontalRule];

  XCTAssertEqualObjects(_textView.text, @"ab");
  XCTAssertEqualObjects([self ruleStarts], @[]);
}

#pragma mark - Deleting

- (void)testBackspaceAfterThePlaceholderLeavesAnEmptyParagraphLine
{
  [_input setValue:@"a\n\n---\n\nb"];
  NSUInteger rule = [_textView.text rangeOfString:[self rule]].location;
  [self select:NSMakeRange(rule + 1, 0)];

  [self pressBackspace];

  XCTAssertEqual([_textView.text rangeOfString:[self rule]].location, NSNotFound);
  XCTAssertEqualObjects([self ruleStarts], @[]);
  XCTAssertNil([self blockAt:rule]);
}

- (void)testBackspaceAtTheStartOfTheLineBelowARuleRemovesTheRuleLine
{
  [_input setValue:@"a\n\n---\n- b"];
  NSString *before = _textView.text;
  NSUInteger rule = [before rangeOfString:[self rule]].location;
  [self select:NSMakeRange(rule + 2, 0)];

  [self pressBackspace];

  XCTAssertEqualObjects(_textView.text, [before stringByReplacingCharactersInRange:NSMakeRange(rule, 2)
                                                                        withString:@""]);
  XCTAssertEqualObjects([self ruleStarts], @[]);
  XCTAssertEqual([self blockAt:rule].type, ENRMInputBlockTypeUnorderedListItem);
  [self assertCaretAt:rule];
}

- (void)testForwardDeleteAtTheEndOfTheLineAboveARuleRemovesTheRuleLine
{
  [_input setValue:@"# a\n---\nb"];
  [self select:NSMakeRange(1, 0)];

  [self pressForwardDelete];

  XCTAssertEqualObjects(_textView.text, @"a\nb");
  XCTAssertEqual([self blockAt:0].type, ENRMInputBlockTypeHeading1);
  XCTAssertEqualObjects([self ruleStarts], @[]);
  [self assertCaretAt:1];
}

- (void)testForwardDeleteAboveARuleOnTheLastLine
{
  [_input setValue:@"a\n\n---"];
  NSUInteger rule = [_textView.text rangeOfString:[self rule]].location;
  [self select:NSMakeRange(rule - 1, 0)];

  [self pressForwardDelete];

  XCTAssertEqual([_textView.text rangeOfString:[self rule]].location, NSNotFound);
  XCTAssertEqualObjects([self ruleStarts], @[]);
}

- (void)testBackspaceAtTheStartOfARuleLineOnlyMovesTheCaretUp
{
  [_input setValue:@"# a\n---"];
  [self select:NSMakeRange(2, 0)];

  [self pressBackspace];

  XCTAssertEqualObjects(_textView.text, [self text:@"a\n|"]);
  XCTAssertEqual([self blockAt:0].type, ENRMInputBlockTypeHeading1);
  XCTAssertEqualObjects([self ruleStarts], @[ @2 ]);
  [self assertCaretAt:1];
}

- (void)testForwardDeleteAtTheEndOfARuleLineDoesNothing
{
  [_input setValue:@"---\n# b"];
  [self select:NSMakeRange(1, 0)];

  [self pressForwardDelete];

  XCTAssertEqualObjects(_textView.text, [self text:@"|\nb"]);
  XCTAssertEqual([self blockAt:2].type, ENRMInputBlockTypeHeading1);
  [self assertCaretAt:1];
}

- (void)testDeletingASelectionIntoARuleLineSplitsItOutAgain
{
  [_input setValue:@"# ab\n---\ncd"];
  XCTAssertEqualObjects(_textView.text, [self text:@"ab\n|\ncd"]);
  [self select:NSMakeRange(1, 2)];

  [self pressBackspace];

  XCTAssertEqualObjects(_textView.text, [self text:@"a\n|\ncd"]);
  XCTAssertEqualObjects([self ruleStarts], @[ @2 ]);
  XCTAssertEqualObjects([_input currentMarkdown], @"a\n\n---\ncd");
}

- (void)testDeletingASelectionThatCoversTheRuleRemovesIt
{
  [_input setValue:@"# ab\n---\ncd"];
  [self select:NSMakeRange(1, 5)];

  [self pressBackspace];

  XCTAssertEqualObjects(_textView.text, @"ad");
  XCTAssertEqualObjects([self ruleStarts], @[]);
}

#pragma mark - Paste

- (void)testPastingThreeDashesOnAnEmptyLineMakesARule
{
  [_input pasteMarkdown:@"---"];

  XCTAssertEqualObjects(_textView.text, [self rule]);
  XCTAssertEqualObjects([self ruleStarts], @[ @0 ]);
  XCTAssertEqualObjects([_input currentMarkdown], @"---");
}

- (void)testPastingThreeDashesFromAnotherAppMakesARule
{
  [UIPasteboard generalPasteboard].items = @[];
  [UIPasteboard generalPasteboard].string = @"---";

  [_textView paste:nil];

  XCTAssertEqualObjects(_textView.text, [self rule]);
  XCTAssertEqualObjects([self ruleStarts], @[ @0 ]);
  XCTAssertEqualObjects([_input currentMarkdown], @"---");
}

- (void)testPastingARuleIntoAHeadingKeepsTheHeadingOnBothHalves
{
  [_input setValue:@"# abcd"];
  [self select:NSMakeRange(2, 0)];

  [_input pasteMarkdown:@"---"];

  XCTAssertEqualObjects(_textView.text, [self text:@"ab\n|\ncd"]);
  XCTAssertEqual([self blockAt:0].type, ENRMInputBlockTypeHeading1);
  XCTAssertEqualObjects([self ruleStarts], @[ @3 ]);
  XCTAssertEqual([self blockAt:5].type, ENRMInputBlockTypeHeading1);
  [self assertCaretAt:5];
}

- (void)testInsertingARuleAtTheEndOfATickedTaskKeepsTheTaskAbove
{
  [_input setValue:@"- [x] ab"];
  [self select:NSMakeRange(2, 0)];

  [_input insertText:@"---"];

  XCTAssertEqualObjects(_textView.text, [self text:@"ab\n|"]);
  XCTAssertEqual([self blockAt:0].type, ENRMInputBlockTypeTaskListItem);
  XCTAssertTrue([self blockAt:0].checked);
  XCTAssertEqualObjects([self ruleStarts], @[ @3 ]);
}

- (void)testPastingARuleIntoATickedTaskContinuesItUnticked
{
  [_input setValue:@"- [x] abcd"];
  [self select:NSMakeRange(2, 0)];

  [_input pasteMarkdown:@"---"];

  XCTAssertEqualObjects(_textView.text, [self text:@"ab\n|\ncd"]);
  XCTAssertTrue([self blockAt:0].checked);
  XCTAssertEqual([self blockAt:5].type, ENRMInputBlockTypeTaskListItem);
  XCTAssertFalse([self blockAt:5].checked);
}

- (void)testPastingMarkdownWithRulesBetweenParagraphs
{
  [_input pasteMarkdown:@"a\n\n---\n\nb"];

  XCTAssertEqualObjects([_input currentMarkdown], @"a\n\n---\n\nb");
  XCTAssertEqual([self ruleStarts].count, 1u);
}

#pragma mark - Copy

- (void)testCopyWritesThreeDashesInBothFlavors
{
  [_input setValue:@"a\n\n---\n\nb"];
  [self select:NSMakeRange(0, _textView.text.length)];

  XCTAssertEqualObjects([_input markdownForSelectedRange], @"a\n\n---\n\nb");
  NSString *plain = [_input plainTextForSelectedRange];
  XCTAssertTrue([plain containsString:@"---"]);
  XCTAssertEqual([plain rangeOfString:[self rule]].location, NSNotFound);
}

- (void)testCopyingOnlyTheRule
{
  [_input setValue:@"a\n\n---\n\nb"];
  [self select:NSMakeRange([_textView.text rangeOfString:[self rule]].location, 1)];

  XCTAssertEqualObjects([_input markdownForSelectedRange], @"---");
  XCTAssertEqualObjects([_input plainTextForSelectedRange], @"---");
}

#pragma mark - Block toggles

- (void)testHeadingToggleOverARuleLeavesTheRule
{
  [_input setValue:@"a\n\n---\nb"];
  XCTAssertEqualObjects(_textView.text, [self text:@"a\n|\nb"]);
  [self select:NSMakeRange(0, _textView.text.length)];

  [_input toggleHeading:1];

  XCTAssertEqual([self blockAt:0].type, ENRMInputBlockTypeHeading1);
  XCTAssertEqualObjects([self ruleStarts], @[ @2 ]);
  XCTAssertEqual([self blockAt:4].type, ENRMInputBlockTypeHeading1);

  [_input toggleHeading:1];

  XCTAssertNil([self blockAt:0]);
  XCTAssertEqualObjects([self ruleStarts], @[ @2 ]);
  XCTAssertNil([self blockAt:4]);
}

- (void)testBlockTogglesOnARuleLineDoNothing
{
  [_input setValue:@"---"];
  [self select:NSMakeRange(1, 0)];

  [_input toggleUnorderedList];
  [_input toggleCodeBlock];
  [_input toggleHeading:2];

  XCTAssertEqualObjects([self ruleStarts], @[ @0 ]);
  XCTAssertEqualObjects([_input currentMarkdown], @"---");
}

#pragma mark - Drawing

- (NSArray<NSArray<NSNumber *> *> *)redRunsAtX:(CGFloat)x
{
  [_textView layoutIfNeeded];
  [_textView.layoutManager ensureLayoutForTextContainer:_textView.textContainer];
  UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
  format.scale = 2;
  format.opaque = YES;
  UIImage *image = [[[UIGraphicsImageRenderer alloc] initWithSize:_textView.bounds.size format:format]
      imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [[UIColor whiteColor] setFill];
        UIRectFill(self->_textView.bounds);
        [self->_textView.layer renderInContext:context.CGContext];
      }];
  size_t width = CGImageGetWidth(image.CGImage);
  size_t height = CGImageGetHeight(image.CGImage);
  NSMutableData *pixels = [NSMutableData dataWithLength:width * height * 4];
  CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
  CGContextRef bitmap = CGBitmapContextCreate(pixels.mutableBytes, width, height, 8, width * 4, colorSpace,
                                              (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
  CGContextDrawImage(bitmap, CGRectMake(0, 0, width, height), image.CGImage);
  CGContextRelease(bitmap);
  CGColorSpaceRelease(colorSpace);

  const uint8_t *bytes = (const uint8_t *)pixels.bytes;
  size_t column = (size_t)(x * format.scale);
  NSMutableArray *runs = [NSMutableArray array];
  NSInteger start = -1;
  for (size_t row = 0; row <= height; row++) {
    BOOL red = NO;
    if (row < height) {
      const uint8_t *pixel = bytes + (row * width + column) * 4;
      red = pixel[0] > 200 && pixel[1] < 60 && pixel[2] < 60;
    }
    if (red && start < 0) {
      start = (NSInteger)row;
    } else if (!red && start >= 0) {
      [runs addObject:@[ @(start / format.scale), @(row / format.scale) ]];
      start = -1;
    }
  }
  return runs;
}

- (void)testTheRuleIsALineAcrossTheMiddleOfItsLineBetweenItsMargins
{
  [_input setValue:@"a\n\n---\nb"];
  XCTAssertEqualObjects(_textView.text, [self text:@"a\n|\nb"]);
  NSLayoutManager *layoutManager = _textView.layoutManager;
  [layoutManager ensureLayoutForTextContainer:_textView.textContainer];
  CGRect text = [layoutManager lineFragmentRectForGlyphAtIndex:0 effectiveRange:NULL];
  CGRect rule = [layoutManager lineFragmentRectForGlyphAtIndex:[layoutManager glyphIndexForCharacterAtIndex:2]
                                                effectiveRange:NULL];
  XCTAssertEqualWithAccuracy(rule.size.height, text.size.height + 16, 0.5);

  CGFloat top = _textView.textContainerInset.top;
  CGFloat middle = top + CGRectGetMinY(rule) + 8 + text.size.height / 2;
  for (NSNumber *x in @[ @10, @160, @300 ]) {
    NSArray<NSArray<NSNumber *> *> *runs = [self redRunsAtX:x.doubleValue];
    XCTAssertEqual(runs.count, 1u, @"at x %@", x);
    if (runs.count == 1) {
      XCTAssertEqualWithAccuracy(runs[0][1].doubleValue - runs[0][0].doubleValue, 2, 0.6);
      XCTAssertEqualWithAccuracy((runs[0][0].doubleValue + runs[0][1].doubleValue) / 2, middle, 2.5);
    }
  }
}

- (void)testTheCaretBesideARuleIsOneLineTall
{
  [_input setValue:@"a\n\n---\nb"];
  [_textView.layoutManager ensureLayoutForTextContainer:_textView.textContainer];
  CGFloat line = [_textView caretRectForPosition:_textView.beginningOfDocument].size.height;
  UITextPosition *afterRule = [_textView positionFromPosition:_textView.beginningOfDocument offset:3];

  XCTAssertEqualWithAccuracy([_textView caretRectForPosition:afterRule].size.height, line, 0.5);
}

- (void)testTheMeasuredHeightCountsTheMargins
{
  [_input setValue:@"a\n\n---\nb"];
  CGFloat withRule = [_input measureSize:320].height;
  [_input setValue:@"a"];
  [self select:NSMakeRange(1, 0)];
  for (NSString *key in @[ @"\n", @"x", @"\n", @"b" ]) {
    [self typeText:key];
  }
  XCTAssertEqualObjects(_textView.text, @"a\nx\nb");
  CGFloat withText = [_input measureSize:320].height;

  XCTAssertEqualWithAccuracy(withRule, withText + 16, 1.5);
}

- (void)testARemovedRuleLeavesNoAttachmentBehind
{
  [_input setValue:@"---"];
  [self select:NSMakeRange(1, 0)];
  [self pressBackspace];
  [self typeText:@"a"];

  XCTAssertEqualObjects(_textView.text, @"a");
  XCTAssertNil([_textView.textStorage attribute:NSAttachmentAttributeName atIndex:0 effectiveRange:NULL]);
}

@end
