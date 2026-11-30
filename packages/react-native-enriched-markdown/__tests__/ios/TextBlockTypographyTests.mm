#include "../../ios/internals/MeasurementCache.h"
#import "../../ios/parser/ENRMMarkdownParser.h"
#import "../../ios/styles/StyleConfig.h"
#import "../../ios/utils/CodeBackground.h"
#import "../../ios/utils/ENRMTextRenderer.h"
#import "../../ios/utils/ENRMTextViewSetup.h"
#import "../../ios/utils/ParagraphStyleUtils.h"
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
