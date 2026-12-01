#include "../../ios/internals/MeasurementCache.h"
#import "../../ios/parser/ENRMMarkdownParser.h"
#import "../../ios/parser/MarkdownASTNode.h"
#import "../../ios/renderer/RenderContext.h"
#import "../../ios/segments/TableContainerView.h"
#import "../../ios/styles/StyleConfig.h"
#import "../../ios/utils/CodeBackground.h"
#import "../../ios/utils/ENRMTextRenderer.h"
#import "../../ios/utils/ENRMTextViewSetup.h"
#import "../../ios/utils/ParagraphStyleUtils.h"
#import "../../ios/utils/StylePropsUtils.h"
#import <XCTest/XCTest.h>
#include <react/renderer/components/EnrichedMarkdownTextSpec/Props.h>

static ENRMRenderResult *ENRMTypographyRenderWithFlags(NSString *markdown, StyleConfig *config, ENRMMd4cFlags *flags)
{
  MarkdownASTNode *ast = [[[ENRMMarkdownParser alloc] init] parseMarkdown:markdown flags:flags isGFM:YES];
  return ENRMRenderASTNodes(ast.children, config, NO, YES, 0, NSLineBreakStrategyStandard, 0);
}

static ENRMRenderResult *ENRMTypographyRender(NSString *markdown, StyleConfig *config)
{
  return ENRMTypographyRenderWithFlags(markdown, config, [ENRMMd4cFlags defaultFlags]);
}

static StyleConfig *ENRMTypographyHeadlineConfig(ENRMLineHeightMode mode)
{
  StyleConfig *config = [[StyleConfig alloc] init];
  [config setH1FontSize:40];
  [config setH1LineHeight:40];
  [config setH1MarginTop:0];
  [config setH1MarginBottom:0];
  [config setH1LineHeightMode:mode];
  return config;
}

@interface TableContainerView (TextBlockTypographyTests)
- (NSArray<NSArray<NSDictionary *> *> *)rowDictionariesForHTML;
@end

@interface ENRMTextBlockTypographyTests : XCTestCase
@end

@implementation ENRMTextBlockTypographyTests

- (NSArray<NSNumber *> *)lineHeightsOf:(NSString *)markdown
                                config:(StyleConfig *)config
                              maxWidth:(CGFloat)maxWidth
                        measuredHeight:(CGFloat *)measuredHeight
{
  ENRMRenderResult *result = ENRMTypographyRender(markdown, config);
  NSTextContainer *container = [[NSTextContainer alloc] initWithSize:CGSizeMake(maxWidth, CGFLOAT_MAX)];
  container.lineFragmentPadding = 0;
  NSLayoutManager *manager = [[NSLayoutManager alloc] init];
  manager.allowsNonContiguousLayout = NO;
  manager.usesFontLeading = ENRMLayoutManagerUsesFontLeading;
  [manager addTextContainer:container];
  NSTextStorage *storage = [[NSTextStorage alloc] initWithAttributedString:result.attributedText];
  [storage addLayoutManager:manager];
  [manager ensureLayoutForTextContainer:container];

  NSMutableArray<NSNumber *> *heights = [NSMutableArray array];
  [manager enumerateLineFragmentsForGlyphRange:NSMakeRange(0, manager.numberOfGlyphs)
                                    usingBlock:^(CGRect rect, CGRect, NSTextContainer *, NSRange, BOOL *) {
                                      [heights addObject:@(rect.size.height)];
                                    }];
  ENRMTextLayoutResult layout = {[manager usedRectForTextContainer:container], manager.extraLineFragmentRect};
  *measuredHeight =
      ENRMFinalizeMeasuredTextSize(layout, manager, maxWidth, config, NO, result.lastElementMarginBottom, YES, 3)
          .height;
  return heights;
}

- (NSParagraphStyle *)styleOf:(NSString *)word inMarkdown:(NSString *)markdown config:(StyleConfig *)config
{
  NSAttributedString *text = ENRMTypographyRender(markdown, config).attributedText;
  NSRange range = [text.string rangeOfString:word];
  XCTAssertNotEqual(range.location, NSNotFound, @"%@", word);
  return [text attribute:NSParagraphStyleAttributeName atIndex:range.location effectiveRange:NULL];
}

