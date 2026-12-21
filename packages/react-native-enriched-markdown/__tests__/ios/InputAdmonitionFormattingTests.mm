#import "../../ios/input/ENRMBlockEditCoordinator.h"
#import "../../ios/input/ENRMBlockRange.h"
#import "../../ios/input/ENRMBlockStore.h"
#import "../../ios/input/ENRMInputAdmonitionDrawer.h"
#import "../../ios/input/ENRMInputBlockType.h"
#import "../../ios/input/ENRMInputFormatterStyle.h"
#import "../../ios/input/ENRMInputLayoutManager.h"
#import "../../ios/input/ENRMInputStyleStateBuilder.h"
#import "../../ios/input/ENRMMarkdownShortcutMatcher.h"
#import <XCTest/XCTest.h>

typedef BOOL (^ENRMAdmonitionTestPixelMatch)(const uint8_t *pixel);

@protocol ENRMAdmonitionTestInput <ENRMInputStyleStateDataSource>
- (void)setValue:(NSString *)markdown;
- (NSString *)currentMarkdown;
- (void)toggleAdmonition:(NSString *)type;
- (void)toggleBlockquote;
- (void)toggleHeading:(NSInteger)level;
- (CGSize)measureSize:(CGFloat)maxWidth;
- (BOOL)textView:(UITextView *)textView shouldChangeTextInRange:(NSRange)range replacementText:(NSString *)text;
- (void)textViewDidChange:(UITextView *)textView;
- (void)textViewDidChangeSelection:(UITextView *)textView;
@end

@interface ENRMInputAdmonitionFormattingTests : XCTestCase
@end

@implementation ENRMInputAdmonitionFormattingTests {
  UIView<ENRMAdmonitionTestInput> *_input;
  UITextView *_textView;
  ENRMBlockStore *_blockStore;
  ENRMInputLayoutManager *_layoutManager;
  ENRMInputFormatterStyle *_style;
  ENRMAdmonitionTestPixelMatch _red;
  ENRMAdmonitionTestPixelMatch _blue;
  ENRMAdmonitionTestPixelMatch _green;
}

- (void)setUp
{
  [super setUp];
  _input = [[NSClassFromString(@"EnrichedMarkdownTextInput") alloc] initWithFrame:CGRectMake(0, 0, 320, 300)];
  _textView = [_input valueForKey:@"contentView"];
  _textView.frame = _input.bounds;
  _textView.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
  _textView.backgroundColor = [UIColor whiteColor];
  _blockStore = [_input valueForKey:@"blockStore"];
  _layoutManager = [_input valueForKey:@"layoutManager"];
  _style = [_input valueForKey:@"formatterStyle"];
  _style.baseFont = [UIFont systemFontOfSize:16];
  _style.baseTextColor = [UIColor blackColor];
  _style.blockquoteBorderColor = [UIColor grayColor];
  _style.blockquoteBorderWidth = 4;
  _style.blockquoteGapWidth = 12;
  _style.blockquoteColor = [UIColor blackColor];
  [_style setAdmonitionColor:[UIColor redColor] forKind:0];
  [_style setAdmonitionColor:[UIColor blueColor] forKind:1];
  [_style setAdmonitionTitle:@"Note" forKind:0];
  _red = ^BOOL(const uint8_t *pixel) { return pixel[0] > 200 && pixel[1] < 60 && pixel[2] < 60; };
  _blue = ^BOOL(const uint8_t *pixel) { return pixel[0] < 60 && pixel[1] < 60 && pixel[2] > 200; };
  _green = ^BOOL(const uint8_t *pixel) { return pixel[0] < 60 && pixel[1] > 200 && pixel[2] < 60; };
}

#pragma mark - Helpers

