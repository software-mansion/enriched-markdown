#import "../../ios/input/ENRMBlockRange.h"
#import "../../ios/input/ENRMBlockStore.h"
#import "../../ios/input/ENRMFormattingRange.h"
#import "../../ios/input/ENRMFormattingStore.h"
#import "../../ios/input/ENRMInputBlockType.h"
#import "../../ios/input/ENRMInputCodeBlockDrawer.h"
#import "../../ios/input/ENRMInputFormatter.h"
#import "../../ios/input/ENRMInputFormatterStyle.h"
#import "../../ios/input/ENRMInputLayoutManager.h"
#import "../../ios/input/ENRMInputParser.h"
#import "../../ios/input/ENRMInputStyleStateBuilder.h"
#import "../../ios/input/ENRMInputTextView.h"
#import "../../ios/input/ENRMMarkdownShortcutMatcher.h"
#import "../../ios/utils/PasteboardUtils.h"
#import <XCTest/XCTest.h>

static NSArray<NSArray<NSNumber *> *> *ENRMCodeBlockTestRedRuns(UIView *view, CGFloat x)
{
  [view layoutIfNeeded];
  UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
  format.scale = 2;
  format.opaque = YES;
  UIImage *image = [[[UIGraphicsImageRenderer alloc] initWithSize:view.bounds.size format:format]
      imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [[UIColor whiteColor] setFill];
        UIRectFill(view.bounds);
        [view.layer renderInContext:context.CGContext];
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

static void ENRMCodeBlockTestApplyStyle(ENRMInputFormatterStyle *style)
{
  style.baseFont = [UIFont systemFontOfSize:16];
  style.baseTextColor = [UIColor blackColor];
  style.linkColor = [UIColor greenColor];
  style.codeBlockColor = [UIColor blueColor];
  style.codeBlockBackgroundColor = [UIColor redColor];
  style.codeBlockBorderColor = [UIColor redColor];
  style.codeBlockBorderWidth = 1;
  style.codeBlockBorderRadius = 0;
  style.codeBlockPadding = 11;
  style.codeBlockFontFamily = @"Menlo";
  style.codeBlockFontSize = 14;
}

@interface ENRMInputCodeBlockFormattingTests : XCTestCase
@end

@implementation ENRMInputCodeBlockFormattingTests {
  UITextView *_textView;
  ENRMInputLayoutManager *_layoutManager;
  ENRMInputFormatter *_formatter;
  ENRMInputFormatterStyle *_style;
}

- (void)setUp
{
  [super setUp];
  _layoutManager = [[ENRMInputLayoutManager alloc] init];
  _layoutManager.usesFontLeading = NO;
  NSTextContainer *textContainer = [[NSTextContainer alloc] initWithSize:CGSizeMake(0, CGFLOAT_MAX)];
  textContainer.widthTracksTextView = YES;
  textContainer.lineFragmentPadding = 0;
  [_layoutManager addTextContainer:textContainer];
  NSTextStorage *textStorage = [[NSTextStorage alloc] init];
  [textStorage addLayoutManager:_layoutManager];
  _textView = [[UITextView alloc] initWithFrame:CGRectMake(0, 0, 320, 480) textContainer:textContainer];
  _textView.textContainerInset = UIEdgeInsetsZero;
  _textView.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
  _textView.backgroundColor = [UIColor whiteColor];
  _formatter = [[ENRMInputFormatter alloc] init];
  _style = [[ENRMInputFormatterStyle alloc] init];
  ENRMCodeBlockTestApplyStyle(_style);
  _layoutManager.codeBlockDrawer.style = _style;
}

- (void)importMarkdown:(NSString *)markdown
{
  ENRMParseResult *parsed = [[[ENRMInputParser alloc] init] parseToPlainTextAndRanges:markdown];
  ENRMBlockStore *store = [[ENRMBlockStore alloc] init];
  [store setRanges:parsed.blockRanges];
  [store normalizeToLineBoundsInText:parsed.plainText];
  _textView.text = parsed.plainText;
  [_formatter applyFormattingRanges:parsed.formattingRanges toTextView:_textView style:_style];
  [_formatter applyBlockRanges:store.allRanges toTextView:_textView style:_style];
}

- (id)attribute:(NSAttributedStringKey)name atIndex:(NSUInteger)index
{
  return [_textView.textStorage attribute:name atIndex:index effectiveRange:NULL];
}

- (NSParagraphStyle *)paragraphStyleAtIndex:(NSUInteger)index
{
  return [self attribute:NSParagraphStyleAttributeName atIndex:index];
}

- (CGRect)lineRectAtIndex:(NSUInteger)index
{
  [_layoutManager ensureLayoutForTextContainer:_textView.textContainer];
  return [_layoutManager lineFragmentRectForGlyphAtIndex:[_layoutManager glyphIndexForCharacterAtIndex:index]
                                          effectiveRange:NULL];
}

- (void)testCodeLinesUseTheCodeFontAndColor
{
  [self importMarkdown:@"```\na\n```\nb"];
  XCTAssertEqualObjects(_textView.text, @"a\nb");

  UIFont *font = [self attribute:NSFontAttributeName atIndex:0];
  XCTAssertEqualObjects(font.fontName, @"Menlo-Regular");
  XCTAssertEqual(font.pointSize, 14);
  XCTAssertEqualObjects([self attribute:NSForegroundColorAttributeName atIndex:0], [UIColor blueColor]);
  XCTAssertEqualObjects([self attribute:ENRMBlockTypeAttributeName atIndex:0], @(ENRMInputBlockTypeCodeBlock));
  XCTAssertEqualObjects([self attribute:NSFontAttributeName atIndex:2], _style.baseFont);
  XCTAssertEqualObjects([self attribute:NSForegroundColorAttributeName atIndex:2], [UIColor blackColor]);
}

- (void)testAnUnknownFontFamilyFallsBackToAMonospacedFont
{
  _style.codeBlockFontFamily = @"No Such Family";
  [self importMarkdown:@"```\na\n```"];

  UIFont *font = [self attribute:NSFontAttributeName atIndex:0];
  XCTAssertTrue(font.fontDescriptor.symbolicTraits & UIFontDescriptorTraitMonoSpace);
  XCTAssertEqual(font.pointSize, 14);
}

- (void)testEveryCodeLineIsPaddedAtBothSidesAndTheRunAtItsTopAndBottom
{
  [self importMarkdown:@"```\na\n\nb\nc\n```\nd"];
  XCTAssertEqualObjects(_textView.text, @"a\n\nb\nc\nd");

  for (NSNumber *index in @[ @0, @2, @3, @5 ]) {
    NSParagraphStyle *paragraph = [self paragraphStyleAtIndex:index.unsignedIntegerValue];
    XCTAssertEqual(paragraph.headIndent, 12, @"index %@", index);
    XCTAssertEqual(paragraph.firstLineHeadIndent, 12, @"index %@", index);
    XCTAssertEqual(paragraph.tailIndent, -12, @"index %@", index);
  }
  XCTAssertEqual([self paragraphStyleAtIndex:7].headIndent, 0);

  CGFloat middle = [self lineRectAtIndex:3].size.height;
  XCTAssertEqualWithAccuracy([self lineRectAtIndex:0].size.height, middle + 12, 0.01);
  XCTAssertEqualWithAccuracy([self lineRectAtIndex:2].size.height, middle, 0.01);
  XCTAssertEqualWithAccuracy([self lineRectAtIndex:5].size.height, middle + 12, 0.01);
}

- (void)testTwoRunsApartEachGetTheirOwnTopAndBottom
{
  [self importMarkdown:@"```\na\n```\nb\n```\nc\n```"];
  XCTAssertEqualObjects(_textView.text, @"a\nb\nc");

  CGFloat lineHeight = UIFontLineHeight(_style.codeBlockFont);
  XCTAssertEqualWithAccuracy([self lineRectAtIndex:0].size.height, lineHeight + 24, 0.5);
  XCTAssertEqualWithAccuracy([self lineRectAtIndex:4].size.height, lineHeight + 24, 0.5);
  XCTAssertEqualWithAccuracy(CGRectGetMaxY([_layoutManager usedRectForTextContainer:_textView.textContainer]),
                             CGRectGetMaxY([self lineRectAtIndex:4]), 0.01);
}

- (void)testARunDrawsOneBoxFromItsFirstLineToItsLast
{
  [self importMarkdown:@"x\n```\na\n\nb\n```\nd"];
  XCTAssertEqualObjects(_textView.text, @"x\na\n\nb\nd");
  CGRect first = [self lineRectAtIndex:2];
  CGRect last = [self lineRectAtIndex:5];
  CGRect above = [self lineRectAtIndex:0];
  CGRect below = [self lineRectAtIndex:7];

  XCTAssertEqualWithAccuracy(CGRectGetMinY(first), CGRectGetMaxY(above), 0.5);
  XCTAssertEqualWithAccuracy(CGRectGetMaxY(last), CGRectGetMinY(below), 0.5);
  XCTAssertGreaterThan(first.size.height, [self lineRectAtIndex:4].size.height + 11);
  XCTAssertGreaterThan(last.size.height, [self lineRectAtIndex:4].size.height + 11);

  for (NSNumber *x in @[ @0.5, @6, @160, @319.5 ]) {
    NSArray<NSArray<NSNumber *> *> *box = ENRMCodeBlockTestRedRuns(_textView, x.doubleValue);
    XCTAssertEqual(box.count, 1u, @"x %@", x);
    if (box.count == 1) {
      XCTAssertEqualWithAccuracy(box[0][0].doubleValue, CGRectGetMinY(first), 0.5, @"x %@", x);
      XCTAssertEqualWithAccuracy(box[0][1].doubleValue, CGRectGetMaxY(last), 0.5, @"x %@", x);
    }
  }
}

- (void)testACodeBlockAtTheStartOfTheTextKeepsItsTopPadding
{
  [self importMarkdown:@"```\na\n```\nb"];
  CGRect first = [self lineRectAtIndex:0];
  CGRect plain = [self lineRectAtIndex:2];

  XCTAssertEqualWithAccuracy(first.size.height, UIFontLineHeight(_style.codeBlockFont) + 24, 0.5);
  NSArray<NSArray<NSNumber *> *> *box = ENRMCodeBlockTestRedRuns(_textView, 160);
  XCTAssertEqual(box.count, 1u);
  if (box.count == 1) {
    XCTAssertEqualWithAccuracy(box[0][0].doubleValue, 0, 0.5);
    XCTAssertEqualWithAccuracy(box[0][1].doubleValue, CGRectGetMinY(plain), 0.5);
  }
}

- (void)testThreeBackticksTypedAtALineStartAreACodeBlockShortcut
{
  ENRMInputBlockType type = ENRMInputBlockTypeParagraph;
  NSInteger level = -1;
  NSString *language = nil;
  ENRMMarkdownShortcutsConfig on = {};
  on.codeBlock = YES;
  XCTAssertTrue([ENRMMarkdownShortcutMatcher matchPrefix:@"```"
                                                  config:on
                                                 outType:&type
                                                outLevel:&level
                                             outLanguage:&language]);
  XCTAssertEqual(type, ENRMInputBlockTypeCodeBlock);
  XCTAssertEqual(level, 0);
  XCTAssertEqualObjects(language, @"");

  XCTAssertTrue([ENRMMarkdownShortcutMatcher matchPrefix:@"```js"
                                                  config:on
                                                 outType:&type
                                                outLevel:&level
                                             outLanguage:&language]);
  XCTAssertEqualObjects(language, @"js");

  for (NSString *prefix in @[ @"``", @"````", @"```js```" ]) {
    XCTAssertFalse([ENRMMarkdownShortcutMatcher matchPrefix:prefix
                                                     config:on
                                                    outType:&type
                                                   outLevel:&level
                                                outLanguage:&language]);
  }

  ENRMMarkdownShortcutsConfig off = {YES, YES, YES, YES, NO};
  XCTAssertFalse([ENRMMarkdownShortcutMatcher matchPrefix:@"```"
                                                   config:off
                                                  outType:&type
                                                 outLevel:&level
                                              outLanguage:&language]);
}

- (NSArray<NSString *> *)textColored:(UIColor *)color
{
  NSMutableArray<NSString *> *pieces = [NSMutableArray array];
  NSTextStorage *storage = _textView.textStorage;
  [storage enumerateAttribute:NSForegroundColorAttributeName
                      inRange:NSMakeRange(0, storage.length)
                      options:0
                   usingBlock:^(UIColor *value, NSRange range, BOOL *stop) {
                     if ([value isEqual:color]) {
                       [pieces addObject:[storage.string substringWithRange:range]];
                     }
                   }];
  return pieces;
}

- (void)setSyntaxColors
{
  [_style setCodeBlockSyntaxColor:[UIColor purpleColor] forToken:0];
  [_style setCodeBlockSyntaxColor:[UIColor orangeColor] forToken:6];
}

- (void)applyCodeLines:(NSArray<NSString *> *)languages scope:(NSRange)scope
{
  NSMutableArray<ENRMBlockRange *> *lines = [NSMutableArray array];
  NSUInteger start = 0;
  NSArray<NSString *> *texts = [_textView.text componentsSeparatedByString:@"\n"];
  for (NSUInteger i = 0; i < texts.count; i++) {
    if (![languages[i] isEqualToString:@"-"]) {
      ENRMBlockRange *line = [ENRMBlockRange rangeWithType:ENRMInputBlockTypeCodeBlock
                                                     range:NSMakeRange(start, texts[i].length)];
      line.language = languages[i];
      [lines addObject:line];
    }
    start += texts[i].length + 1;
  }
  [_formatter applyFormattingRanges:@[] toTextView:_textView style:_style scopedToRange:scope];
  [_formatter applyBlockRanges:lines toTextView:_textView style:_style scopedToRange:scope];
}

- (void)testCodeWithALanguageIsColoredByToken
{
  [self setSyntaxColors];
  [self importMarkdown:@"```js\nlet a // b\n```\nlet c\n\n```\nlet d\n```"];

  XCTAssertEqualObjects([self textColored:[UIColor purpleColor]], @[ @"let" ]);
  XCTAssertEqualObjects([self textColored:[UIColor orangeColor]], @[ @"// b" ]);
  XCTAssertEqualObjects([self textColored:[UIColor blueColor]], (@[ @" a ", @"let d" ]));
}

- (void)testAnEditRecolorsTheOtherLinesOfItsBlock
{
  [self setSyntaxColors];
  _textView.text = @"/ a\nlet b; */\nlet c";
  [self applyCodeLines:@[ @"js", @"js", @"js" ] scope:NSMakeRange(0, 20)];
  XCTAssertEqualObjects([self textColored:[UIColor orangeColor]], @[]);

  [_textView.textStorage replaceCharactersInRange:NSMakeRange(1, 0) withString:@"*"];
  [self applyCodeLines:@[ @"js", @"js", @"js" ] scope:NSMakeRange(0, 5)];

  XCTAssertEqualObjects([self textColored:[UIColor purpleColor]], @[ @"let" ]);
  XCTAssertEqualObjects([self textColored:[UIColor orangeColor]], @[ @"/* a\nlet b; */" ]);
}

- (void)testALineThatLeavesCodeLosesItsTokenColors
{
  [self setSyntaxColors];
  _textView.text = @"let a\nlet b";
  NSRange all = NSMakeRange(0, _textView.text.length);
  [self applyCodeLines:@[ @"js", @"js" ] scope:all];

  [self applyCodeLines:@[ @"js", @"-" ] scope:all];

  XCTAssertEqualObjects([self textColored:[UIColor purpleColor]], @[ @"let" ]);
  XCTAssertEqualObjects([self attribute:NSForegroundColorAttributeName atIndex:6], [UIColor blackColor]);
}

- (void)testACopiedStyleKeepsItsSyntaxColors
{
  [self setSyntaxColors];
  ENRMInputFormatterStyle *copy = [_style copy];
  [_style setCodeBlockSyntaxColor:[UIColor greenColor] forToken:0];

  XCTAssertEqualObjects([copy codeBlockSyntaxColorForToken:0], [UIColor purpleColor]);
}

@end

@protocol ENRMCodeBlockEditingInput <ENRMInputStyleStateDataSource>
- (void)setValue:(NSString *)markdown;
- (NSString *)currentMarkdown;
- (void)toggleCodeBlock;
- (void)setCodeBlockLanguage:(NSString *)language;
- (void)toggleHeading:(NSInteger)level;
- (void)toggleBlockquote;
- (void)toggleUnorderedList;
- (void)insertMention:(NSString *)displayText url:(NSString *)url;
- (void)toggleBold;
- (void)setLink:(NSString *)url;
- (void)pasteMarkdown:(NSString *)markdown;
- (nullable NSString *)markdownForSelectedRange;
- (CGSize)measureSize:(CGFloat)maxWidth;
- (BOOL)textView:(UITextView *)textView shouldChangeTextInRange:(NSRange)range replacementText:(NSString *)text;
- (void)textViewDidChange:(UITextView *)textView;
- (void)textViewDidChangeSelection:(UITextView *)textView;
@end

@interface ENRMInputCodeBlockEditingTests : XCTestCase
@end

@implementation ENRMInputCodeBlockEditingTests {
  UIView<ENRMCodeBlockEditingInput> *_input;
  UITextView *_textView;
  ENRMBlockStore *_blockStore;
  ENRMFormattingStore *_formattingStore;
}

- (void)setUp
{
  [super setUp];
  _input = [[NSClassFromString(@"EnrichedMarkdownTextInput") alloc] initWithFrame:CGRectMake(0, 0, 320, 300)];
  _textView = [_input valueForKey:@"contentView"];
  _textView.frame = _input.bounds;
  _textView.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
  _blockStore = [_input valueForKey:@"blockStore"];
  _formattingStore = [_input valueForKey:@"formattingStore"];
  ENRMCodeBlockTestApplyStyle([_input valueForKey:@"formatterStyle"]);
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
  if (selection.length == 0 && selection.location == 0) {
    [_textView deleteBackward];
    [self finishEdit];
    return;
  }
  NSRange deleted = selection.length > 0 ? selection : NSMakeRange(selection.location - 1, 1);
  if ([_input textView:_textView shouldChangeTextInRange:deleted replacementText:@""]) {
    [_textView deleteBackward];
    [self finishEdit];
  }
}

- (NSArray<NSNumber *> *)codeLineStarts
{
  NSMutableArray<NSNumber *> *starts = [NSMutableArray array];
  for (ENRMBlockRange *block in _blockStore.allRanges) {
    if (block.type == ENRMInputBlockTypeCodeBlock) {
      [starts addObject:@(block.range.location)];
    }
  }
  return starts;
}

- (id)attribute:(NSAttributedStringKey)name atIndex:(NSUInteger)index
{
  return [_textView.textStorage attribute:name atIndex:index effectiveRange:NULL];
}

#pragma mark - Toggle

- (void)testToggleTurnsEverySelectedLineIntoCodeAndBack
{
  [_input setValue:@"a\nb"];
  XCTAssertEqualObjects(_textView.text, @"a\nb");
  [self select:NSMakeRange(0, 3)];

  [_input toggleCodeBlock];
  XCTAssertEqualObjects([_input currentMarkdown], @"```\na\nb\n```");
  XCTAssertTrue([ENRMInputStyleStateBuilder snapshotAtCurrentCursor:_input].codeBlock);

  [_input toggleCodeBlock];
  XCTAssertEqualObjects([_input currentMarkdown], @"a\nb");
  XCTAssertFalse([ENRMInputStyleStateBuilder snapshotAtCurrentCursor:_input].codeBlock);
}

- (void)testToggleReplacesAHeadingAListItemAndAQuote
{
  [_input setValue:@"# h\n- i\n> q"];
  XCTAssertEqualObjects(_textView.text, @"h\ni\nq");
  [self select:NSMakeRange(0, 5)];

  [_input toggleCodeBlock];

  XCTAssertEqualObjects([_input currentMarkdown], @"```\nh\ni\nq\n```");
  ENRMInputStyleSnapshot state = [ENRMInputStyleStateBuilder snapshotAtCurrentCursor:_input];
  XCTAssertTrue(state.codeBlock);
  XCTAssertEqual(state.headingLevel, 0);
  XCTAssertFalse(state.unorderedList);
  XCTAssertFalse(state.blockquote);
}

- (void)testToggleOnASelectionThatStartsInCodeTurnsItsLinesIntoParagraphs
{
  [_input setValue:@"```\na\nb\n```\nc"];
  XCTAssertEqualObjects(_textView.text, @"a\nb\nc");
  [self select:NSMakeRange(2, 3)];

  [_input toggleCodeBlock];

  XCTAssertEqualObjects([_input currentMarkdown], @"```\na\n```\nb\nc");
}

- (void)testToggleInAnEmptyInputMakesAnEmptyCodeBlockWithCodeTypingAttributes
{
  [_input toggleCodeBlock];

  XCTAssertEqualObjects([_input currentMarkdown], @"```\n\n```");
  UIFont *font = _textView.typingAttributes[NSFontAttributeName];
  XCTAssertEqualObjects(font.fontName, @"Menlo-Regular");
  XCTAssertEqualObjects(_textView.typingAttributes[NSForegroundColorAttributeName], [UIColor blueColor]);
  NSParagraphStyle *paragraph = _textView.typingAttributes[NSParagraphStyleAttributeName];
  XCTAssertEqual(paragraph.headIndent, 12);
  XCTAssertEqual(paragraph.tailIndent, -12);

  [self typeText:@"x"];

  XCTAssertEqualObjects([_input currentMarkdown], @"```\nx\n```");
  XCTAssertEqualObjects(((UIFont *)[self attribute:NSFontAttributeName atIndex:0]).fontName, @"Menlo-Regular");
}

- (void)testThreeBackticksAndASpaceTurnAParagraphIntoACodeLine
{
  ENRMMarkdownShortcutsConfig shortcuts = {};
  shortcuts.codeBlock = YES;
  [_input setValue:[NSValue valueWithBytes:&shortcuts objCType:@encode(ENRMMarkdownShortcutsConfig)]
            forKey:@"markdownShortcutsConfig"];
  [_input setValue:@"x"];
  [self select:NSMakeRange(1, 0)];
  [self typeText:@"\n"];

  [self typeText:@"`"];
  [self typeText:@"`"];
  [self typeText:@"`"];
  XCTAssertEqualObjects(_textView.text, @"x\n```");
  [self typeText:@" "];

  XCTAssertEqualObjects(_textView.text, @"x\n");
  XCTAssertEqualObjects([self codeLineStarts], (@[ @2 ]));
  XCTAssertTrue([ENRMInputStyleStateBuilder snapshotAtCurrentCursor:_input].codeBlock);

  [self typeText:@"y"];
  XCTAssertEqualObjects([_input currentMarkdown], @"x\n```\ny\n```");
}

- (void)testAMentionIndicatorTypedOnACodeLineStartsNoMention
{
  id mentions = [_input valueForKey:@"mentionCoordinator"];
  [mentions performSelector:NSSelectorFromString(@"setIndicators:") withObject:@[ @"@" ]];
  [_input setValue:@"```\na\n```\nb"];

  [self select:NSMakeRange(1, 0)];
  [self typeText:@" @m"];
  XCTAssertFalse([[mentions valueForKey:@"isActive"] boolValue]);

  [self select:NSMakeRange(_textView.text.length, 0)];
  [self typeText:@" @m"];
  XCTAssertTrue([[mentions valueForKey:@"isActive"] boolValue]);
}

#pragma mark - Language

- (void)testTheShortcutTakesTheLanguageAfterTheBackticks
{
  ENRMMarkdownShortcutsConfig shortcuts = {};
  shortcuts.codeBlock = YES;
  [_input setValue:[NSValue valueWithBytes:&shortcuts objCType:@encode(ENRMMarkdownShortcutsConfig)]
            forKey:@"markdownShortcutsConfig"];
  [self select:NSMakeRange(0, 0)];

  for (NSString *key in @[ @"`", @"`", @"`", @"j", @"s", @" ", @"y" ]) {
    [self typeText:key];
  }

  XCTAssertEqualObjects([_input currentMarkdown], @"```js\ny\n```");
  XCTAssertTrue([ENRMInputStyleStateBuilder snapshotAtCurrentCursor:_input].codeBlockLanguage == "js");
}

- (void)testTheLanguageIsSetOnTheWholeBlockFromAnyLine
{
  [_input setValue:@"```\na\n\nb\n```\n\ntext"];
  [self select:NSMakeRange(3, 0)];

  [_input setCodeBlockLanguage:@"js"];
  XCTAssertEqualObjects([_input currentMarkdown], @"```js\na\n\nb\n```\n\ntext");
  XCTAssertTrue([ENRMInputStyleStateBuilder snapshotAtCurrentCursor:_input].codeBlockLanguage == "js");

  [_input setCodeBlockLanguage:@""];
  XCTAssertEqualObjects([_input currentMarkdown], @"```\na\n\nb\n```\n\ntext");
  XCTAssertTrue([ENRMInputStyleStateBuilder snapshotAtCurrentCursor:_input].codeBlockLanguage.empty());
}

- (void)testTheLanguageIsSetOnEverySelectedBlock
{
  [_input setValue:@"```\na\n```\n\ntext\n\n```py\nb\n```"];
  [self select:NSMakeRange(0, _textView.textStorage.length)];

  [_input setCodeBlockLanguage:@"js"];

  XCTAssertEqualObjects([_input currentMarkdown], @"```js\na\n```\n\ntext\n\n```js\nb\n```");
}

- (void)testTheLanguageOfAnEmptyBlockIsSet
{
  [self select:NSMakeRange(0, 0)];
  [_input toggleCodeBlock];

  [_input setCodeBlockLanguage:@"js"];
  [self typeText:@"a"];

  XCTAssertEqualObjects([_input currentMarkdown], @"```js\na\n```");
}

- (void)testSettingALanguageLeavesTextOutsideCodeAlone
{
  [_input setValue:@"text"];
  [self select:NSMakeRange(1, 0)];

  [_input setCodeBlockLanguage:@"js"];

  XCTAssertEqualObjects([_input currentMarkdown], @"text");
}

- (void)testTheLanguageComesBackOnExport
{
  [_input setValue:@"```js\na\nb\n```"];

  XCTAssertEqualObjects(_textView.text, @"a\nb");
  XCTAssertEqualObjects([_input currentMarkdown], @"```js\na\nb\n```");
}

- (void)testALineMadeByReturnKeepsTheLanguage
{
  [_input setValue:@"x\n```js\na\n```"];
  [self select:NSMakeRange(3, 0)];

  [self typeText:@"\n"];
  [self typeText:@"b"];

  XCTAssertEqualObjects(_textView.text, @"x\na\nb");
  for (ENRMBlockRange *block in _blockStore.allRanges) {
    XCTAssertEqualObjects(block.language, @"js");
  }
  XCTAssertEqualObjects([_input currentMarkdown], @"x\n```js\na\nb\n```");
}

- (void)testReturnAtTheStartOfACodeLineKeepsTheLanguageOnBothLines
{
  [_input setValue:@"```js\nab\n```"];
  [self select:NSMakeRange(0, 0)];

  [self typeText:@"\n"];

  XCTAssertEqualObjects(_textView.text, @"\nab");
  XCTAssertEqualObjects([self codeLineStarts], (@[ @0, @1 ]));
  XCTAssertEqualObjects([_input currentMarkdown], @"```js\n\nab\n```");
}

#pragma mark - Return

- (void)testReturnInsideACodeLineSplitsItIntoTwoCodeLines
{
  [_input setValue:@"```\nab\n```"];
  [self select:NSMakeRange(1, 0)];

  [self typeText:@"\n"];

  XCTAssertEqualObjects([_input currentMarkdown], @"```\na\nb\n```");
}

- (void)testReturnOnAnEmptyLastLineOfTheBlockEndsIt
{
  [_input setValue:@"```\na\n```"];
  [self select:NSMakeRange(1, 0)];

  [self typeText:@"\n"];
  XCTAssertEqualObjects(_textView.text, @"a\n");
  XCTAssertEqualObjects([self codeLineStarts], (@[ @0, @2 ]));
  XCTAssertTrue([ENRMInputStyleStateBuilder snapshotAtCurrentCursor:_input].codeBlock);

  [self typeText:@"\n"];
  XCTAssertEqualObjects(_textView.text, @"a\n");
  XCTAssertEqualObjects([self codeLineStarts], (@[ @0 ]));
  XCTAssertFalse([ENRMInputStyleStateBuilder snapshotAtCurrentCursor:_input].codeBlock);
  XCTAssertEqualObjects(_textView.typingAttributes[NSFontAttributeName],
                        ((ENRMInputFormatterStyle *)[_input valueForKey:@"formatterStyle"]).baseFont);

  [self typeText:@"p"];
  XCTAssertEqualObjects(_textView.text, @"a\np");
  XCTAssertEqualObjects([_input currentMarkdown], @"```\na\n```\np");
}

- (void)testReturnOnAnEmptyLineInTheMiddleOfTheBlockAddsACodeLine
{
  [_input setValue:@"```\na\n\nb\n```"];
  XCTAssertEqualObjects(_textView.text, @"a\n\nb");
  [self select:NSMakeRange(2, 0)];

  [self typeText:@"\n"];

  XCTAssertEqualObjects(_textView.text, @"a\n\n\nb");
  XCTAssertEqualObjects([self codeLineStarts], (@[ @0, @2, @3, @4 ]));
  XCTAssertEqualObjects([_input currentMarkdown], @"```\na\n\n\nb\n```");
}

#pragma mark - Backspace

- (void)testBackspaceAtTheStartOfTheFirstLineOfTheBlockMakesItAParagraph
{
  [_input setValue:@"x\n```\na\nb\n```"];
  XCTAssertEqualObjects(_textView.text, @"x\na\nb");
  [self select:NSMakeRange(2, 0)];

  XCTAssertFalse([_input textView:_textView shouldChangeTextInRange:NSMakeRange(1, 1) replacementText:@""]);

  XCTAssertEqualObjects(_textView.text, @"x\na\nb");
  XCTAssertEqualObjects([_input currentMarkdown], @"x\na\n```\nb\n```");
}

- (void)testBackspaceAtTheStartOfTheTextLeavesTheBlock
{
  [_input setValue:@"```\na\nb\n```"];
  [self select:NSMakeRange(0, 0)];

  [self pressBackspace];

  XCTAssertEqualObjects([_input currentMarkdown], @"a\n```\nb\n```");
}

- (void)testBackspaceAtTheStartOfALaterCodeLineJoinsItToTheLineAbove
{
  [_input setValue:@"```\na\nb\n```"];
  [self select:NSMakeRange(2, 0)];

  [self pressBackspace];

  XCTAssertEqualObjects(_textView.text, @"ab");
  XCTAssertEqualObjects([_input currentMarkdown], @"```\nab\n```");
}

- (void)testForwardDeleteAtTheEndOfTheLineAboveJoinsTheFirstCodeLineToIt
{
  [_input setValue:@"x\n```\na\nb\n```"];
  [self select:NSMakeRange(1, 1)];

  [self pressBackspace];

  XCTAssertEqualObjects(_textView.text, @"xa\nb");
  XCTAssertEqualObjects([_input currentMarkdown], @"xa\n```\nb\n```");
}

- (void)testAnEmptiedCodeLineStaysACodeLine
{
  [_input setValue:@"```\na\n```"];
  [self select:NSMakeRange(1, 0)];

  [self pressBackspace];

  XCTAssertEqualObjects(_textView.text, @"");
  XCTAssertEqualObjects([_input currentMarkdown], @"```\n\n```");
  XCTAssertTrue([ENRMInputStyleStateBuilder snapshotAtCurrentCursor:_input].codeBlock);
}

#pragma mark - Plain text

- (void)testToggleDropsInlineStylesAndKeepsImages
{
  [_input setValue:@"**a** *b* [c](https://x.dev) ![alt](file:///nonexistent/i.png)"];
  XCTAssertGreaterThan(_formattingStore.allRanges.count, 1u);
  [self select:NSMakeRange(0, 0)];

  [_input toggleCodeBlock];

  XCTAssertEqual(_formattingStore.allRanges.count, 1u);
  XCTAssertEqual(_formattingStore.allRanges.firstObject.type, ENRMInputStyleTypeImage);
  XCTAssertEqualObjects([_input currentMarkdown], @"```\na b c ![alt](file:///nonexistent/i.png)\n```");
  XCTAssertNil([self attribute:NSUnderlineStyleAttributeName atIndex:4]);
  XCTAssertEqualObjects([self attribute:NSForegroundColorAttributeName atIndex:4], [UIColor blueColor]);

  [_input toggleCodeBlock];
  XCTAssertEqualObjects([_input currentMarkdown], @"a b c ![alt](file:///nonexistent/i.png)");
}

- (void)testInlineStylesAndLinksDoNothingOnCodeLines
{
  [_input setValue:@"```\nab\n```"];
  [self select:NSMakeRange(0, 2)];

  [_input toggleBold];
  [_input setLink:@"https://x.dev"];
  [self select:NSMakeRange(1, 0)];
  [_input toggleBold];
  [self typeText:@"c"];

  XCTAssertEqual(_formattingStore.allRanges.count, 0u);
  XCTAssertEqualObjects([_input currentMarkdown], @"```\nacb\n```");
  XCTAssertEqualObjects(((UIFont *)[self attribute:NSFontAttributeName atIndex:1]).fontName, @"Menlo-Regular");
}

- (void)testAStyleOverASelectionWithCodeLinesTogglesOnlyTheOtherLines
{
  [_input setValue:@"p\n```\nc\n```\nq"];
  XCTAssertEqualObjects(_textView.text, @"p\nc\nq");
  [self select:NSMakeRange(0, 5)];

  [_input toggleBold];
  XCTAssertEqualObjects([_input currentMarkdown], @"**p**\n```\nc\n```\n**q**");
  XCTAssertEqual(_formattingStore.allRanges.count, 2u);

  [_input toggleBold];
  XCTAssertEqualObjects([_input currentMarkdown], @"p\n```\nc\n```\nq");
  XCTAssertEqual(_formattingStore.allRanges.count, 0u);
}

- (void)testAStyleOverASelectionWithCodeLinesIsAddedWhenOnlySomeOfTheOtherLinesHaveIt
{
  [_input setValue:@"**p**\n```\nc\n```\nq"];
  [self select:NSMakeRange(0, 5)];

  [_input toggleBold];

  XCTAssertEqualObjects([_input currentMarkdown], @"**p**\n```\nc\n```\n**q**");
}

- (void)testAStyledLineJoinedIntoACodeLineLosesItsStyles
{
  [_input setValue:@"```\na\n```\n**b**"];
  XCTAssertEqualObjects(_textView.text, @"a\nb");
  [self select:NSMakeRange(2, 0)];

  [self pressBackspace];

  XCTAssertEqualObjects(_textView.text, @"ab");
  XCTAssertEqual(_formattingStore.allRanges.count, 0u);
  XCTAssertEqualObjects([_input currentMarkdown], @"```\nab\n```");
}

- (void)testAUrlTypedOnACodeLineIsNotALink
{
  [_input setValue:@"```\na\n```"];
  [self select:NSMakeRange(1, 0)];

  [self typeText:@" https://x.dev "];

  XCTAssertEqualObjects([_input currentMarkdown], @"```\na https://x.dev \n```");
  XCTAssertNil([self attribute:NSUnderlineStyleAttributeName atIndex:4]);
  XCTAssertEqualObjects([self attribute:NSForegroundColorAttributeName atIndex:4], [UIColor blueColor]);
}

#pragma mark - Paste

- (void)testMarkdownPastedIntoACodeLineStaysAsItIsOnCodeLines
{
  [_input setValue:@"```js\nab\n```\nc"];
  [self select:NSMakeRange(1, 0)];

  [_input pasteMarkdown:@"**x**\n- y\n\n# z"];

  XCTAssertEqualObjects(_textView.text, @"a**x**\n- y\n\n# zb\nc");
  XCTAssertEqual(_formattingStore.allRanges.count, 0u);
  for (ENRMBlockRange *block in _blockStore.allRanges) {
    XCTAssertEqual(block.type, ENRMInputBlockTypeCodeBlock);
    XCTAssertEqualObjects(block.language, @"js");
  }
  XCTAssertEqualObjects([_input currentMarkdown], @"```js\na**x**\n- y\n\n# zb\n```\nc");
  XCTAssertEqual(_textView.selectedRange.location, 15u);
}

- (void)testPasteOverASelectionThatStartsInCodeReplacesItWithCodeLines
{
  [_input setValue:@"```\nab\n```\ncd"];
  XCTAssertEqualObjects(_textView.text, @"ab\ncd");
  [self select:NSMakeRange(1, 3)];

  [_input pasteMarkdown:@"1\n2"];

  XCTAssertEqualObjects(_textView.text, @"a1\n2d");
  XCTAssertEqualObjects([_input currentMarkdown], @"```\na1\n2d\n```");
}

- (void)testPasteFromThePasteboardTakesThePlainTextOnACodeLineAndTheMarkdownElsewhere
{
  [_input setValue:@"```\na\n```\nb"];
  copyItemsToPasteboard(@{kUTIPlainText : @"_p_", kENRMMarkdownPasteboardType : @"**m**"});

  [self select:NSMakeRange(1, 0)];
  [_textView paste:nil];
  XCTAssertEqualObjects(_textView.text, @"a_p_\nb");
  XCTAssertEqual(_formattingStore.allRanges.count, 0u);

  [self select:NSMakeRange(_textView.text.length, 0)];
  [_textView paste:nil];
  XCTAssertEqualObjects(_textView.text, @"a_p_\nbm");
  XCTAssertEqualObjects([_input currentMarkdown], @"```\na_p_\n```\nb**m**");
}

- (void)testPasteOutsideCodeStillReadsMarkdown
{
  [_input setValue:@"a"];
  [self select:NSMakeRange(1, 0)];

  [_input pasteMarkdown:@"**x**"];

  XCTAssertEqualObjects(_textView.text, @"ax");
  XCTAssertEqualObjects([_input currentMarkdown], @"a**x**");
}

#pragma mark - Empty last line

- (void)testAnEmptyLastCodeLineIsInsideTheBoxAndCountsInTheHeight
{
  [_input setValue:@"```\na\nb\n```"];
  CGFloat twoLines = [_input measureSize:320].height;
  [_input setValue:@"```\na\n```"];
  CGFloat oneLine = [_input measureSize:320].height;
  [self select:NSMakeRange(1, 0)];

  [self typeText:@"\n"];

  XCTAssertEqualObjects(_textView.text, @"a\n");
  XCTAssertEqualWithAccuracy([_input measureSize:320].height, twoLines, 1);
  XCTAssertGreaterThan(twoLines, oneLine + 10);

  NSLayoutManager *layoutManager = _textView.layoutManager;
  [layoutManager ensureLayoutForTextContainer:_textView.textContainer];
  CGFloat top = _textView.textContainerInset.top;
  CGRect first = [layoutManager lineFragmentRectForGlyphAtIndex:0 effectiveRange:NULL];
  CGRect extra = layoutManager.extraLineFragmentRect;
  NSArray<NSArray<NSNumber *> *> *box = ENRMCodeBlockTestRedRuns(_textView, 160);
  XCTAssertEqual(box.count, 1u);
  if (box.count == 1) {
    XCTAssertEqualWithAccuracy(box[0][0].doubleValue, top + CGRectGetMinY(first), 0.5);
    XCTAssertEqualWithAccuracy(box[0][1].doubleValue, top + CGRectGetMaxY(extra), 0.5);
  }
  XCTAssertEqualWithAccuracy(top + CGRectGetMaxY(extra), twoLines, 1);
}

- (CGRect)caretRectAtIndex:(NSUInteger)index
{
  [_textView.layoutManager ensureLayoutForTextContainer:_textView.textContainer];
  return [_textView caretRectForPosition:[_textView positionFromPosition:_textView.beginningOfDocument
                                                                  offset:(NSInteger)index]];
}

- (void)testTheCaretIsOneLineTallOnEveryCodeLine
{
  [_input setValue:@"```\na\nb\nc\n```"];
  CGFloat middle = [self caretRectAtIndex:2].size.height;
  NSLayoutManager *layoutManager = _textView.layoutManager;
  CGFloat top = _textView.textContainerInset.top;

  XCTAssertEqualWithAccuracy([self caretRectAtIndex:0].size.height, middle, 0.5);
  XCTAssertEqualWithAccuracy([self caretRectAtIndex:4].size.height, middle, 0.5);
  XCTAssertEqualWithAccuracy(CGRectGetMinY([self caretRectAtIndex:0]), top + 12, 1.5);
  XCTAssertEqualWithAccuracy(CGRectGetMinY([self caretRectAtIndex:4]),
                             top + CGRectGetMinY([layoutManager lineFragmentRectForGlyphAtIndex:4 effectiveRange:NULL]),
                             1.5);

  [self select:NSMakeRange(5, 0)];
  [self typeText:@"\n"];
  XCTAssertEqualWithAccuracy([self caretRectAtIndex:6].size.height, middle, 0.5);
  XCTAssertEqualWithAccuracy(CGRectGetMinY([self caretRectAtIndex:6]),
                             top + CGRectGetMinY(layoutManager.extraLineFragmentRect), 1.5);

  [_input setValue:@""];
  [_input toggleCodeBlock];
  XCTAssertEqualWithAccuracy([self caretRectAtIndex:0].size.height, middle, 0.5);
  XCTAssertEqualWithAccuracy(CGRectGetMinY([self caretRectAtIndex:0]), top + 12, 1.5);
}

- (void)testTheCaretOfAnEmptyCodeBlockIsBelowItsTopPadding
{
  for (NSNumber *padding in @[ @3, @11, @15 ]) {
    ENRMInputFormatterStyle *style = [_input valueForKey:@"formatterStyle"];
    style.codeBlockPadding = padding.doubleValue;
    CGFloat top = _textView.textContainerInset.top + padding.doubleValue + 1;
    [_input setValue:@"```\na\nb\nc\n```"];
    CGFloat height = [self caretRectAtIndex:2].size.height;

    [_input setValue:@""];
    [_input toggleCodeBlock];
    [self typeText:@"a"];
    [self pressBackspace];
    XCTAssertEqualWithAccuracy(CGRectGetMinY([self caretRectAtIndex:0]), top, 1.5);
    XCTAssertEqualWithAccuracy([self caretRectAtIndex:0].size.height, height, 0.5);

    [_input setValue:@"```\n\n```"];
    XCTAssertEqualWithAccuracy(CGRectGetMinY([self caretRectAtIndex:0]), top, 1.5);
    XCTAssertEqualWithAccuracy([self caretRectAtIndex:0].size.height, height, 0.5);
  }
}

- (void)testAnImportedEmptyCodeBlockHasCodeTypingAttributes
{
  [_input setValue:@"```\n\n```"];
  UIFont *font = _textView.typingAttributes[NSFontAttributeName];
  NSParagraphStyle *paragraph = _textView.typingAttributes[NSParagraphStyleAttributeName];
  XCTAssertEqualObjects(font.familyName, @"Menlo");
  XCTAssertEqual(paragraph.headIndent, 12);

  [_input setValue:@""];
  font = _textView.typingAttributes[NSFontAttributeName];
  XCTAssertNotEqualObjects(font.familyName, @"Menlo");
}

- (void)testTheBoxBehindAnEmptyLastLineHasNoBackingStore
{
  [_input setValue:@"```\na\n```"];
  [self select:NSMakeRange(1, 0)];
  [self typeText:@"\n"];

  UIView *box = _textView.subviews.firstObject;
  [box.layer layoutIfNeeded];
  [box.layer displayIfNeeded];

  XCTAssertEqualObjects(box.backgroundColor, [UIColor redColor]);
  XCTAssertNil(box.layer.contents);
}

- (NSArray<NSString *> *)lineRects
{
  NSLayoutManager *layoutManager = _textView.layoutManager;
  [layoutManager ensureLayoutForTextContainer:_textView.textContainer];
  NSMutableArray<NSString *> *rects = [NSMutableArray array];
  [layoutManager
      enumerateLineFragmentsForGlyphRange:NSMakeRange(0, layoutManager.numberOfGlyphs)
                               usingBlock:^(CGRect rect, CGRect used, NSTextContainer *container, NSRange glyphs,
                                            BOOL *stop) { [rects addObject:NSStringFromCGRect(rect)]; }];
  [rects addObject:NSStringFromCGRect(layoutManager.extraLineFragmentRect)];
  return rects;
}

- (void)testShowingAndHidingTheBoxBehindTheEmptyLastLineLeavesNoStaleLayout
{
  for (NSString *markdown in @[ @"```\na\nb\n```", @"p\n```\na\n```", @"p" ]) {
    [_input setValue:markdown];
    [self select:NSMakeRange(_textView.text.length, 0)];
    for (NSUInteger step = 0; step < 3; step++) {
      [self typeText:@"\n"];
      if (step == 1 && [markdown isEqualToString:@"p"]) {
        [_input toggleCodeBlock];
      }
      NSArray<NSString *> *rects = [self lineRects];
      [_textView.layoutManager textContainerChangedGeometry:_textView.textContainer];
      XCTAssertEqualObjects(rects, [self lineRects]);
    }
  }
}

- (void)testAnEmptyInputThatIsACodeBlockDrawsItsBox
{
  CGFloat plain = [_input measureSize:320].height;

  [_input toggleCodeBlock];

  XCTAssertEqualWithAccuracy([_input measureSize:320].height, plain + 24, 4);
  NSArray<NSArray<NSNumber *> *> *box = ENRMCodeBlockTestRedRuns(_textView, 160);
  XCTAssertEqual(box.count, 1u);
  if (box.count == 1) {
    XCTAssertGreaterThan(box[0][1].doubleValue - box[0][0].doubleValue, 24 + 14);
  }

  [_input toggleCodeBlock];
  XCTAssertEqual(ENRMCodeBlockTestRedRuns(_textView, 160).count, 0u);
  XCTAssertEqualWithAccuracy([_input measureSize:320].height, plain, 0.5);
}

#pragma mark - Keyboard

- (void)assertProseKeyboard
{
  XCTAssertEqual(_textView.autocapitalizationType, UITextAutocapitalizationTypeSentences);
  XCTAssertEqual(_textView.autocorrectionType, UITextAutocorrectionTypeDefault);
  XCTAssertEqual(_textView.spellCheckingType, UITextSpellCheckingTypeDefault);
  XCTAssertEqual(_textView.smartQuotesType, UITextSmartQuotesTypeDefault);
  XCTAssertEqual(_textView.smartDashesType, UITextSmartDashesTypeDefault);
  if (@available(iOS 17.0, *)) {
    XCTAssertEqual(_textView.inlinePredictionType, UITextInlinePredictionTypeDefault);
  }
}

- (void)assertCodeKeyboard
{
  XCTAssertEqual(_textView.autocapitalizationType, UITextAutocapitalizationTypeNone);
  XCTAssertEqual(_textView.autocorrectionType, UITextAutocorrectionTypeNo);
  XCTAssertEqual(_textView.spellCheckingType, UITextSpellCheckingTypeNo);
  XCTAssertEqual(_textView.smartQuotesType, UITextSmartQuotesTypeNo);
  XCTAssertEqual(_textView.smartDashesType, UITextSmartDashesTypeNo);
  if (@available(iOS 17.0, *)) {
    XCTAssertEqual(_textView.inlinePredictionType, UITextInlinePredictionTypeNo);
  }
}

- (void)testTheKeyboardStopsCorrectingWhileTheCaretIsOnACodeLine
{
  [_input setValue:@"a\n```\nb\n```"];
  [self select:NSMakeRange(0, 0)];
  [self assertProseKeyboard];

  [self select:NSMakeRange(2, 0)];
  [self assertCodeKeyboard];

  [self select:NSMakeRange(1, 0)];
  [self assertProseKeyboard];
}

- (void)testTheKeyboardFollowsALineThatBecomesCode
{
  [_input setValue:@"a"];
  [self select:NSMakeRange(1, 0)];

  [_input toggleCodeBlock];
  [self assertCodeKeyboard];

  [_input toggleCodeBlock];
  [self assertProseKeyboard];
}

- (void)testTheKeyboardComesBackForProseWhenReturnEndsTheBlock
{
  [_input setValue:@"```\na\n```"];
  [self select:NSMakeRange(1, 0)];

  [self typeText:@"\n"];
  [self assertCodeKeyboard];

  [self typeText:@"\n"];
  [self assertProseKeyboard];
}

- (void)testTheKeyboardFollowsTheShortcut
{
  ENRMMarkdownShortcutsConfig shortcuts = {};
  shortcuts.codeBlock = YES;
  [_input setValue:[NSValue valueWithBytes:&shortcuts objCType:@encode(ENRMMarkdownShortcutsConfig)]
            forKey:@"markdownShortcutsConfig"];
  [self select:NSMakeRange(0, 0)];

  for (NSString *key in @[ @"`", @"`", @"`", @" " ]) {
    [self typeText:key];
  }

  XCTAssertTrue([ENRMInputStyleStateBuilder snapshotAtCurrentCursor:_input].codeBlock);
  [self assertCodeKeyboard];
}

- (void)testSeveralLinesInsertedAtOnceStayInTheBlock
{
  [_input setValue:@"```js\nab\n```"];
  [self select:NSMakeRange(1, 0)];
  [self typeText:@"x\n\ny\nz"];
  XCTAssertEqualObjects([_input currentMarkdown], @"```js\nax\n\ny\nzb\n```");

  [self select:NSMakeRange(0, 3)];
  [self typeText:@"1\n2"];
  XCTAssertEqualObjects([_input currentMarkdown], @"```js\n1\n2\ny\nzb\n```");

  [_input setValue:@""];
  [_input toggleCodeBlock];
  [self typeText:@"x\ny\n"];
  XCTAssertEqualObjects([_input currentMarkdown], @"```\nx\ny\n\n```");
  XCTAssertTrue([ENRMInputStyleStateBuilder snapshotAtCurrentCursor:_input].codeBlock);

  [_input setValue:@"```\na\n```\nb"];
  [self select:NSMakeRange(1, 0)];
  [self typeText:@"x\ny"];
  XCTAssertEqualObjects([_input currentMarkdown], @"```\nax\ny\n```\nb");
}

- (void)testDeletingACodeLineWithItsLineBreakKeepsTheLineAbove
{
  for (NSString *above in @[ @"p **b**", @"# h", @"- i" ]) {
    for (NSString *below in @[ @"", @"\nq" ]) {
      NSString *markdown = [NSString stringWithFormat:@"%@\n```\nx\n```%@", above, below];
      [_input setValue:markdown];
      NSUInteger location = [_textView.text rangeOfString:@"\nx"].location;
      [self select:NSMakeRange(location, 2)];

      [self pressBackspace];

      NSString *separator = [above hasPrefix:@"-"] && below.length > 0 ? @"\n" : @"";
      NSString *expected = [NSString stringWithFormat:@"%@%@%@", above, separator, below];
      XCTAssertEqualObjects([_input currentMarkdown], expected);
    }
  }
}

- (void)testCodePastedInsideAParagraphLeavesTheParagraphAlone
{
  [_input setValue:@"**ab** [c](https://x.dev)"];
  [self select:NSMakeRange(1, 0)];

  [_input pasteMarkdown:@"```\nword\n```"];

  XCTAssertEqualObjects(_textView.text, @"awordb c");
  XCTAssertEqual(_blockStore.allRanges.count, 0u);
  XCTAssertEqual(_formattingStore.allRanges.count, 2u);

  [_input setValue:@"ab"];
  [self select:NSMakeRange(1, 0)];
  [_input pasteMarkdown:@"# x\n- y"];
  XCTAssertEqualObjects([_input currentMarkdown], @"ax\n- yb");
}

- (void)testPartOfACodeLineIsCopiedWithoutTheBlock
{
  [_input setValue:@"```js\nlet a\nb\n```"];
  [self select:NSMakeRange(4, 1)];
  XCTAssertEqualObjects([_input markdownForSelectedRange], @"a");
  [self select:NSMakeRange(0, 5)];
  XCTAssertEqualObjects([_input markdownForSelectedRange], @"```js\nlet a\n```");
  [self select:NSMakeRange(4, 3)];
  XCTAssertEqualObjects([_input markdownForSelectedRange], @"```js\na\nb\n```");
}

- (void)testToggleOverAParagraphAndALabelledBlockKeepsTheLanguage
{
  [_input setValue:@"p\n```swift\nx\n```"];
  [self select:NSMakeRange(0, 3)];

  [_input toggleCodeBlock];

  XCTAssertEqualObjects([_input currentMarkdown], @"```swift\np\nx\n```");
}

- (void)testToggleEndsAMentionOnTheLine
{
  id mentions = [_input valueForKey:@"mentionCoordinator"];
  [mentions performSelector:NSSelectorFromString(@"setIndicators:") withObject:@[ @"@" ]];
  [_input setValue:@"x"];
  [self select:NSMakeRange(1, 0)];
  [self typeText:@" @m"];
  XCTAssertTrue([[mentions valueForKey:@"isActive"] boolValue]);

  [_input toggleCodeBlock];

  XCTAssertFalse([[mentions valueForKey:@"isActive"] boolValue]);
}

- (void)testLoadingAValueEndsAMention
{
  id mentions = [_input valueForKey:@"mentionCoordinator"];
  [mentions performSelector:NSSelectorFromString(@"setIndicators:") withObject:@[ @"@" ]];
  [self typeText:@"@al"];
  XCTAssertTrue([[mentions valueForKey:@"isActive"] boolValue]);

  [_input setValue:@"```\nabc\n```"];
  [_input insertMention:@"Alice" url:@"u://1"];

  XCTAssertEqualObjects([_input currentMarkdown], @"```\nabc\n```");
}

- (void)testUrlsAreLinksAgainWhenTheirLineLeavesCode
{
  id detectors = [_input valueForKey:@"detectorPipeline"];
  NSUInteger (^linkCount)(void) = ^{ return [[detectors valueForKey:@"allTransientFormattingRanges"] count]; };
  NSArray<void (^)(void)> *toggles = @[
    ^{ [self->_input toggleCodeBlock]; },
    ^{ [self->_input toggleHeading:1]; },
    ^{ [self->_input toggleBlockquote]; },
    ^{ [self->_input toggleUnorderedList]; },
  ];
  for (void (^toggle)(void) in toggles) {
    [_input setValue:@"```\nhttps://x.dev https://y.dev\n```"];
    [self select:NSMakeRange(0, 0)];
    XCTAssertEqual(linkCount(), 0u);

    toggle();

    XCTAssertEqual(linkCount(), 2u);
  }
}

- (NSUInteger)storageEditsWhileTogglingLines:(NSUInteger)lines of:(NSString *)line toggle:(void (^)(void))toggle
{
  NSString *body = [@"" stringByPaddingToLength:lines * (line.length + 1)
                                     withString:[line stringByAppendingString:@"\n"]
                                startingAtIndex:0];
  [_input setValue:[NSString stringWithFormat:@"```\n%@```", body]];
  [self select:NSMakeRange(0, _textView.textStorage.length)];
  __block NSUInteger edits = 0;
  id observer = [NSNotificationCenter.defaultCenter addObserverForName:NSTextStorageDidProcessEditingNotification
                                                                object:_textView.textStorage
                                                                 queue:nil
                                                            usingBlock:^(NSNotification *note) { edits++; }];
  toggle();
  [NSNotificationCenter.defaultCenter removeObserver:observer];
  return edits;
}

- (void)testLinkDetectionOnLinesLeavingCodeEditsTheTextOnce
{
  NSArray<void (^)(void)> *toggles = @[
    ^{ [self->_input toggleCodeBlock]; },
    ^{ [self->_input toggleBlockquote]; },
  ];
  for (NSString *line in @[ @"let a b", @"see x.dev now" ]) {
    for (void (^toggle)(void) in toggles) {
      XCTAssertEqual([self storageEditsWhileTogglingLines:40 of:line toggle:toggle],
                     [self storageEditsWhileTogglingLines:4 of:line toggle:toggle]);
    }
  }
}

- (void)testTogglingABlockDetectsLinksOnlyOnTheLinesThatWereCode
{
  [_input setValue:@"see x.dev\n```\ny.dev\n```\nz.dev"];
  NSMutableArray<NSString *> *detected = [NSMutableArray array];
  [[_input valueForKey:@"autoLinkDetector"]
      setValue:^(NSString *text, NSString *url, NSRange range) { [detected addObject:text]; }
        forKey:@"onLinkDetected"];
  [self select:NSMakeRange(0, _textView.textStorage.length)];

  [_input toggleBlockquote];

  XCTAssertEqualObjects(detected, @[ @"y.dev" ]);
  XCTAssertEqualObjects([_input currentMarkdown], @"> see x.dev\n> [y.dev](https://y.dev)\n> z.dev");
}

- (void)testABlankFirstCodeLineIsCopiedInsideTheBlock
{
  [_input setValue:@"```js\n\na\n```"];

  [self select:NSMakeRange(0, 2)];
  XCTAssertEqualObjects([_input markdownForSelectedRange], @"```js\n\na\n```");
  [self select:NSMakeRange(1, 1)];
  XCTAssertEqualObjects([_input markdownForSelectedRange], @"```js\na\n```");
}

- (void)testToggleDropsAStyleTurnedOnAtTheCaret
{
  [self select:NSMakeRange(0, 0)];
  [_input toggleBold];
  XCTAssertTrue([ENRMInputStyleStateBuilder snapshotAtCurrentCursor:_input].bold);

  [_input toggleCodeBlock];

  ENRMInputStyleSnapshot state = [ENRMInputStyleStateBuilder snapshotAtCurrentCursor:_input];
  XCTAssertFalse(state.bold);
  XCTAssertTrue(state.codeBlock);
}

- (void)testTheCaretAtTheEndOfAWrappedLineIsTrimmedLikeTheRestOfThatLine
{
  [_input setValue:@"```\nabcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyz\n```"];
  NSLayoutManager *layoutManager = _textView.layoutManager;
  [layoutManager ensureLayoutForTextContainer:_textView.textContainer];
  CGRect firstLine = [layoutManager lineFragmentRectForGlyphAtIndex:0 effectiveRange:NULL];
  CGPoint lineEnd =
      CGPointMake(CGRectGetMaxX(_textView.bounds) - 2, _textView.textContainerInset.top + CGRectGetMidY(firstLine));

  CGRect atLineEnd = [_textView caretRectForPosition:[_textView closestPositionToPoint:lineEnd]];
  CGRect inLine = [self caretRectAtIndex:3];

  XCTAssertGreaterThan(CGRectGetMinX(atLineEnd), CGRectGetMinX(inLine));
  XCTAssertEqualWithAccuracy(CGRectGetMinY(atLineEnd), CGRectGetMinY(inLine), 0.5);
  XCTAssertEqualWithAccuracy(atLineEnd.size.height, inLine.size.height, 0.5);
}

@end