- (CGFloat)kernOf:(NSString *)word inMarkdown:(NSString *)markdown config:(StyleConfig *)config
{
  NSAttributedString *text = ENRMTypographyRender(markdown, config).attributedText;
  NSRange range = [text.string rangeOfString:word];
  XCTAssertNotEqual(range.location, NSNotFound, @"%@", word);
  return [[text attribute:NSKernAttributeName atIndex:range.location effectiveRange:NULL] doubleValue];
}

// React Native Text sets minimumLineHeight = maximumLineHeight, so a 40/40 headline is 40 points a line.
- (void)testExactLinesAreTheirLineHeightTall
{
  CGFloat measured = 0;
  NSArray<NSNumber *> *lines = [self lineHeightsOf:@"# Display headlines sit on a tight grid"
                                            config:ENRMTypographyHeadlineConfig(ENRMLineHeightModeExact)
                                          maxWidth:200
                                    measuredHeight:&measured];
  XCTAssertGreaterThan(lines.count, 1u);
  for (NSNumber *height in lines) {
    XCTAssertEqualWithAccuracy(height.doubleValue, 40, 0.001);
  }
  XCTAssertEqualWithAccuracy(measured, 40 * lines.count, 0.001);
}

- (void)testMinimumLinesGrowToTheFont
{
  CGFloat measured = 0;
  NSArray<NSNumber *> *lines = [self lineHeightsOf:@"# Display headlines sit on a tight grid"
                                            config:ENRMTypographyHeadlineConfig(ENRMLineHeightModeMinimum)
                                          maxWidth:200
                                    measuredHeight:&measured];
  for (NSNumber *height in lines) {
    XCTAssertGreaterThan(height.doubleValue, 40);
  }
  XCTAssertGreaterThan(measured, 40 * lines.count);
}

- (void)testEveryTextBlockTakesItsMode
{
  StyleConfig *config = [[StyleConfig alloc] init];
  [config setParagraphLineHeight:20];
  [config setParagraphLineHeightMode:ENRMLineHeightModeExact];
  [config setBlockquoteLineHeight:22];
  [config setBlockquoteLineHeightMode:ENRMLineHeightModeExact];
  [config setListStyleLineHeight:24];
  [config setListStyleLineHeightMode:ENRMLineHeightModeExact];
  NSString *markdown = @"plain\n\n> quoted\n\n- listed";

  NSParagraphStyle *paragraph = [self styleOf:@"plain" inMarkdown:markdown config:config];
  XCTAssertEqual(paragraph.minimumLineHeight, 20);
  XCTAssertEqual(paragraph.maximumLineHeight, 20);
  NSParagraphStyle *quote = [self styleOf:@"quoted" inMarkdown:markdown config:config];
  XCTAssertEqual(quote.minimumLineHeight, 22);
  XCTAssertEqual(quote.maximumLineHeight, 22);
  NSParagraphStyle *item = [self styleOf:@"listed" inMarkdown:markdown config:config];
  XCTAssertEqual(item.minimumLineHeight, 24);
  XCTAssertEqual(item.maximumLineHeight, 24);
}

// A paragraph inside a quote lays out with the quote's line height, so with the quote's mode.
- (void)testTheEnclosingBlockDecidesTheMode
{
  StyleConfig *config = [[StyleConfig alloc] init];
  [config setParagraphLineHeight:20];
  [config setParagraphLineHeightMode:ENRMLineHeightModeExact];
  [config setBlockquoteLineHeight:22];

  NSParagraphStyle *quote = [self styleOf:@"quoted" inMarkdown:@"> quoted" config:config];
  XCTAssertEqual(quote.minimumLineHeight, 22);
  XCTAssertEqual(quote.maximumLineHeight, 0);
}

// A quote with no line height of its own leaves its paragraphs at the paragraph's floor, not its cap.
- (void)testAQuoteWithoutALineHeightKeepsTheParagraphsFloor
{
  StyleConfig *config = [[StyleConfig alloc] init];
  [config setParagraphLineHeight:18];
  [config setParagraphLineHeightMode:ENRMLineHeightModeExact];
  [config setBlockquoteLineHeight:0];

  NSParagraphStyle *quote = [self styleOf:@"quoted" inMarkdown:@"> quoted" config:config];
  XCTAssertEqual(quote.minimumLineHeight, 18);
  XCTAssertEqual(quote.maximumLineHeight, 0);
}

