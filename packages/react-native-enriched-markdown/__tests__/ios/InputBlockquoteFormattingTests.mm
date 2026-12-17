#import "../../ios/input/ENRMBlockEditCoordinator.h"
#import "../../ios/input/ENRMBlockStore.h"
#import "../../ios/input/ENRMInputBlockType.h"
#import "../../ios/input/ENRMInputBlockquoteDrawer.h"
#import "../../ios/input/ENRMInputFormatter.h"
#import "../../ios/input/ENRMInputFormatterStyle.h"
#import "../../ios/input/ENRMInputLayoutManager.h"
#import "../../ios/input/ENRMInputParser.h"
#import "../../ios/input/ENRMMarkdownShortcutMatcher.h"
#import <XCTest/XCTest.h>

@interface ENRMInputBlockquoteFormattingTests : XCTestCase
@end

@implementation ENRMInputBlockquoteFormattingTests {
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
  _style.baseFont = [UIFont systemFontOfSize:16];
  _style.baseTextColor = [UIColor blackColor];
  _style.linkColor = [UIColor greenColor];
  _style.blockquoteBorderColor = [UIColor redColor];
  _style.blockquoteBorderWidth = 4;
  _style.blockquoteGapWidth = 12;
  _style.blockquoteColor = [UIColor blueColor];
  _layoutManager.blockquoteDrawer.style = _style;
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

- (CGFloat)headIndentAtIndex:(NSUInteger)index
{
  return ((NSParagraphStyle *)[self attribute:NSParagraphStyleAttributeName atIndex:index]).headIndent;
}

- (NSArray<NSArray<NSNumber *> *> *)redRunsAtX:(CGFloat)x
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

- (void)testQuoteLinesAreIndentedPastTheBarAndTheGap
{
  [self importMarkdown:@"> a\n>\n> b\n\nc"];
  XCTAssertEqualObjects(_textView.text, @"a\n\nb\nc");

  XCTAssertEqual([self headIndentAtIndex:0], 16);
  XCTAssertEqualObjects([self attribute:ENRMBlockTypeAttributeName atIndex:2], @(ENRMInputBlockTypeBlockquote));
  XCTAssertEqual([self headIndentAtIndex:2], 16);
  XCTAssertEqual([self headIndentAtIndex:3], 16);
  XCTAssertNil([self attribute:ENRMBlockTypeAttributeName atIndex:5]);
}

- (void)testTheQuoteColorLeavesLinksTheirColor
{
  [self importMarkdown:@"> a [link](https://x.dev)"];

  XCTAssertEqualObjects([self attribute:NSForegroundColorAttributeName atIndex:0], [UIColor blueColor]);
  XCTAssertEqualObjects([self attribute:NSForegroundColorAttributeName atIndex:2], [UIColor greenColor]);
}

- (void)testEveryQuoteLineDrawsTheBarAndNothingElseDoes
{
  [self importMarkdown:@"> a\n>\n> b\n\nc"];
  CGRect quote = [_layoutManager boundingRectForGlyphRange:NSMakeRange(0, 4) inTextContainer:_textView.textContainer];
  CGRect plain = [_layoutManager boundingRectForGlyphRange:NSMakeRange(5, 1) inTextContainer:_textView.textContainer];

  NSArray<NSArray<NSNumber *> *> *bar = [self redRunsAtX:2];
  XCTAssertEqual(bar.count, 1u, @"one unbroken bar, empty line included");
  if (bar.count == 1) {
    XCTAssertEqualWithAccuracy(bar[0][0].doubleValue, CGRectGetMinY(quote), 0.5);
    XCTAssertEqualWithAccuracy(bar[0][1].doubleValue, CGRectGetMinY(plain), 0.5);
  }
  XCTAssertEqual([self redRunsAtX:8].count, 0u, @"the gap stays clear");
}

- (void)testToggleQuotesEachSelectedLineAndBackOff
{
  ENRMBlockStore *store = [[ENRMBlockStore alloc] init];
  ENRMBlockEditCoordinator *coordinator = [[ENRMBlockEditCoordinator alloc] initWithBlockStore:store];
  NSString *text = @"a\n\nb";

  BOOL wasActive = [coordinator toggleBlockType:ENRMInputBlockTypeBlockquote
                                          level:0
                                 selectionRange:NSMakeRange(0, 4)
                                         inText:text];
  XCTAssertFalse(wasActive);
  XCTAssertEqual(store.allRanges.count, 3u);
  for (ENRMBlockRange *block in store.allRanges) {
    XCTAssertEqual(block.type, ENRMInputBlockTypeBlockquote);
  }

  wasActive = [coordinator toggleBlockType:ENRMInputBlockTypeBlockquote
                                     level:0
                            selectionRange:NSMakeRange(0, 4)
                                    inText:text];
  XCTAssertTrue(wasActive);
  XCTAssertEqual(store.allRanges.count, 0u);
}

- (void)testTurningALineOffLeavesTheEmptyLineBelowIt
{
  ENRMBlockStore *store = [[ENRMBlockStore alloc] init];
  ENRMBlockEditCoordinator *coordinator = [[ENRMBlockEditCoordinator alloc] initWithBlockStore:store];
  [store setRanges:@[
    [ENRMBlockRange rangeWithType:ENRMInputBlockTypeBlockquote range:NSMakeRange(0, 1) level:0],
    [ENRMBlockRange rangeWithType:ENRMInputBlockTypeBlockquote range:NSMakeRange(2, 0) level:0],
  ]];

  [coordinator toggleBlockType:ENRMInputBlockTypeBlockquote level:0 selectionRange:NSMakeRange(0, 0) inText:@"a\n"];

  XCTAssertEqual(store.allRanges.count, 1u);
  XCTAssertEqual(store.allRanges.firstObject.range.location, 2u);
}

- (void)testAGreaterThanSignTypedAtALineStartIsAQuoteShortcut
{
  ENRMInputBlockType type = ENRMInputBlockTypeParagraph;
  NSInteger level = -1;
  NSString *language = nil;
  ENRMMarkdownShortcutsConfig on = {};
  on.blockquote = YES;
  XCTAssertTrue([ENRMMarkdownShortcutMatcher matchPrefix:@">"
                                                  config:on
                                                 outType:&type
                                                outLevel:&level
                                             outLanguage:&language]);
  XCTAssertEqual(type, ENRMInputBlockTypeBlockquote);
  XCTAssertEqual(level, 0);

  ENRMMarkdownShortcutsConfig off = {YES, YES, YES, NO};
  XCTAssertFalse([ENRMMarkdownShortcutMatcher matchPrefix:@">"
                                                   config:off
                                                  outType:&type
                                                 outLevel:&level
                                              outLanguage:&language]);
  XCTAssertFalse([ENRMMarkdownShortcutMatcher matchPrefix:@">>"
                                                   config:on
                                                  outType:&type
                                                 outLevel:&level
                                              outLanguage:&language]);
}

@end