- (void)useShortcuts:(ENRMMarkdownShortcutsConfig)config
{
  [_input setValue:[NSValue valueWithBytes:&config objCType:@encode(ENRMMarkdownShortcutsConfig)]
            forKey:@"markdownShortcutsConfig"];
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

- (BOOL)typeText:(NSString *)text
{
  if (![_input textView:_textView shouldChangeTextInRange:_textView.selectedRange replacementText:text]) {
    return NO;
  }
  [_textView insertText:text];
  [self finishEdit];
  return YES;
}

- (void)typeKeys:(NSString *)keys
{
  for (NSUInteger i = 0; i < keys.length; i++) {
    [self typeText:[keys substringWithRange:NSMakeRange(i, 1)]];
  }
}

- (BOOL)pressBackspace
{
  NSRange selection = _textView.selectedRange;
  if (selection.length == 0 && selection.location == 0) {
    [_textView deleteBackward];
    [self finishEdit];
    return YES;
  }
  NSRange deleted = selection.length > 0 ? selection : NSMakeRange(selection.location - 1, 1);
  if (![_input textView:_textView shouldChangeTextInRange:deleted replacementText:@""]) {
    return NO;
  }
  [_textView deleteBackward];
  [self finishEdit];
  return YES;
}

- (ENRMInputStyleSnapshot)state
{
  return [ENRMInputStyleStateBuilder snapshotAtCurrentCursor:_input];
}

- (NSString *)lineKinds
{
  NSMutableArray<NSString *> *kinds = [NSMutableArray array];
  NSUInteger lineStart = 0;
  for (NSString *line in [_textView.text componentsSeparatedByString:@"\n"]) {
    ENRMBlockRange *block = [_blockStore blockStartingAtLocation:lineStart];
    NSString *kind = @"p";
    if (block.type == ENRMInputBlockTypeAdmonition) {
      kind = ENRMInputAdmonitionTypeName(block.level);
    } else if (block.type == ENRMInputBlockTypeBlockquote) {
      kind = @"quote";
    } else if (block != nil) {
      kind = @"other";
    }
    [kinds addObject:kind];
    lineStart += line.length + 1;
  }
  return [kinds componentsJoinedByString:@" "];
}

- (CGRect)lineRectAtIndex:(NSUInteger)index
{
  [_layoutManager ensureLayoutForTextContainer:_textView.textContainer];
  if (index >= _textView.textStorage.length) {
    return _layoutManager.extraLineFragmentRect;
  }
  return [_layoutManager lineFragmentRectForGlyphAtIndex:[_layoutManager glyphIndexForCharacterAtIndex:index]
                                          effectiveRange:NULL];
}

- (CGFloat)lineHeightAtIndex:(NSUInteger)index
{
  return [self lineRectAtIndex:index].size.height;
}

- (CGFloat)topOfLineAtIndex:(NSUInteger)index
{
  return _textView.textContainerInset.top + CGRectGetMinY([self lineRectAtIndex:index]);
}

- (CGFloat)bottomOfLineAtIndex:(NSUInteger)index
{
  return _textView.textContainerInset.top + CGRectGetMaxY([self lineRectAtIndex:index]);
}

- (CGFloat)textLeft
{
  return _textView.textContainerInset.left + _textView.textContainer.lineFragmentPadding;
}

- (CGRect)caretRectAtIndex:(NSUInteger)index
{
  [_layoutManager ensureLayoutForTextContainer:_textView.textContainer];
  return [_textView caretRectForPosition:[_textView positionFromPosition:_textView.beginningOfDocument
                                                                  offset:(NSInteger)index]];
}

- (NSData *)renderedPixelsOfWidth:(size_t *)width height:(size_t *)height scale:(CGFloat *)scale
{
  [_textView layoutIfNeeded];
  UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
  format.scale = 2;
  format.opaque = YES;
  UITextView *textView = _textView;
  UIImage *image = [[[UIGraphicsImageRenderer alloc] initWithSize:textView.bounds.size format:format]
      imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [textView.layer renderInContext:context.CGContext];
      }];
  *width = CGImageGetWidth(image.CGImage);
  *height = CGImageGetHeight(image.CGImage);
  *scale = format.scale;
  NSMutableData *pixels = [NSMutableData dataWithLength:*width * *height * 4];
  CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
  CGContextRef bitmap = CGBitmapContextCreate(pixels.mutableBytes, *width, *height, 8, *width * 4, colorSpace,
                                              (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
  CGContextDrawImage(bitmap, CGRectMake(0, 0, *width, *height), image.CGImage);
  CGContextRelease(bitmap);
  CGColorSpaceRelease(colorSpace);
  return pixels;
}

- (NSArray<NSArray<NSNumber *> *> *)rowsAtX:(CGFloat)x matching:(ENRMAdmonitionTestPixelMatch)matches
{
  size_t width = 0;
  size_t height = 0;
  CGFloat scale = 1;
  NSData *pixels = [self renderedPixelsOfWidth:&width height:&height scale:&scale];
  const uint8_t *bytes = (const uint8_t *)pixels.bytes;
  size_t column = (size_t)(x * scale);
  NSMutableArray *runs = [NSMutableArray array];
  NSInteger start = -1;
  for (size_t row = 0; row <= height; row++) {
    BOOL match = row < height && matches(bytes + (row * width + column) * 4);
    if (match && start < 0) {
      start = (NSInteger)row;
    } else if (!match && start >= 0) {
      [runs addObject:@[ @(start / scale), @(row / scale) ]];
      start = -1;
    }
  }
  return runs;
}

- (NSUInteger)countOfPixelsIn:(CGRect)rect matching:(ENRMAdmonitionTestPixelMatch)matches
{
  size_t width = 0;
  size_t height = 0;
  CGFloat scale = 1;
  NSData *pixels = [self renderedPixelsOfWidth:&width height:&height scale:&scale];
  const uint8_t *bytes = (const uint8_t *)pixels.bytes;
  NSUInteger count = 0;
  for (size_t row = (size_t)(CGRectGetMinY(rect) * scale); row < MIN(height, (size_t)(CGRectGetMaxY(rect) * scale));
       row++) {
    for (size_t column = (size_t)(CGRectGetMinX(rect) * scale);
         column < MIN(width, (size_t)(CGRectGetMaxX(rect) * scale)); column++) {
      count += matches(bytes + (row * width + column) * 4) ? 1 : 0;
    }
  }
  return count;
}

- (void)assertOneRun:(NSArray<NSArray<NSNumber *> *> *)runs from:(CGFloat)top to:(CGFloat)bottom
{
  XCTAssertEqual(runs.count, 1u);
  if (runs.count == 1) {
    XCTAssertEqualWithAccuracy(runs[0][0].doubleValue, top, 0.5);
    XCTAssertEqualWithAccuracy(runs[0][1].doubleValue, bottom, 0.5);
  }
}

#pragma mark - Markdown

- (void)testAnAdmonitionLoadsAsItsLinesAndWritesBack
{
  [_input setValue:@"> [!NOTE]\n> a\n> b"];

  XCTAssertEqualObjects(_textView.text, @"a\nb");
  XCTAssertEqualObjects([self lineKinds], @"note note");
  XCTAssertEqualObjects([_input currentMarkdown], @"> [!NOTE]\n> a\n> b");
}

- (void)testTwoAdjacentAdmonitionsOfDifferentKindsStayTwo
{
  [_input setValue:@"> [!WARNING]\n> a\n\n> [!CAUTION]\n> b\n> c"];

  XCTAssertEqualObjects(_textView.text, @"a\nb\nc");
  XCTAssertEqualObjects([self lineKinds], @"warning caution caution");
  XCTAssertEqualObjects([_input currentMarkdown], @"> [!WARNING]\n> a\n\n> [!CAUTION]\n> b\n> c");
  XCTAssertEqual([[_input valueForKey:@"blockCoordinator"] admonitionCount], 2u);
}

- (void)testEveryKindLoadsAndWritesBack
{
  NSArray<NSString *> *words = @[ @"NOTE", @"TIP", @"IMPORTANT", @"WARNING", @"CAUTION" ];
  for (NSUInteger kind = 0; kind < words.count; kind++) {
    NSString *markdown = [NSString stringWithFormat:@"> [!%@]\n> a", words[kind]];
    [_input setValue:markdown];
    XCTAssertEqual([_blockStore blockStartingAtLocation:0].type, ENRMInputBlockTypeAdmonition);
    XCTAssertEqual([_blockStore blockStartingAtLocation:0].level, (NSInteger)kind);
    XCTAssertEqualObjects([_input currentMarkdown], markdown);
  }
}

- (void)testAnAdmonitionLineIsStyledAsAQuoteLine
{
  _style.blockquoteColor = [UIColor purpleColor];
  [_input setValue:@"> [!TIP]\n> a\n\nb"];

  NSParagraphStyle *paragraph = [_textView.textStorage attribute:NSParagraphStyleAttributeName
                                                         atIndex:0
                                                  effectiveRange:NULL];
  XCTAssertEqual(paragraph.headIndent, 16);
  XCTAssertEqual(paragraph.firstLineHeadIndent, 16);
  XCTAssertEqualObjects([_textView.textStorage attribute:NSForegroundColorAttributeName atIndex:0 effectiveRange:NULL],
                        [UIColor purpleColor]);
  XCTAssertEqualObjects([_textView.textStorage attribute:NSForegroundColorAttributeName atIndex:2 effectiveRange:NULL],
                        [UIColor blackColor]);
}

#pragma mark - Toggle

- (void)testToggleTurnsTheSelectedLinesOnSwitchesTheirKindAndTurnsThemOff
{
  [_input setValue:@"a\nb\nc"];
  XCTAssertEqualObjects(_textView.text, @"a\nb\nc");
  [self select:NSMakeRange(0, 3)];

  [_input toggleAdmonition:@"tip"];
  XCTAssertEqualObjects([self lineKinds], @"tip tip p");
  XCTAssertEqualObjects([_input currentMarkdown], @"> [!TIP]\n> a\n> b\n\nc");

  [_input toggleAdmonition:@"caution"];
  XCTAssertEqualObjects([self lineKinds], @"caution caution p");
  XCTAssertEqualObjects([_input currentMarkdown], @"> [!CAUTION]\n> a\n> b\n\nc");

  [_input toggleAdmonition:@"caution"];
  XCTAssertEqualObjects([self lineKinds], @"p p p");
  XCTAssertEqualObjects([_input currentMarkdown], @"a\nb\nc");
}

- (void)testAnUnknownOrUppercaseWordIsANote
{
  [_input setValue:@"a"];

  [_input toggleAdmonition:@"danger"];
  XCTAssertEqualObjects([self lineKinds], @"note");

  [_input toggleAdmonition:@"TIP"];
  XCTAssertEqualObjects([self lineKinds], @"p");
}

- (void)testToggleDecidesByTheFirstSelectedLine
{
  [_input setValue:@"> [!NOTE]\n> a\n\n> [!TIP]\n> b\n\nc"];
  [self select:NSMakeRange(0, 5)];

  [_input toggleAdmonition:@"tip"];
  XCTAssertEqualObjects([self lineKinds], @"tip tip tip");

  [_input toggleAdmonition:@"tip"];
  XCTAssertEqualObjects([self lineKinds], @"p p p");
}

- (void)testAQuoteAHeadingAndAnAdmonitionTurnIntoEachOther
{
  [_input setValue:@"> a\n# b"];
  XCTAssertEqualObjects([self lineKinds], @"quote other");
  [self select:NSMakeRange(0, 3)];

  [_input toggleAdmonition:@"important"];
  XCTAssertEqualObjects([self lineKinds], @"important important");
  XCTAssertEqualObjects([_input currentMarkdown], @"> [!IMPORTANT]\n> a\n> b");

  [_input toggleBlockquote];
  XCTAssertEqualObjects([self lineKinds], @"quote quote");
  XCTAssertEqualObjects([_input currentMarkdown], @"> a\n> b");

  [_input toggleAdmonition:@"note"];
  [self select:NSMakeRange(2, 0)];
  [_input toggleHeading:2];
  XCTAssertEqualObjects([self lineKinds], @"note other");
  XCTAssertEqualObjects([_input currentMarkdown], @"> [!NOTE]\n> a\n## b");
}

- (void)testToggleLeavesTableRowsAndTakesCodeLinesAsTheQuoteToggleDoes
{
  NSString *markdown = @"a\n\n| x |\n| --- |\n\n```\nc\n```";
  [_input setValue:markdown];
  [self select:NSMakeRange(0, _textView.text.length)];
  [_input toggleBlockquote];
  NSString *quoted = [[self lineKinds] stringByReplacingOccurrencesOfString:@"quote" withString:@"warning"];

  [_input setValue:markdown];
  [self select:NSMakeRange(0, _textView.text.length)];
  [_input toggleAdmonition:@"warning"];

  XCTAssertEqualObjects([self lineKinds], quoted);
  XCTAssertEqualObjects([self lineKinds], @"warning other warning");
}

#pragma mark - State

- (void)testTheStateNamesTheKindOfTheCaretLine
{
  [_input setValue:@"> [!WARNING]\n> a\n\n> q\n\np"];
  XCTAssertEqualObjects(_textView.text, @"a\nq\np");

  [self select:NSMakeRange(1, 0)];
  XCTAssertTrue([self state].admonition);
  XCTAssertTrue([self state].admonitionType == "warning");
  XCTAssertFalse([self state].blockquote);

  [self select:NSMakeRange(2, 0)];
  XCTAssertFalse([self state].admonition);
  XCTAssertTrue([self state].admonitionType == "note");
  XCTAssertTrue([self state].blockquote);

  [self select:NSMakeRange(4, 0)];
  XCTAssertFalse([self state].admonition);
  XCTAssertTrue([self state].admonitionType == "note");
  XCTAssertFalse([self state].blockquote);

  [_input toggleAdmonition:@"tip"];
  XCTAssertTrue([self state].admonition);
  XCTAssertTrue([self state].admonitionType == "tip");
  [_input toggleAdmonition:@"important"];
  XCTAssertTrue([self state].admonitionType == "important");
}

- (void)testTheStateOfASelectionIsTheStateOfItsFirstLine
{
  [_input setValue:@"> [!CAUTION]\n> a\n\nb"];

  [self select:NSMakeRange(0, 3)];

  ENRMInputStyleSnapshot state = [ENRMInputStyleStateBuilder snapshotForRange:NSMakeRange(0, 3) dataSource:_input];
  XCTAssertTrue(state.admonition);
  XCTAssertTrue(state.admonitionType == "caution");
}

#pragma mark - Return and Backspace

- (void)testReturnInTheMiddleOrAtTheEndContinuesTheAdmonition
{
  [_input setValue:@"> [!TIP]\n> ab"];
  [self select:NSMakeRange(1, 0)];

  XCTAssertTrue([self typeText:@"\n"]);
  XCTAssertEqualObjects(_textView.text, @"a\nb");
  XCTAssertEqualObjects([self lineKinds], @"tip tip");

  [self select:NSMakeRange(3, 0)];
  XCTAssertTrue([self typeText:@"\n"]);
  XCTAssertEqualObjects([self lineKinds], @"tip tip tip");
  [self typeText:@"c"];
  XCTAssertEqualObjects([_input currentMarkdown], @"> [!TIP]\n> a\n> b\n> c");
}

- (void)testReturnOnAnEmptyLineEndsTheAdmonitionThere
{
  [_input setValue:@"> [!CAUTION]\n> a"];
  [self select:NSMakeRange(1, 0)];
  [self typeText:@"\n"];
  XCTAssertEqualObjects([self lineKinds], @"caution caution");

  XCTAssertFalse([self typeText:@"\n"]);

  XCTAssertEqualObjects(_textView.text, @"a\n");
  XCTAssertEqualObjects([self lineKinds], @"caution p");
  XCTAssertFalse([self state].admonition);
  [self typeText:@"b"];
  XCTAssertEqualObjects([_input currentMarkdown], @"> [!CAUTION]\n> a\n\nb");
}

- (void)testBackspaceAtTheStartOfALineMakesItAParagraphAndKeepsTheLineBreak
{
  [_input setValue:@"> [!WARNING]\n> a\n> b\n> c"];
  [self select:NSMakeRange(2, 0)];

  XCTAssertFalse([self pressBackspace]);

  XCTAssertEqualObjects(_textView.text, @"a\nb\nc");
  XCTAssertEqualObjects([self lineKinds], @"warning p warning");
  XCTAssertEqualObjects([_input currentMarkdown], @"> [!WARNING]\n> a\n\nb\n> [!WARNING]\n> c");

  XCTAssertTrue([self pressBackspace]);
  XCTAssertEqualObjects(_textView.text, @"ab\nc");
}

- (void)testBackspaceAtTheStartOfTheTextLeavesTheAdmonition
{
  [_input setValue:@"> [!NOTE]\n> a"];
  [self select:NSMakeRange(0, 0)];

  [self pressBackspace];

  XCTAssertEqualObjects(_textView.text, @"a");
  XCTAssertEqualObjects([self lineKinds], @"p");
}

#pragma mark - Shortcut

- (void)testTheShortcutMatchesTheFiveWordsInAnyCase
{
  ENRMMarkdownShortcutsConfig on = {};
  on.admonition = YES;
  XCTAssertTrue(ENRMMarkdownShortcutsEnabled(on));
  NSDictionary<NSString *, NSNumber *> *kinds = @{
    @"[!NOTE]" : @0,
    @"[!tip]" : @1,
    @"[!Important]" : @2,
    @"[!WARNING]" : @3,
    @"[!cAUTION]" : @4,
  };
  for (NSString *mark in kinds) {
    NSInteger kind = -1;
    XCTAssertTrue([ENRMMarkdownShortcutMatcher matchAdmonitionPrefix:mark afterQuoteMarker:NO config:on outKind:&kind],
                  @"%@", mark);
    XCTAssertEqual(kind, kinds[mark].integerValue, @"%@", mark);
    for (NSString *marker in @[ @">", @"> " ]) {
      kind = -1;
      XCTAssertTrue([ENRMMarkdownShortcutMatcher matchAdmonitionPrefix:[marker stringByAppendingString:mark]
                                                      afterQuoteMarker:YES
                                                                config:on
                                                               outKind:&kind],
                    @"%@%@", marker, mark);
      XCTAssertEqual(kind, kinds[mark].integerValue, @"%@%@", marker, mark);
    }
    XCTAssertFalse([ENRMMarkdownShortcutMatcher matchAdmonitionPrefix:mark
                                                     afterQuoteMarker:YES
                                                               config:on
                                                              outKind:&kind],
                   @"%@", mark);
    XCTAssertFalse([ENRMMarkdownShortcutMatcher matchAdmonitionPrefix:[@"> " stringByAppendingString:mark]
                                                     afterQuoteMarker:NO
                                                               config:on
                                                              outKind:&kind],
                   @"%@", mark);
  }

  NSInteger kind = -1;
  for (NSString *other in @[ @"[!OTHER]", @"[!]", @"[NOTE]", @"!NOTE", @"[!NOTE", @"[! NOTE]", @"x[!NOTE]", @"" ]) {
    XCTAssertFalse([ENRMMarkdownShortcutMatcher matchAdmonitionPrefix:other
                                                     afterQuoteMarker:NO
                                                               config:on
                                                              outKind:&kind],
                   @"%@", other);
  }
  for (NSString *other in @[ @">  [!NOTE]", @">> [!NOTE]", @"> [!OTHER]", @">", @"> " ]) {
    XCTAssertFalse([ENRMMarkdownShortcutMatcher matchAdmonitionPrefix:other
                                                     afterQuoteMarker:YES
                                                               config:on
                                                              outKind:&kind],
                   @"%@", other);
  }

  ENRMMarkdownShortcutsConfig off = {YES, YES, YES, YES, YES, YES, NO};
  XCTAssertFalse([ENRMMarkdownShortcutMatcher matchAdmonitionPrefix:@"[!NOTE]"
                                                   afterQuoteMarker:NO
                                                             config:off
                                                            outKind:&kind]);
}

- (void)testAMarkTypedOnAQuoteLineMakesThatLineAnAdmonition
{
  ENRMMarkdownShortcutsConfig shortcuts = {};
  shortcuts.blockquote = YES;
  shortcuts.admonition = YES;
  [self useShortcuts:shortcuts];

  [self typeKeys:@"> "];
  XCTAssertTrue([self state].blockquote);
  [self typeKeys:@"[!warning] "];

  XCTAssertEqualObjects(_textView.text, @"");
  XCTAssertTrue([self state].admonition);
  XCTAssertTrue([self state].admonitionType == "warning");
  XCTAssertEqual(_textView.selectedRange.location, 0u);
  [self typeText:@"x"];
  XCTAssertEqualObjects([_input currentMarkdown], @"> [!WARNING]\n> x");
}

- (void)testAMarkTypedAfterAQuoteMarkerOnAParagraphMakesAnAdmonition
{
  ENRMMarkdownShortcutsConfig shortcuts = {};
  shortcuts.admonition = YES;
  [self useShortcuts:shortcuts];
  NSDictionary<NSString *, NSString *> *expected = @{
    @"> [!NOTE] " : @"> [!NOTE]\n> t",
    @">[!Tip] " : @"> [!TIP]\n> t",
  };
  for (NSString *keys in expected) {
    [_input setValue:@""];
    [self typeKeys:keys];
    XCTAssertEqualObjects(_textView.text, @"", @"%@", keys);
    [self typeText:@"t"];
    XCTAssertEqualObjects([_input currentMarkdown], expected[keys], @"%@", keys);
  }
}

- (void)testTheShortcutChangesTheCaretLineOnlyAndKeepsTheTextAfterTheCaret
{
  ENRMMarkdownShortcutsConfig shortcuts = {};
  shortcuts.admonition = YES;
  [self useShortcuts:shortcuts];
  [_input setValue:@"> a\n> b\n> c"];
  [self select:NSMakeRange(2, 0)];

  [self typeKeys:@"[!CAUTION] "];

  XCTAssertEqualObjects(_textView.text, @"a\nb\nc");
  XCTAssertEqualObjects([self lineKinds], @"quote caution quote");
  XCTAssertEqual(_textView.selectedRange.location, 2u);
}

- (void)testAMarkStaysTextWhenTheShortcutIsOffOrTheLineIsNoQuote
{
  ENRMMarkdownShortcutsConfig shortcuts = {YES, YES, YES, YES, YES, YES, NO};
  [self useShortcuts:shortcuts];
  [self typeKeys:@"> [!NOTE] "];
  XCTAssertEqualObjects(_textView.text, @"[!NOTE] ");
  XCTAssertEqualObjects([self lineKinds], @"quote");

  shortcuts.admonition = YES;
  [self useShortcuts:shortcuts];
  [_input setValue:@""];
  [self typeKeys:@"[!NOTE] "];
  XCTAssertEqualObjects(_textView.text, @"[!NOTE] ");
  XCTAssertEqualObjects([self lineKinds], @"p");

  [_input setValue:@"> [!TIP]\n> a"];
  [self select:NSMakeRange(0, 0)];
  [self typeKeys:@"[!NOTE] "];
  XCTAssertEqualObjects(_textView.text, @"[!NOTE] a");
  XCTAssertEqualObjects([self lineKinds], @"tip");
}

#pragma mark - Header space

- (void)testTheHeaderSizesFollowTheBaseFontSize
{
  XCTAssertEqual(_style.admonitionIconSize, 16);
  XCTAssertEqualWithAccuracy(_style.admonitionHeaderLineHeight, 19.2, 0.001);
  XCTAssertEqualWithAccuracy(_style.admonitionHeaderHeight, 25.2, 0.001);

  _style.baseFont = [UIFont systemFontOfSize:15.5];
  XCTAssertEqual(_style.admonitionIconSize, 16);
  XCTAssertEqualWithAccuracy(_style.admonitionHeaderHeight, 18.6 + 6, 0.001);

  _style.baseFont = [UIFont systemFontOfSize:20];
  XCTAssertEqual(_style.admonitionIconSize, 20);
  XCTAssertEqualWithAccuracy(_style.admonitionHeaderHeight, 24 + 8, 0.001);
}

- (void)testTheHeaderSpaceIsAboveTheFirstLineOfEachAdmonitionOnly
{
  [_input setValue:@"> [!NOTE]\n> a\n> b\n\n> [!TIP]\n> c\n\n> [!TIP]\n> d\n\ne"];
  XCTAssertEqualObjects(_textView.text, @"a\nb\nc\n\nd\ne");
  CGFloat plain = [self lineHeightAtIndex:9];
  CGFloat header = _style.admonitionHeaderHeight;

  XCTAssertEqualWithAccuracy([self lineHeightAtIndex:0], plain + header, 0.01);
  XCTAssertEqualWithAccuracy([self lineHeightAtIndex:2], plain, 0.01);
  XCTAssertEqualWithAccuracy([self lineHeightAtIndex:4], plain + header, 0.01);
  XCTAssertEqualWithAccuracy([self lineHeightAtIndex:6], plain, 0.01);
  XCTAssertEqualWithAccuracy([self lineHeightAtIndex:7], plain + header, 0.01);
}

- (void)testAWrappedFirstLineHasTheHeaderSpaceOnItsFirstRowOnly
{
  NSString *words = [@"" stringByPaddingToLength:120 withString:@"word " startingAtIndex:0];
  [_input setValue:[@"> [!NOTE]\n> " stringByAppendingString:words]];
  CGFloat header = _style.admonitionHeaderHeight;

  CGRect first = [self lineRectAtIndex:0];
  CGRect last = [self lineRectAtIndex:_textView.text.length - 1];

  XCTAssertGreaterThan(CGRectGetMinY(last), CGRectGetMinY(first));
  XCTAssertEqualWithAccuracy(first.size.height, last.size.height + header, 0.01);
}

- (void)testTheHeaderSpaceMovesWhenTheFirstLineIsTurnedOff
{
  [_input setValue:@"> [!NOTE]\n> a\n> b\n> c\n\nd"];
  CGFloat plain = [self lineHeightAtIndex:6];
  CGFloat header = _style.admonitionHeaderHeight;
  [self select:NSMakeRange(0, 0)];

  [_input toggleAdmonition:@"note"];

  XCTAssertEqualWithAccuracy([self lineHeightAtIndex:0], plain, 0.01);
  XCTAssertEqualWithAccuracy([self lineHeightAtIndex:2], plain + header, 0.01);
  XCTAssertEqualWithAccuracy([self lineHeightAtIndex:4], plain, 0.01);
}

- (void)testAKindChangeInTheMiddleMakesThreeAdmonitions
{
  [_input setValue:@"> [!NOTE]\n> a\n> b\n> c\n\nd"];
  CGFloat plain = [self lineHeightAtIndex:6];
  CGFloat header = _style.admonitionHeaderHeight;
  CGFloat height = [_input measureSize:320].height;
  [self select:NSMakeRange(2, 0)];

  [_input toggleAdmonition:@"tip"];

  XCTAssertEqualWithAccuracy([self lineHeightAtIndex:0], plain + header, 0.01);
  XCTAssertEqualWithAccuracy([self lineHeightAtIndex:2], plain + header, 0.01);
  XCTAssertEqualWithAccuracy([self lineHeightAtIndex:4], plain + header, 0.01);
  XCTAssertEqualWithAccuracy([_input measureSize:320].height, height + 2 * header, 0.5);

  [_input toggleAdmonition:@"note"];
  XCTAssertEqualWithAccuracy([self lineHeightAtIndex:2], plain, 0.01);
  XCTAssertEqualWithAccuracy([self lineHeightAtIndex:4], plain, 0.01);
  XCTAssertEqualWithAccuracy([_input measureSize:320].height, height, 0.5);
}

- (void)testTheHeaderSpaceFollowsSplitMergedAndDeletedLines
{
  [_input setValue:@"> [!NOTE]\n> ab\n> c\n\nd"];
  CGFloat plain = [self lineHeightAtIndex:5];
  CGFloat header = _style.admonitionHeaderHeight;

  [self select:NSMakeRange(1, 0)];
  [self typeText:@"\n"];
  XCTAssertEqualObjects(_textView.text, @"a\nb\nc\nd");
  XCTAssertEqualWithAccuracy([self lineHeightAtIndex:0], plain + header, 0.01);
  XCTAssertEqualWithAccuracy([self lineHeightAtIndex:2], plain, 0.01);

  [self select:NSMakeRange(0, 2)];
  [self pressBackspace];
  XCTAssertEqualObjects(_textView.text, @"b\nc\nd");
  XCTAssertEqualObjects([self lineKinds], @"note note p");
  XCTAssertEqualWithAccuracy([self lineHeightAtIndex:0], plain + header, 0.01);
  XCTAssertEqualWithAccuracy([self lineHeightAtIndex:2], plain, 0.01);

  [self select:NSMakeRange(2, 0)];
  [self pressBackspace];
  XCTAssertEqualObjects([self lineKinds], @"note p p");
  XCTAssertEqualWithAccuracy([self lineHeightAtIndex:2], plain, 0.01);
  [_input toggleAdmonition:@"note"];
  [self select:NSMakeRange(1, 1)];
  [self pressBackspace];
  XCTAssertEqualObjects(_textView.text, @"bc\nd");
  XCTAssertEqualWithAccuracy([self lineHeightAtIndex:0], plain + header, 0.01);
  XCTAssertEqualWithAccuracy([self lineHeightAtIndex:3], plain, 0.01);
}

- (void)testAnEmptyLineBetweenTwoLinesOfAnAdmonitionKeepsThemOne
{
  [_input setValue:@"> [!NOTE]\n> a\n>\n> b\n\nc"];
  XCTAssertEqualObjects(_textView.text, @"a\n\nb\nc");
  CGFloat plain = [self lineHeightAtIndex:5];

  XCTAssertEqualObjects([self lineKinds], @"note note note p");
  XCTAssertEqualWithAccuracy([self lineHeightAtIndex:2], plain, 0.01);
  XCTAssertEqualWithAccuracy([self lineHeightAtIndex:3], plain, 0.01);
}

- (void)testTheMeasuredHeightCountsOneHeaderForEachAdmonition
{
  [_input setValue:@"a\nb\nc"];
  CGFloat plain = [_input measureSize:320].height;
  CGFloat header = _style.admonitionHeaderHeight;

  [_input setValue:@"> [!NOTE]\n> a\n> b\n> c"];
  XCTAssertEqualWithAccuracy([_input measureSize:320].height, plain + header, 0.5);
  XCTAssertEqualWithAccuracy([self bottomOfLineAtIndex:4] + _textView.textContainerInset.bottom, plain + header, 1);

  [_input setValue:@"> [!NOTE]\n> a\n\n> [!TIP]\n> b\n\nc"];
  XCTAssertEqualWithAccuracy([_input measureSize:320].height, plain + 2 * header, 0.5);
}

- (void)testTheCaretOnTheFirstLineIsOneLineTallAndBelowTheHeader
{
  [_input setValue:@"> [!NOTE]\n> a\n> b"];
  CGFloat header = _style.admonitionHeaderHeight;
  CGRect second = [self caretRectAtIndex:2];

  CGRect first = [self caretRectAtIndex:0];
  XCTAssertEqualWithAccuracy(first.size.height, second.size.height, 0.5);
  XCTAssertEqualWithAccuracy(CGRectGetMinY(first), [self topOfLineAtIndex:0] + header, 1.5);
  XCTAssertEqualWithAccuracy(CGRectGetMinY([self caretRectAtIndex:1]), CGRectGetMinY(first), 0.01);
  XCTAssertEqualWithAccuracy(CGRectGetMinY(second), [self topOfLineAtIndex:2], 1.5);
}

#pragma mark - Drawing

- (void)testEveryLineDrawsTheBarInTheColorOfItsKind
{
  [_input setValue:@"> [!NOTE]\n> a\n> b\n\n> [!TIP]\n> c\n\nd"];
  CGFloat barX = [self textLeft] + 2;

  [self assertOneRun:[self rowsAtX:barX matching:_red] from:[self topOfLineAtIndex:0] to:[self topOfLineAtIndex:4]];
  [self assertOneRun:[self rowsAtX:barX matching:_blue] from:[self topOfLineAtIndex:4] to:[self topOfLineAtIndex:6]];
  XCTAssertEqual([self rowsAtX:[self textLeft] + 8 matching:_blue].count, 0u);
}

- (void)testTheHeaderDrawsTheIconAndTheTitleAboveTheFirstLineOnly
{
  [_input setValue:@"> [!NOTE]\n> a\n> b"];
  CGFloat top = [self topOfLineAtIndex:0];
  CGFloat iconLeft = [self textLeft] + 16;
  CGRect icon = CGRectMake(iconLeft, top, 16, 19.2);
  CGRect title = CGRectMake(iconLeft + 16 + 6, top, 60, 19.2);
  CGRect beside = CGRectMake(iconLeft, top + 19.2, 200, [self bottomOfLineAtIndex:2] - top - 19.2);

  XCTAssertGreaterThan([self countOfPixelsIn:icon matching:_red], 40u);
  XCTAssertGreaterThan([self countOfPixelsIn:title matching:_red], 20u);
  XCTAssertEqual([self countOfPixelsIn:CGRectMake(iconLeft + 16, top, 6, 19.2) matching:_red], 0u);
  XCTAssertEqual([self countOfPixelsIn:beside matching:_red], 0u);

  [_style setAdmonitionTitle:@"" forKind:0];
  [_input setValue:@"> [!NOTE]\n> a\n> b"];
  XCTAssertGreaterThan([self countOfPixelsIn:icon matching:_red], 40u);
  XCTAssertEqual([self countOfPixelsIn:title matching:_red], 0u);
}

- (void)testALongTitleEndsBeforeTheRightEdge
{
  [_style setAdmonitionTitle:[@"" stringByPaddingToLength:200 withString:@"W" startingAtIndex:0] forKind:0];
  [_input setValue:@"> [!NOTE]\n> a"];
  CGFloat top = [self topOfLineAtIndex:0];
  CGFloat right = CGRectGetMaxX(_textView.bounds) - _textView.textContainerInset.right -
                  _textView.textContainer.lineFragmentPadding;

  XCTAssertGreaterThan([self countOfPixelsIn:CGRectMake(right - 100, top, 100, 19.2) matching:_red], 20u);
  XCTAssertEqual([self countOfPixelsIn:CGRectMake(right, top, 320 - right, 19.2) matching:_red], 0u);
  XCTAssertEqual([self countOfPixelsIn:CGRectMake(0, top + 20, 320, 5) matching:_red],
                 [self countOfPixelsIn:CGRectMake([self textLeft], top + 20, 4, 5) matching:_red]);
}

- (void)testTheBackgroundFillsTheAdmonitionWithItsHeaderAcrossTheLine
{
  [_style setAdmonitionBackgroundColor:[UIColor greenColor] forKind:1];
  [_input setValue:@"> [!NOTE]\n> a\n\n> [!TIP]\n> b\n> c\n\nd"];
  CGFloat right = CGRectGetMaxX(_textView.bounds) - _textView.textContainerInset.right -
                  _textView.textContainer.lineFragmentPadding;

  for (NSNumber *x in @[ @([self textLeft] + 6), @(right - 2) ]) {
    [self assertOneRun:[self rowsAtX:x.doubleValue matching:_green]
                  from:[self topOfLineAtIndex:2]
                    to:[self topOfLineAtIndex:6]];
  }
  XCTAssertEqual([self rowsAtX:right + 2 matching:_green].count, 0u);
  XCTAssertEqual([self rowsAtX:[self textLeft] - 2 matching:_green].count, 0u);
}

- (void)testAnEmptyLastLineKeepsTheBarAndTheBackground
{
  [_style setAdmonitionBackgroundColor:[UIColor greenColor] forKind:0];
  [_input setValue:@"> [!NOTE]\n> a\n\nb"];
  CGFloat plain = [self lineHeightAtIndex:2];
  [_input setValue:@"> [!NOTE]\n> a"];
  [self select:NSMakeRange(1, 0)];

  [self typeText:@"\n"];

  XCTAssertEqualObjects(_textView.text, @"a\n");
  XCTAssertEqualWithAccuracy([self lineHeightAtIndex:2], plain, 0.01);
  [self assertOneRun:[self rowsAtX:[self textLeft] + 2 matching:_red]
                from:[self topOfLineAtIndex:0]
                  to:[self bottomOfLineAtIndex:2]];
  [self assertOneRun:[self rowsAtX:200 matching:_green] from:[self topOfLineAtIndex:0] to:[self bottomOfLineAtIndex:2]];

  [_input toggleAdmonition:@"note"];
  [self assertOneRun:[self rowsAtX:[self textLeft] + 2 matching:_red]
                from:[self topOfLineAtIndex:0]
                  to:[self bottomOfLineAtIndex:0]];
  [self assertOneRun:[self rowsAtX:200 matching:_green] from:[self topOfLineAtIndex:0] to:[self bottomOfLineAtIndex:0]];
}

- (void)testAnEmptyLastLineThatStartsAnAdmonitionHasItsHeader
{
  [_input setValue:@"a\nb"];
  CGFloat plain = [self lineHeightAtIndex:2];
  CGFloat header = _style.admonitionHeaderHeight;
  [_input setValue:@"a"];
  [self select:NSMakeRange(1, 0)];
  [self typeText:@"\n"];
  CGFloat height = [_input measureSize:320].height;

  [_input toggleAdmonition:@"note"];

  XCTAssertEqualObjects([self lineKinds], @"p note");
  XCTAssertEqualWithAccuracy([self lineHeightAtIndex:2], plain + header, 0.01);
  XCTAssertEqualWithAccuracy([_input measureSize:320].height, height + header, 0.5);
  CGFloat top = [self topOfLineAtIndex:2];
  [self assertOneRun:[self rowsAtX:[self textLeft] + 2 matching:_red] from:top to:[self bottomOfLineAtIndex:2]];
  XCTAssertGreaterThan([self countOfPixelsIn:CGRectMake([self textLeft] + 16, top, 16, 19.2) matching:_red], 40u);
  CGRect caret = [self caretRectAtIndex:2];
  XCTAssertEqualWithAccuracy(CGRectGetMinY(caret), top + header, 1.5);
  XCTAssertEqualWithAccuracy(caret.size.height, [self caretRectAtIndex:0].size.height, 0.5);

  [self typeText:@"x"];
  XCTAssertEqualWithAccuracy([self lineHeightAtIndex:2], plain + header, 0.01);
  [self assertOneRun:[self rowsAtX:[self textLeft] + 2 matching:_red] from:top to:[self bottomOfLineAtIndex:2]];

  [self pressBackspace];
  [_input toggleAdmonition:@"note"];
  XCTAssertEqualWithAccuracy([self lineHeightAtIndex:2], plain, 0.01);
  XCTAssertEqual([self rowsAtX:[self textLeft] + 2 matching:_red].count, 0u);
  XCTAssertEqualWithAccuracy([_input measureSize:320].height, height, 0.5);
}

- (void)testAnEmptyInputThatIsAnAdmonitionDrawsItsBarAndHeader
{
  CGFloat plain = [_input measureSize:320].height;
  CGFloat header = _style.admonitionHeaderHeight;

  [_input toggleAdmonition:@"tip"];

  XCTAssertEqualWithAccuracy([_input measureSize:320].height, plain + header, 0.5);
  CGFloat top = _textView.textContainerInset.top;
  NSArray<NSArray<NSNumber *> *> *bar = [self rowsAtX:[self textLeft] + 2 matching:_blue];
  XCTAssertEqual(bar.count, 1u);
  if (bar.count == 1) {
    XCTAssertEqualWithAccuracy(bar[0][0].doubleValue, top, 0.5);
    XCTAssertGreaterThan(bar[0][1].doubleValue, top + header + 14);
  }
  XCTAssertGreaterThan([self countOfPixelsIn:CGRectMake([self textLeft] + 16, top, 16, 19.2) matching:_blue], 40u);
  XCTAssertEqualWithAccuracy(CGRectGetMinY([self caretRectAtIndex:0]), top + header, 1.5);

  [_input toggleAdmonition:@"tip"];
  XCTAssertEqual([self rowsAtX:[self textLeft] + 2 matching:_blue].count, 0u);
  XCTAssertEqualWithAccuracy([_input measureSize:320].height, plain, 0.5);
}

- (void)testARightToLeftAdmonitionMirrorsTheBarAndTheHeader
{
  [_input setValue:@"> [!NOTE]\n> שלום"];
  CGFloat right = CGRectGetMaxX(_textView.bounds) - _textView.textContainerInset.right -
                  _textView.textContainer.lineFragmentPadding;
  CGFloat top = [self topOfLineAtIndex:0];

  [self assertOneRun:[self rowsAtX:right - 2 matching:_red] from:top to:[self bottomOfLineAtIndex:0]];
  XCTAssertEqual([self rowsAtX:[self textLeft] + 2 matching:_red].count, 0u);
  XCTAssertGreaterThan([self countOfPixelsIn:CGRectMake(right - 16 - 16, top, 16, 19.2) matching:_red], 40u);
  XCTAssertGreaterThan([self countOfPixelsIn:CGRectMake(right - 16 - 16 - 6 - 60, top, 60, 19.2) matching:_red], 20u);
  XCTAssertEqual([self countOfPixelsIn:CGRectMake([self textLeft], top, 100, 19.2) matching:_red], 0u);
}

#pragma mark - Style

- (void)testTheStyleFallsBackToTheQuoteBarColorAndCopiesItsAdmonitionSettings
{
  ENRMInputFormatterStyle *style = [[ENRMInputFormatterStyle alloc] init];
  style.blockquoteBorderColor = [UIColor grayColor];
  XCTAssertEqualObjects([style admonitionColorForKind:3], [UIColor grayColor]);
  XCTAssertNil([style admonitionBackgroundColorForKind:3]);
  XCTAssertEqualObjects([style admonitionTitleForKind:3], @"");

  [style setAdmonitionColor:[UIColor redColor] forKind:3];
  [style setAdmonitionBackgroundColor:[UIColor greenColor] forKind:3];
  [style setAdmonitionTitle:@"Careful" forKind:3];
  [style setAdmonitionColor:[UIColor redColor] forKind:5];
  ENRMInputFormatterStyle *copy = [style copy];

  XCTAssertEqualObjects([copy admonitionColorForKind:3], [UIColor redColor]);
  XCTAssertEqualObjects([copy admonitionBackgroundColorForKind:3], [UIColor greenColor]);
  XCTAssertEqualObjects([copy admonitionTitleForKind:3], @"Careful");
  XCTAssertEqualObjects([copy admonitionColorForKind:4], [UIColor grayColor]);
  XCTAssertEqualObjects([copy admonitionColorForKind:5], [UIColor grayColor]);
}

@end