// Code in a quote keeps the quote's line height as a floor, so a larger code font isn't clipped.
- (void)testACodeBlockInAnExactQuoteKeepsTheFloor
{
  StyleConfig *config = [[StyleConfig alloc] init];
  [config setBlockquoteLineHeight:12];
  [config setBlockquoteLineHeightMode:ENRMLineHeightModeExact];
  NSString *markdown = @"> quoted\n>\n> ```\n> code\n> ```";

  NSParagraphStyle *quote = [self styleOf:@"quoted" inMarkdown:markdown config:config];
  XCTAssertEqual(quote.maximumLineHeight, 12);
  NSParagraphStyle *code = [self styleOf:@"code" inMarkdown:markdown config:config];
  XCTAssertEqual(code.minimumLineHeight, 12);
  XCTAssertEqual(code.maximumLineHeight, 0);
}

// Images, math and pills are taller than the text around them, so their paragraph keeps the floor
// instead of being clipped.
- (void)testAParagraphWithAnAttachmentKeepsTheFloor
{
  NSMutableAttributedString *text = [[NSMutableAttributedString alloc] initWithString:@"text\n"];
  NSTextAttachment *attachment = [[NSTextAttachment alloc] init];
  attachment.bounds = CGRectMake(0, 0, 60, 60);
  [text appendAttributedString:[NSAttributedString attributedStringWithAttachment:attachment]];
  [text appendAttributedString:[[NSAttributedString alloc] initWithString:@" image\n"]];

  applyLineHeightWithMode(text, NSMakeRange(0, text.length), 30, ENRMLineHeightModeExact);

  NSParagraphStyle *textStyle = [text attribute:NSParagraphStyleAttributeName atIndex:0 effectiveRange:NULL];
  XCTAssertEqual(textStyle.maximumLineHeight, 30);
  NSParagraphStyle *imageStyle = [text attribute:NSParagraphStyleAttributeName atIndex:5 effectiveRange:NULL];
  XCTAssertEqual(imageStyle.minimumLineHeight, 30);
  XCTAssertEqual(imageStyle.maximumLineHeight, 0);
}

- (CGFloat)heightOfTitleIn:(NSAttributedString *)text
{
  NSTextContainer *container = [[NSTextContainer alloc] initWithSize:CGSizeMake(600, CGFLOAT_MAX)];
  container.lineFragmentPadding = 0;
  NSLayoutManager *manager = [[NSLayoutManager alloc] init];
  manager.usesFontLeading = ENRMLayoutManagerUsesFontLeading;
  [manager addTextContainer:container];
  NSTextStorage *storage = [[NSTextStorage alloc] initWithAttributedString:text];
  [storage addLayoutManager:manager];
  [manager ensureLayoutForTextContainer:container];
  NSRange title = [text.string rangeOfString:@"Title"];
  XCTAssertNotEqual(title.location, NSNotFound);
  NSUInteger glyph = [manager glyphIndexForCharacterAtIndex:title.location];
  return [manager lineFragmentRectForGlyphAtIndex:glyph effectiveRange:NULL].size.height;
}

- (CGFloat)titleHeightInMarkdown:(NSString *)markdown config:(StyleConfig *)config
{
  return [self heightOfTitleIn:ENRMTypographyRender(markdown, config).attributedText];
}

- (CGFloat)titleHeightInGithubQuote:(NSString *)markdown config:(StyleConfig *)config
{
  MarkdownASTNode *ast = [[[ENRMMarkdownParser alloc] init] parseMarkdown:markdown
                                                                    flags:[ENRMMd4cFlags defaultFlags]
                                                                    isGFM:YES];
  return [self
      heightOfTitleIn:ENRMRenderBlockquoteContentNodes(ast.children, config, YES, 0, NSLineBreakStrategyStandard, 0)
                          .attributedText];
}

// The cases of Android's aHeadingInAListOrQuoteTakesItsLineHeight.
- (void)testAHeadingInAListOrQuoteTakesItsLineHeight
{
  const CGFloat natural = [UIFont systemFontOfSize:20].lineHeight;
  struct Case {
    ENRMLineHeightMode mode;
    CGFloat lineHeight;
    ENRMLineHeightMode headingMode;
    CGFloat inList, inQuote;
  };
  const Case cases[] = {
      {ENRMLineHeightModeMinimum, 0, ENRMLineHeightModeMinimum, natural, natural},
      {ENRMLineHeightModeMinimum, 0, ENRMLineHeightModeExact, natural, 10},
      {ENRMLineHeightModeMinimum, 30, ENRMLineHeightModeMinimum, 30, 30},
      {ENRMLineHeightModeMinimum, 30, ENRMLineHeightModeExact, 30, 30},
      {ENRMLineHeightModeExact, 0, ENRMLineHeightModeMinimum, natural, natural},
      {ENRMLineHeightModeExact, 0, ENRMLineHeightModeExact, natural, 10},
      {ENRMLineHeightModeExact, 30, ENRMLineHeightModeMinimum, 30, 30},
      {ENRMLineHeightModeExact, 30, ENRMLineHeightModeExact, 30, 30},
  };
  for (const Case &c : cases) {
    StyleConfig *config = [[StyleConfig alloc] init];
    [config setH1FontSize:20];
    [config setH1LineHeight:10];
    [config setH1LineHeightMode:c.headingMode];
    [config setListStyleLineHeight:c.lineHeight];
    [config setListStyleLineHeightMode:c.mode];
    [config setBlockquoteLineHeight:c.lineHeight];
    [config setBlockquoteLineHeightMode:c.mode];
    NSString *name =
        [NSString stringWithFormat:@"container %ld/%.0f, heading %ld", (long)c.mode, c.lineHeight, (long)c.headingMode];

    XCTAssertEqualWithAccuracy([self titleHeightInMarkdown:@"- # Title" config:config], c.inList, 0.5, @"%@", name);
    XCTAssertEqualWithAccuracy([self titleHeightInMarkdown:@"> # Title" config:config], c.inQuote, 0.5, @"%@", name);
    XCTAssertEqualWithAccuracy([self titleHeightInGithubQuote:@"# Title" config:config], c.inQuote, 0.5, @"%@", name);
  }
}

// The cases of Android's nestedListsAndQuotesTakeOneLineHeight where a quote's or list's line
// height leaves no baseline offset on the text it no longer lays out.
- (void)testNestedListsAndQuotesTakeOneLineHeight
{
  const CGFloat natural = [UIFont systemFontOfSize:20].lineHeight;
  struct Case {
    ENRMLineHeightMode quoteMode;
    CGFloat quoteLineHeight;
    ENRMLineHeightMode listMode;
    CGFloat listLineHeight, listInQuote, quoteInList, listInGithubQuote;
  };
  const Case cases[] = {
      {ENRMLineHeightModeMinimum, 14, ENRMLineHeightModeExact, 12, 12, 12, natural},
      {ENRMLineHeightModeMinimum, 40, ENRMLineHeightModeExact, 12, 12, 12, 40},
      {ENRMLineHeightModeMinimum, 40, ENRMLineHeightModeExact, 30, 30, 30, 40},
      {ENRMLineHeightModeExact, 14, ENRMLineHeightModeMinimum, 30, 30, 30, 14},
      {ENRMLineHeightModeExact, 14, ENRMLineHeightModeExact, 12, 12, 12, 14},
      {ENRMLineHeightModeExact, 40, ENRMLineHeightModeExact, 30, 30, 30, 40},
      {ENRMLineHeightModeExact, 14, ENRMLineHeightModeExact, 0, natural, natural, 14},
      {ENRMLineHeightModeExact, 0, ENRMLineHeightModeMinimum, 30, 30, 30, 30},
      {ENRMLineHeightModeExact, 0, ENRMLineHeightModeExact, 12, 12, 12, 12},
  };
  for (const Case &c : cases) {
    StyleConfig *config = [[StyleConfig alloc] init];
    [config setListStyleFontSize:20];
    [config setBlockquoteFontSize:20];
    [config setH1FontSize:20];
    [config setH1LineHeight:10];
    [config setH1LineHeightMode:ENRMLineHeightModeExact];
    [config setListStyleLineHeight:c.listLineHeight];
    [config setListStyleLineHeightMode:c.listMode];
    [config setBlockquoteLineHeight:c.quoteLineHeight];
    [config setBlockquoteLineHeightMode:c.quoteMode];
    NSString *name = [NSString stringWithFormat:@"quote %ld/%.0f, list %ld/%.0f", (long)c.quoteMode, c.quoteLineHeight,
                                                (long)c.listMode, c.listLineHeight];

    for (NSString *leaf in @[ @"Title", @"# Title" ]) {
      CGFloat listInQuote = [self titleHeightInMarkdown:[@"> - " stringByAppendingString:leaf] config:config];
      XCTAssertEqualWithAccuracy(listInQuote, c.listInQuote, 0.5, @"%@, %@", leaf, name);
      CGFloat quoteInList = [self titleHeightInMarkdown:[@"- > " stringByAppendingString:leaf] config:config];
      XCTAssertEqualWithAccuracy(quoteInList, c.quoteInList, 0.5, @"%@, %@", leaf, name);
      CGFloat inGithubQuote = [self titleHeightInGithubQuote:[@"- " stringByAppendingString:leaf] config:config];
      XCTAssertEqualWithAccuracy(inGithubQuote, c.listInGithubQuote, 0.5, @"%@, %@", leaf, name);
    }
  }
}

- (NSParagraphStyle *)styleOf:(NSString *)word inText:(NSAttributedString *)text
{
  NSRange range = [text.string rangeOfString:word];
  XCTAssertNotEqual(range.location, NSNotFound, @"%@", word);
  return [text attribute:NSParagraphStyleAttributeName atIndex:range.location effectiveRange:NULL];
}

// Without a line height, a quote leaves every block its own: an exact heading doesn't cap the text after it.
- (void)testAQuoteWithoutALineHeightLeavesEachBlockItsOwn
{
  StyleConfig *config = [[StyleConfig alloc] init];
  [config setBlockquoteFontSize:20];
  [config setBlockquoteLineHeight:0];
  [config setBlockquoteBorderWidth:3];
  [config setBlockquoteGapWidth:16];
  [config setParagraphLineHeight:40];
  for (NSNumber *level in @[ @1, @2 ]) {
    [config setValue:@20 forKey:[NSString stringWithFormat:@"h%@FontSize", level]];
    [config setValue:@10 forKey:[NSString stringWithFormat:@"h%@LineHeight", level]];
    [config setValue:@(ENRMLineHeightModeExact) forKey:[NSString stringWithFormat:@"h%@LineHeightMode", level]];
  }

  for (NSString *prefix in @[ @"> ", @"> > " ]) {
    NSString *markdown = [@[ @"# first", @"", @"quoted", @"", @"## second", @"", @"after" ]
        componentsJoinedByString:[@"\n" stringByAppendingString:prefix]];
    NSAttributedString *text = ENRMTypographyRender([prefix stringByAppendingString:markdown], config).attributedText;
    for (NSString *heading in @[ @"first", @"second" ]) {
      XCTAssertEqual([self styleOf:heading inText:text].maximumLineHeight, 10, @"%@%@", prefix, heading);
    }
    for (NSString *paragraph in @[ @"quoted", @"after" ]) {
      XCTAssertEqual([self styleOf:paragraph inText:text].minimumLineHeight, 40, @"%@%@", prefix, paragraph);
      XCTAssertEqual([self styleOf:paragraph inText:text].maximumLineHeight, 0, @"%@%@", prefix, paragraph);
      NSUInteger location = [text.string rangeOfString:paragraph].location;
      NSNumber *offset = [text attribute:NSBaselineOffsetAttributeName atIndex:location effectiveRange:NULL];
      XCTAssertGreaterThan(offset.doubleValue, 0, @"%@%@", prefix, paragraph);
    }
    CGFloat indent = [self styleOf:@"first" inText:text].headIndent;
    XCTAssertGreaterThan(indent, 0);
    for (NSString *word in @[ @"quoted", @"second", @"after" ]) {
      XCTAssertEqual([self styleOf:word inText:text].headIndent, indent, @"%@%@", prefix, word);
    }
  }
}

// Its spacers are capped, but without an exact heading it lays out as it always has: the style its
// first block starts with covers the quote.
- (void)testAQuoteWithoutALineHeightOrAnExactHeadingKeepsItsLayout
{
  StyleConfig *config = [[StyleConfig alloc] init];
  [config setBlockquoteLineHeight:0];
  [config setParagraphLineHeight:40];
  [config setH1FontSize:20];
  [config setH1LineHeight:26];
  [config setH1MarginTop:12];
  [config setH1MarginBottom:8];
  NSAttributedString *text = ENRMTypographyRender(@"> # first\n> \n> quoted", config).attributedText;

  XCTAssertEqual([self styleOf:@"quoted" inText:text].minimumLineHeight,
                 [self styleOf:@"first" inText:text].minimumLineHeight);
}

- (void)testAnAttachmentInANestedExactQuoteKeepsTheFloor
{
  StyleConfig *config = [[StyleConfig alloc] init];
  [config setBlockquoteLineHeight:18];
  [config setBlockquoteLineHeightMode:ENRMLineHeightModeExact];
  NSAttributedString *text =
      ENRMTypographyRender(@"> > plain\n> >\n> > image ![i](https://example.com/i.png) here", config).attributedText;

  XCTAssertEqual([self styleOf:@"plain" inText:text].maximumLineHeight, 18);
  XCTAssertEqual([self styleOf:@"image" inText:text].minimumLineHeight, 18);
  XCTAssertEqual([self styleOf:@"image" inText:text].maximumLineHeight, 0);
}

- (void)testACodeBlockInAListInAnExactGithubQuoteKeepsTheFloor
{
  StyleConfig *config = [[StyleConfig alloc] init];
  [config setBlockquoteLineHeight:14];
  [config setBlockquoteLineHeightMode:ENRMLineHeightModeExact];
  MarkdownASTNode *ast = [[[ENRMMarkdownParser alloc] init] parseMarkdown:@"- item\n\n  ```\n  code\n  ```"
                                                                    flags:[ENRMMd4cFlags defaultFlags]
                                                                    isGFM:YES];
  NSAttributedString *text =
      ENRMRenderBlockquoteContentNodes(ast.children, config, YES, 0, NSLineBreakStrategyStandard, 0).attributedText;

  XCTAssertEqual([self styleOf:@"item" inText:text].maximumLineHeight, 14);
  XCTAssertEqual([self styleOf:@"code" inText:text].minimumLineHeight, 14);
  XCTAssertEqual([self styleOf:@"code" inText:text].maximumLineHeight, 0);
}

template <typename Block> static void ENRMSetTypography(Block &block, float letterSpacing)
{
  block.letterSpacing = letterSpacing;
  block.lineHeightMode = "exact";
}

- (void)testEveryTextBlocksPropsReachTheConfigAndItsCopy
{
  facebook::react::EnrichedMarkdownTextMarkdownStyleStruct oldStyle{};
  facebook::react::EnrichedMarkdownTextMarkdownStyleStruct newStyle{};
  ENRMSetTypography(newStyle.paragraph, 1);
  ENRMSetTypography(newStyle.h1, 2);
  ENRMSetTypography(newStyle.h2, 3);
  ENRMSetTypography(newStyle.h3, 4);
  ENRMSetTypography(newStyle.h4, 5);
  ENRMSetTypography(newStyle.h5, 6);
  ENRMSetTypography(newStyle.h6, 7);
  ENRMSetTypography(newStyle.blockquote, 8);
  ENRMSetTypography(newStyle.list, 9);
  StyleConfig *config = [[StyleConfig alloc] init];
  XCTAssertTrue(applyMarkdownStyleToConfig(config, newStyle, oldStyle));

  NSArray<NSString *> *blocks =
      @[ @"paragraph", @"h1", @"h2", @"h3", @"h4", @"h5", @"h6", @"blockquote", @"listStyle" ];
  for (StyleConfig *each in @[ config, [config copy] ]) {
    [blocks enumerateObjectsUsingBlock:^(NSString *block, NSUInteger index, BOOL *) {
      NSString *spacing = [block stringByAppendingString:@"LetterSpacing"];
      XCTAssertEqualObjects([each valueForKey:spacing], @(index + 1), @"%@", spacing);
      NSString *mode = [block stringByAppendingString:@"LineHeightMode"];
      XCTAssertEqualObjects([each valueForKey:mode], @(ENRMLineHeightModeExact), @"%@", mode);
    }];
  }
}

- (void)testLetterSpacingIsKernForItsBlock
{
  StyleConfig *config = [[StyleConfig alloc] init];
  [config setH1LetterSpacing:-0.8];
  [config setParagraphLetterSpacing:1.5];
  NSString *markdown = @"# Title\n\nBody text";

  XCTAssertEqualWithAccuracy([self kernOf:@"Title" inMarkdown:markdown config:config], -0.8, 0.001);
  XCTAssertEqualWithAccuracy([self kernOf:@"Body" inMarkdown:markdown config:config], 1.5, 0.001);
}

// Letter spacing is a length, so inline code and superscript in a smaller size keep the block's.
- (void)testInlineRunsInAnotherSizeKeepTheBlocksKern
{
  StyleConfig *config = [[StyleConfig alloc] init];
  [config setParagraphFontSize:16];
  [config setParagraphLetterSpacing:1.6];
  [config setCodeFontSize:12];
  ENRMMd4cFlags *flags = [ENRMMd4cFlags defaultFlags];
  flags.superscript = YES;
  NSAttributedString *text = ENRMTypographyRenderWithFlags(@"Body `code` x^sup^", config, flags).attributedText;

  for (NSString *word in @[ @"Body", @"code", @"sup" ]) {
    NSRange range = [text.string rangeOfString:word];
    XCTAssertNotEqual(range.location, NSNotFound, @"%@", word);
    CGFloat kern = [[text attribute:NSKernAttributeName atIndex:range.location effectiveRange:NULL] doubleValue];
    XCTAssertEqualWithAccuracy(kern, 1.6, 0.001, @"%@", word);
  }
}

// The font's own line height is taller than an exact 12-point line, so the box would spill onto the next line.
- (void)testInlineCodeBackgroundStaysInsideAnExactLine
{
  StyleConfig *config = [[StyleConfig alloc] init];
  [config setParagraphFontSize:16];
  [config setParagraphLineHeight:12];
  [config setParagraphLineHeightMode:ENRMLineHeightModeExact];
  [config setCodeBackgroundColor:[UIColor colorWithRed:1 green:0 blue:0 alpha:1]];
  NSTextStorage *storage =
      [[NSTextStorage alloc] initWithAttributedString:ENRMTypographyRender(@"`code`", config).attributedText];
  NSTextContainer *container = [[NSTextContainer alloc] initWithSize:CGSizeMake(200, CGFLOAT_MAX)];
  container.lineFragmentPadding = 0;
  NSLayoutManager *manager = [[NSLayoutManager alloc] init];
  [manager addTextContainer:container];
  [storage addLayoutManager:manager];
  [manager ensureLayoutForTextContainer:container];

  NSMutableData *pixels = [NSMutableData dataWithLength:200 * 40 * 4];
  CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
  CGContextRef bitmap = CGBitmapContextCreate(pixels.mutableBytes, 200, 40, 8, 200 * 4, colorSpace,
                                              (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
  CGColorSpaceRelease(colorSpace);
  // Flipped like a UIKit context, so pixel rows run top to bottom as the layout's lines do.
  CGContextTranslateCTM(bitmap, 0, 40);
  CGContextScaleCTM(bitmap, 1, -1);
  UIGraphicsPushContext(bitmap);
  [[[CodeBackground alloc] initWithConfig:config] drawBackgroundsForGlyphRange:NSMakeRange(0, manager.numberOfGlyphs)
                                                                 layoutManager:manager
                                                                 textContainer:container
                                                                       atPoint:CGPointZero];
  UIGraphicsPopContext();
  CGContextRelease(bitmap);
  BOOL (^rowIsPainted)(NSInteger) = ^BOOL(NSInteger y) {
    const uint8_t *row = (const uint8_t *)pixels.bytes + y * 200 * 4;
    for (NSInteger x = 0; x < 200; x++) {
      if (row[x * 4 + 3] > 200) {
        return YES;
      }
    }
    return NO;
  };

  XCTAssertTrue(rowIsPainted(6));
  for (NSInteger y = 13; y < 24; y++) {
    XCTAssertFalse(rowIsPainted(y), @"row %ld", (long)y);
  }
}

- (void)testNoLetterSpacingAddsNoKern
{
  NSAttributedString *text = ENRMTypographyRender(@"Body text", [[StyleConfig alloc] init]).attributedText;
  XCTAssertNil([text attribute:NSKernAttributeName atIndex:0 effectiveRange:NULL]);
}

// A cell renders as a paragraph, but takes its typography from the table.
- (void)testTableCellsDontTakeTheParagraphsTypography
{
  StyleConfig *config = [[StyleConfig alloc] init];
  [config setParagraphFontSize:20];
  [config setParagraphLetterSpacing:4];
  [config setParagraphLineHeight:10];
  [config setParagraphLineHeightMode:ENRMLineHeightModeExact];
  [config setTableFontSize:20];
  [config setTableLineHeight:10];
  [config setTableColor:[UIColor blackColor]];
  [config setTableHeaderTextColor:[UIColor blackColor]];
  MarkdownASTNode *ast = [[[ENRMMarkdownParser alloc] init] parseMarkdown:@"| head |\n| --- |\n| body |\n"
                                                                    flags:[ENRMMd4cFlags defaultFlags]
                                                                    isGFM:YES];
  TableContainerView *table = [[TableContainerView alloc] initWithConfig:config];
  [table applyTableNode:ast.children.firstObject];

  NSArray<NSArray<NSDictionary *> *> *rows = [table rowDictionariesForHTML];
  XCTAssertEqual(rows.count, 2u);
  for (NSArray<NSDictionary *> *row in rows) {
    NSAttributedString *cell = row.firstObject[@"attributedText"];
    XCTAssertGreaterThan(cell.length, 0u);
    NSParagraphStyle *style = [cell attribute:NSParagraphStyleAttributeName atIndex:0 effectiveRange:NULL];
    XCTAssertEqual(style.maximumLineHeight, 0);
    XCTAssertNil([cell attribute:NSKernAttributeName atIndex:0 effectiveRange:NULL]);
  }
}

- (void)testRestoringAScopeRestoresItsLetterSpacing
{
  UIFont *font = [UIFont systemFontOfSize:16];
  for (NSArray<NSNumber *> *pair in @[ @[ @1.5, @0 ], @[ @0, @1.5 ] ]) {
    RenderContext *context = [RenderContext new];
    void (^setSpacing)(CGFloat) = ^(CGFloat spacing) {
      [context setBlockStyle:BlockTypeParagraph
                        font:font
                       color:[UIColor blackColor]
               letterSpacing:spacing
                headingLevel:0];
    };
    setSpacing(pair[0].doubleValue);
    id scope = [context snapshotScope];
    setSpacing(pair[1].doubleValue);

    [context restoreScope:scope];

    XCTAssertEqual([context getBlockStyle].letterSpacing, pair[0].doubleValue);
    XCTAssertEqual([[context getTextAttributes][NSKernAttributeName] doubleValue], pair[0].doubleValue);
  }
}

- (void)testLetterSpacingScalesLikeTheFont
{
  StyleConfig *config = [[StyleConfig alloc] init];
  [config setParagraphLetterSpacing:1.5];
  [config setFontScaleMultiplier:2];
  XCTAssertEqualWithAccuracy(config.paragraphLetterSpacing, 3, 0.001);
  [config setMaxFontSizeMultiplier:1.5];
  XCTAssertEqualWithAccuracy(config.paragraphLetterSpacing, 2.25, 0.001);
}

// Both change the measured size, so both must change the cached-measurement key.
- (void)testTheStyleFingerprintFollowsTypography
{
  facebook::react::EnrichedMarkdownTextMarkdownStyleStruct style{};
  size_t initial = facebook::react::computeStyleFingerprint(style);
  style.h1.letterSpacing = 1;
  size_t spaced = facebook::react::computeStyleFingerprint(style);
  XCTAssertNotEqual(initial, spaced);
  style.h1.lineHeightMode = "exact";
  XCTAssertNotEqual(spaced, facebook::react::computeStyleFingerprint(style));
}

@end
