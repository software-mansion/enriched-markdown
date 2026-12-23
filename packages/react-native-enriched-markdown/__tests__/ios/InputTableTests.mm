#import "../../ios/input/ENRMBlockRange.h"
#import "../../ios/input/ENRMBlockStore.h"
#import "../../ios/input/ENRMFormattingStore.h"
#import "../../ios/input/ENRMInputBlockType.h"
#import "../../ios/input/ENRMInputFormatter.h"
#import "../../ios/input/ENRMInputFormatterStyle.h"
#import "../../ios/input/ENRMInputLayoutManager.h"
#import "../../ios/input/ENRMInputParser.h"
#import "../../ios/input/ENRMInputStyleStateBuilder.h"
#import "../../ios/input/ENRMInputTableDrawer.h"
#import "../../ios/input/ENRMInputTableLayout.h"
#import "../../ios/input/ENRMTableCells.h"
#import <XCTest/XCTest.h>

static NSString *const kENRMTableTestMarkdown = @"| a | b |\n| --- | --- |\n| c | d |";

static NSArray<NSDictionary *> *ENRMTableTestEditCases(void)
{
  NSString *packages = @(__FILE__);
  for (NSUInteger level = 0; level < 4; level++) {
    packages = packages.stringByDeletingLastPathComponent;
  }
  NSString *path = [packages stringByAppendingPathComponent:@"core/cpp/tests/fixtures/input/table-edits.json"];
  NSData *data = [NSData dataWithContentsOfFile:path];
  return data == nil ? @[] : [NSJSONSerialization JSONObjectWithData:data options:0 error:nil][@"cases"];
}

typedef NS_ENUM(NSInteger, ENRMTableTestColor) {
  ENRMTableTestColorRed,
  ENRMTableTestColorBlue,
};

static NSArray<NSArray<NSNumber *> *> *ENRMTableTestRuns(UIView *view, ENRMTableTestColor color, BOOL alongY,
                                                         CGFloat at)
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
  size_t fixed = (size_t)(at * format.scale);
  size_t count = alongY ? height : width;
  NSMutableArray *runs = [NSMutableArray array];
  NSInteger start = -1;
  for (size_t step = 0; step <= count; step++) {
    BOOL matches = NO;
    if (step < count) {
      const uint8_t *pixel = bytes + (alongY ? step * width + fixed : fixed * width + step) * 4;
      matches = color == ENRMTableTestColorRed ? pixel[0] > 200 && pixel[1] < 60 && pixel[2] < 60
                                               : pixel[2] > 200 && pixel[0] < 60 && pixel[1] < 60;
    }
    if (matches && start < 0) {
      start = (NSInteger)step;
    } else if (!matches && start >= 0) {
      [runs addObject:@[ @(start / format.scale), @(step / format.scale) ]];
      start = -1;
    }
  }
  return runs;
}

static void ENRMTableTestApplyStyle(ENRMInputFormatterStyle *style)
{
  style.baseFont = [UIFont systemFontOfSize:16];
  style.baseTextColor = [UIColor blackColor];
  style.tableBorderColor = [UIColor redColor];
  style.tableBorderWidth = 1;
  style.tableHeaderBackgroundColor = [UIColor blueColor];
  style.tableHeaderTextColor = nil;
  style.tableCellPaddingHorizontal = 12;
  style.tableCellPaddingVertical = 8;
}

@interface ENRMInputTableUnitTests : XCTestCase
@end

@implementation ENRMInputTableUnitTests

- (ENRMBlockStore *)storeForMarkdown:(NSString *)markdown text:(NSString *__autoreleasing *)text
{
  ENRMParseResult *parsed = [[[ENRMInputParser alloc] init] parseToPlainTextAndRanges:markdown];
  ENRMBlockStore *store = [[ENRMBlockStore alloc] init];
  [store setRanges:parsed.blockRanges];
  [store normalizeToLineBoundsInText:parsed.plainText];
  *text = parsed.plainText;
  return store;
}

- (void)testARowIsOneLineWithATabBetweenItsCells
{
  NSString *text = nil;
  ENRMBlockStore *store = [self storeForMarkdown:@"| a | b | c |\n| :-- | :-: | --: |\n| d | e | f |\n\nx" text:&text];

  XCTAssertEqualObjects(text, @"a\tb\tc\nd\te\tf\nx");
  XCTAssertEqual(store.allRanges.count, 2u);
  for (ENRMBlockRange *row in store.allRanges) {
    XCTAssertEqual(row.type, ENRMInputBlockTypeTableRow);
    XCTAssertEqualObjects(row.alignments, @"lcr");
  }
  XCTAssertEqual(store.allRanges[0].ordinal, 1);
  XCTAssertEqual(store.allRanges[1].ordinal, 2);
  XCTAssertTrue(NSEqualRanges(store.allRanges[1].range, NSMakeRange(6, 5)));
}

- (void)testTwoTablesApartCountTheirRowsFromOne
{
  NSString *text = nil;
  ENRMBlockStore *store = [self storeForMarkdown:@"| a |\n| --- |\n| b |\n\nx\n\n| c |\n| --: |" text:&text];

  XCTAssertEqualObjects(text, @"a\nb\nx\nc");
  XCTAssertEqual(store.allRanges.count, 3u);
  XCTAssertEqual(store.allRanges[0].ordinal, 1);
  XCTAssertEqual(store.allRanges[1].ordinal, 2);
  XCTAssertEqual(store.allRanges[2].ordinal, 1);
  XCTAssertEqualObjects(store.allRanges[2].alignments, @"r");
}

- (void)testARowKeepsItsBlockWhenItIsEmpty
{
  XCTAssertTrue(ENRMBlockTypePersistsWhenEmpty(ENRMInputBlockTypeTableRow));
  XCTAssertFalse(ENRMBlockTypeIsIndented(ENRMInputBlockTypeTableRow));
}

- (void)testCellsAreTheRunsBetweenTheTabsOfALine
{
  NSString *text = @"ab\t\tc\nx";
  NSRange line = ENRMTableLineRange(text, 3);
  XCTAssertTrue(NSEqualRanges(line, NSMakeRange(0, 5)));
  XCTAssertEqual(ENRMTableCellCount(text, line), 3u);

  ENRMTableCell atEndOfFirst = ENRMTableCellAtPosition(text, line, 2);
  XCTAssertEqual(atEndOfFirst.index, 0u);
  XCTAssertTrue(NSEqualRanges(atEndOfFirst.range, NSMakeRange(0, 2)));
  ENRMTableCell empty = ENRMTableCellAtPosition(text, line, 3);
  XCTAssertEqual(empty.index, 1u);
  XCTAssertTrue(NSEqualRanges(empty.range, NSMakeRange(3, 0)));

  ENRMTableCell last;
  XCTAssertTrue(ENRMTableCellAtIndex(text, line, 2, &last));
  XCTAssertTrue(NSEqualRanges(last.range, NSMakeRange(4, 1)));
  XCTAssertFalse(ENRMTableCellAtIndex(text, line, 3, &last));

  XCTAssertFalse(ENRMTableRowIsEmpty(text, line));
  XCTAssertTrue(ENRMTableRowIsEmpty(@"\t\t", NSMakeRange(0, 2)));
  XCTAssertEqualObjects(ENRMTableEmptyRowText(3), @"\t\t");
  XCTAssertEqualObjects(ENRMTableTextWithoutCellBreaks(@"a\tb\nc\rd\u2028e\u2029f"), @"a b c d e f");
}

- (void)testAlignmentNamesAndCodes
{
  XCTAssertEqual(ENRMTableAlignmentCode(@"left"), (unichar)'l');
  XCTAssertEqual(ENRMTableAlignmentCode(@"center"), (unichar)'c');
  XCTAssertEqual(ENRMTableAlignmentCode(@"right"), (unichar)'r');
  XCTAssertEqual(ENRMTableAlignmentCode(@"none"), (unichar)'-');
  XCTAssertEqual(ENRMTableAlignmentCode(@"other"), (unichar)'-');
  XCTAssertEqualObjects(ENRMTableAlignmentName('r'), @"right");
  XCTAssertEqualObjects(ENRMTableAlignmentName('-'), @"none");
  XCTAssertEqualObjects(ENRMTableAlignmentsForColumns(@"l", 3), @"l--");
  XCTAssertEqualObjects(ENRMTableAlignmentsForColumns(@"lcr", 2), @"lc");
  XCTAssertEqual(ENRMTableAlignmentAtColumn(@"lc", 5), (unichar)'-');
}

@end

@interface ENRMInputTableLayoutTests : XCTestCase
@end

@implementation ENRMInputTableLayoutTests {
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
  ENRMTableTestApplyStyle(_style);
  _layoutManager.tableDrawer.style = _style;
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
  [_layoutManager ensureLayoutForTextContainer:_textView.textContainer];
}

- (id)attribute:(NSAttributedStringKey)name atIndex:(NSUInteger)index
{
  return [_textView.textStorage attribute:name atIndex:index effectiveRange:NULL];
}

- (ENRMInputTableRowLayout *)rowLayoutAtIndex:(NSUInteger)index
{
  return [self attribute:ENRMTableRowLayoutAttributeName atIndex:index];
}

- (NSParagraphStyle *)paragraphStyleAtIndex:(NSUInteger)index
{
  return [self attribute:NSParagraphStyleAttributeName atIndex:index];
}

- (CGRect)lineRectAtIndex:(NSUInteger)index
{
  return [_layoutManager lineFragmentRectForGlyphAtIndex:[_layoutManager glyphIndexForCharacterAtIndex:index]
                                          effectiveRange:NULL];
}

- (CGRect)textRectForRange:(NSRange)range
{
  NSRange glyphs = [_layoutManager glyphRangeForCharacterRange:range actualCharacterRange:NULL];
  return [_layoutManager boundingRectForGlyphRange:glyphs inTextContainer:_textView.textContainer];
}

- (CGFloat)edge:(NSUInteger)edge ofRowAtIndex:(NSUInteger)index
{
  return [self rowLayoutAtIndex:index].columnEdges[edge].doubleValue;
}

- (void)testTheRowsOfATableShareTheirColumnEdges
{
  [self importMarkdown:@"| a | bbbb |\n| --- | --- |\n| cccccc | d |"];
  XCTAssertEqualObjects(_textView.text, @"a\tbbbb\ncccccc\td");

  ENRMInputTableRowLayout *header = [self rowLayoutAtIndex:0];
  ENRMInputTableRowLayout *body = [self rowLayoutAtIndex:7];
  XCTAssertEqual(header.columnEdges.count, 3u);
  XCTAssertEqualObjects(header.columnEdges, body.columnEdges);
  XCTAssertTrue(header.isHeader);
  XCTAssertFalse(header.isLastRow);
  XCTAssertFalse(body.isHeader);
  XCTAssertTrue(body.isLastRow);
  XCTAssertFalse(header.wraps);

  CGFloat firstColumn = ceil([self textRectForRange:NSMakeRange(7, 6)].size.width);
  XCTAssertEqualWithAccuracy([self edge:1 ofRowAtIndex:0], 1 + 24 + firstColumn, 0.01);
  XCTAssertEqualWithAccuracy(CGRectGetMinX([self textRectForRange:NSMakeRange(0, 1)]), 13, 0.5);
  XCTAssertEqualWithAccuracy(CGRectGetMinX([self textRectForRange:NSMakeRange(7, 6)]), 13, 0.5);
  CGFloat secondColumn = [self edge:1 ofRowAtIndex:0] + 13;
  XCTAssertEqualWithAccuracy(CGRectGetMinX([self textRectForRange:NSMakeRange(2, 4)]), secondColumn, 0.5);
  XCTAssertEqualWithAccuracy(CGRectGetMinX([self textRectForRange:NSMakeRange(14, 1)]), secondColumn, 0.5);
}

- (void)testAColumnWithNoTextKeepsAMinimumWidth
{
  [self importMarkdown:@"|  |  |\n| --- | --- |"];
  XCTAssertEqualObjects(_textView.text, @"\t");

  XCTAssertEqualObjects([self rowLayoutAtIndex:0].columnEdges, (@[ @0, @49, @98 ]));
  XCTAssertEqual([self paragraphStyleAtIndex:0].tabStops.count, 1u);
  XCTAssertEqualWithAccuracy([self paragraphStyleAtIndex:0].tabStops[0].location, 49 + 13, 0.01);
}

- (void)testARightAlignedColumnEndsItsCellsAtTheSameEdge
{
  [self importMarkdown:@"| a | b |\n| --: | --: |\n| cccc | dddd |"];
  XCTAssertEqualObjects(_textView.text, @"a\tb\ncccc\tdddd");

  XCTAssertEqual([self paragraphStyleAtIndex:0].tabStops[0].alignment, NSTextAlignmentRight);
  CGFloat firstEnd = [self edge:1 ofRowAtIndex:0] - 12;
  CGFloat secondEnd = [self edge:2 ofRowAtIndex:0] - 12;
  XCTAssertEqualWithAccuracy(CGRectGetMaxX([self textRectForRange:NSMakeRange(0, 1)]), firstEnd, 1);
  XCTAssertEqualWithAccuracy(CGRectGetMaxX([self textRectForRange:NSMakeRange(4, 4)]), firstEnd, 1);
  XCTAssertEqualWithAccuracy(CGRectGetMaxX([self textRectForRange:NSMakeRange(2, 1)]), secondEnd, 1);
  XCTAssertEqualWithAccuracy(CGRectGetMaxX([self textRectForRange:NSMakeRange(9, 4)]), secondEnd, 1);
}

- (void)testACenteredColumnCentersItsCells
{
  [self importMarkdown:@"| a | b |\n| :-: | :-: |\n| cccc | dddd |"];

  XCTAssertEqual([self paragraphStyleAtIndex:0].tabStops[0].alignment, NSTextAlignmentCenter);
  CGFloat firstMiddle = ([self edge:0 ofRowAtIndex:0] + 1 + [self edge:1 ofRowAtIndex:0]) / 2;
  CGFloat secondMiddle = ([self edge:1 ofRowAtIndex:0] + 1 + [self edge:2 ofRowAtIndex:0]) / 2;
  XCTAssertEqualWithAccuracy(CGRectGetMidX([self textRectForRange:NSMakeRange(0, 1)]), firstMiddle, 1);
  XCTAssertEqualWithAccuracy(CGRectGetMidX([self textRectForRange:NSMakeRange(4, 4)]), firstMiddle, 1);
  XCTAssertEqualWithAccuracy(CGRectGetMidX([self textRectForRange:NSMakeRange(2, 1)]), secondMiddle, 1);
  XCTAssertEqualWithAccuracy(CGRectGetMidX([self textRectForRange:NSMakeRange(9, 4)]), secondMiddle, 1);
}

- (void)testTheHeaderRowIsBoldAndTakesItsOwnTextColor
{
  _style.tableHeaderTextColor = [UIColor greenColor];
  [self importMarkdown:kENRMTableTestMarkdown];

  UIFont *header = [self attribute:NSFontAttributeName atIndex:0];
  UIFont *body = [self attribute:NSFontAttributeName atIndex:4];
  XCTAssertTrue(header.fontDescriptor.symbolicTraits & UIFontDescriptorTraitBold);
  XCTAssertFalse(body.fontDescriptor.symbolicTraits & UIFontDescriptorTraitBold);
  XCTAssertEqualObjects([self attribute:NSForegroundColorAttributeName atIndex:0], [UIColor greenColor]);
  XCTAssertEqualObjects([self attribute:NSForegroundColorAttributeName atIndex:4], [UIColor blackColor]);
}

- (void)testEveryRowIsPaddedAboveAndBelowItsText
{
  [self importMarkdown:[kENRMTableTestMarkdown stringByAppendingString:@"\n\nx"]];
  XCTAssertEqualObjects(_textView.text, @"a\tb\nc\td\nx");

  CGFloat plain = [self lineRectAtIndex:8].size.height;
  XCTAssertEqualWithAccuracy([self lineRectAtIndex:0].size.height, plain + 1 + 16, 0.5);
  XCTAssertEqualWithAccuracy([self lineRectAtIndex:4].size.height, plain + 1 + 16 + 1, 0.5);
  XCTAssertEqualWithAccuracy(CGRectGetMinY([self textRectForRange:NSMakeRange(8, 1)]),
                             CGRectGetMaxY([self lineRectAtIndex:4]), 0.5);
}

- (void)testATableDrawsItsGridAndItsHeaderBackground
{
  [self importMarkdown:[NSString stringWithFormat:@"x\n\n%@\n\ny", kENRMTableTestMarkdown]];
  XCTAssertEqualObjects(_textView.text, @"x\na\tb\nc\td\ny");
  CGRect header = [self lineRectAtIndex:2];
  CGRect body = [self lineRectAtIndex:6];
  CGFloat inner = [self edge:1 ofRowAtIndex:2];
  CGFloat outer = [self edge:2 ofRowAtIndex:2];

  for (NSNumber *x in @[ @0.25, @(inner + 0.25), @(outer + 0.25) ]) {
    NSArray<NSArray<NSNumber *> *> *line = ENRMTableTestRuns(_textView, ENRMTableTestColorRed, YES, x.doubleValue);
    XCTAssertEqual(line.count, 1u, @"x %@", x);
    if (line.count == 1) {
      XCTAssertEqualWithAccuracy(line[0][0].doubleValue, CGRectGetMinY(header), 0.5, @"x %@", x);
      XCTAssertEqualWithAccuracy(line[0][1].doubleValue, CGRectGetMaxY(body), 0.5, @"x %@", x);
    }
  }

  NSArray<NSArray<NSNumber *> *> *lines = ENRMTableTestRuns(_textView, ENRMTableTestColorRed, YES, 6);
  XCTAssertEqual(lines.count, 3u);
  if (lines.count == 3) {
    XCTAssertEqualWithAccuracy(lines[0][0].doubleValue, CGRectGetMinY(header), 0.5);
    XCTAssertEqualWithAccuracy(lines[0][1].doubleValue, CGRectGetMinY(header) + 1, 0.5);
    XCTAssertEqualWithAccuracy(lines[1][0].doubleValue, CGRectGetMinY(body), 0.5);
    XCTAssertEqualWithAccuracy(lines[2][1].doubleValue, CGRectGetMaxY(body), 0.5);
  }
  XCTAssertEqual(ENRMTableTestRuns(_textView, ENRMTableTestColorRed, YES, outer + 6).count, 0u);

  NSArray<NSArray<NSNumber *> *> *fill =
      ENRMTableTestRuns(_textView, ENRMTableTestColorBlue, NO, CGRectGetMinY(header) + 4);
  XCTAssertEqual(fill.count, 2u);
  if (fill.count == 2) {
    XCTAssertEqualWithAccuracy(fill[0][0].doubleValue, 1, 0.5);
    XCTAssertEqualWithAccuracy(fill[0][1].doubleValue, inner, 0.5);
    XCTAssertEqualWithAccuracy(fill[1][0].doubleValue, inner + 1, 0.5);
    XCTAssertEqualWithAccuracy(fill[1][1].doubleValue, outer, 0.5);
  }
  XCTAssertEqual(ENRMTableTestRuns(_textView, ENRMTableTestColorBlue, NO, CGRectGetMinY(body) + 4).count, 0u);
}

- (void)testATableWiderThanTheInputWrapsItsRowsInsideOneBox
{
  NSString *wide = @"one two three four five six seven eight nine ten";
  [self importMarkdown:[NSString stringWithFormat:@"| %@ | %@ |\n| --- | --: |\n| c | d |", wide, wide]];
  NSUInteger bodyStart = wide.length * 2 + 2;
  XCTAssertEqualObjects([_textView.text substringFromIndex:bodyStart], @"c\td");

  ENRMInputTableRowLayout *header = [self rowLayoutAtIndex:0];
  XCTAssertTrue(header.wraps);
  XCTAssertEqualObjects(header.columnEdges, (@[ @0, @319 ]));
  XCTAssertEqualObjects([self rowLayoutAtIndex:bodyStart].columnEdges, header.columnEdges);
  NSParagraphStyle *paragraph = [self paragraphStyleAtIndex:0];
  XCTAssertEqual(paragraph.tabStops.count, 0u);
  XCTAssertEqual(paragraph.headIndent, 13);
  XCTAssertEqual(paragraph.firstLineHeadIndent, 13);
  XCTAssertEqual(paragraph.tailIndent, -13);

  NSRange headerGlyphs = [_layoutManager glyphRangeForCharacterRange:NSMakeRange(0, bodyStart - 1)
                                                actualCharacterRange:NULL];
  __block NSUInteger lines = 0;
  [_layoutManager
      enumerateLineFragmentsForGlyphRange:headerGlyphs
                               usingBlock:^(CGRect rect, CGRect usedRect, NSTextContainer *container, NSRange glyphs,
                                            BOOL *stop) {
                                 lines++;
                                 CGFloat start =
                                     rect.origin.x + [self->_layoutManager locationForGlyphAtIndex:glyphs.location].x;
                                 XCTAssertGreaterThanOrEqual(start, 13 - 0.5);
                                 XCTAssertLessThanOrEqual(CGRectGetMaxX(usedRect), 320 - 13 + 0.5);
                               }];
  XCTAssertGreaterThan(lines, 1u);
  CGFloat gap = CGRectGetMinX([self textRectForRange:NSMakeRange(bodyStart + 2, 1)]) -
                CGRectGetMaxX([self textRectForRange:NSMakeRange(bodyStart, 1)]);
  XCTAssertGreaterThanOrEqual(gap, 12);

  CGRect last = [self lineRectAtIndex:bodyStart];
  for (NSNumber *x in @[ @0.25, @319.25 ]) {
    NSArray<NSArray<NSNumber *> *> *line = ENRMTableTestRuns(_textView, ENRMTableTestColorRed, YES, x.doubleValue);
    XCTAssertEqual(line.count, 1u, @"x %@", x);
    if (line.count == 1) {
      XCTAssertEqualWithAccuracy(line[0][0].doubleValue, 0, 0.5, @"x %@", x);
      XCTAssertEqualWithAccuracy(line[0][1].doubleValue, CGRectGetMaxY(last), 0.5, @"x %@", x);
    }
  }

  CGFloat cellEnd = 13 + [@"c" sizeWithAttributes:@{NSFontAttributeName : _style.baseFont}].width;
  CGFloat cellStart = CGRectGetMinX([self textRectForRange:NSMakeRange(bodyStart + 2, 1)]);
  NSArray<NSArray<NSNumber *> *> *breaks = ENRMTableTestRuns(_textView, ENRMTableTestColorRed, NO, CGRectGetMidY(last));
  XCTAssertEqual(breaks.count, 3u);
  if (breaks.count == 3) {
    XCTAssertEqualWithAccuracy(breaks[1][0].doubleValue, (cellEnd + cellStart) / 2, 1.5);
    XCTAssertEqualWithAccuracy(breaks[1][1].doubleValue - breaks[1][0].doubleValue, 1, 0.5);
  }
}

- (void)testAWrappedRowLeavesTheSameGapBetweenCellsInBothDirections
{
  NSString *hebrew = @"\u05e9\u05dc\u05d5\u05dd";
  for (NSString *header in @[ @"a", hebrew ]) {
    [self importMarkdown:[NSString stringWithFormat:@"| %@ |  |  |\n| --- | --- | --- |\n| %@ | 12 | a |\n| "
                                                    @"one two three four five six seven eight | b | c |",
                                                    header, hebrew]];
    NSUInteger start = [_textView.text rangeOfString:@"\n"].location + 1;
    XCTAssertTrue([self rowLayoutAtIndex:start].wraps);
    CGRect first = [self textRectForRange:NSMakeRange(start + 4, 1)];
    CGRect second = [self textRectForRange:NSMakeRange(start + 7, 1)];
    XCTAssertEqualWithAccuracy(first.size.width, 25, 0.01);
    XCTAssertEqualWithAccuracy(second.size.width, 25, 0.01);
    XCTAssertEqual(CGRectGetMinX(second) < CGRectGetMinX(first), header == hebrew);
  }
}

- (NSArray<NSArray<NSNumber *> *> *)inkAcrossRowAtIndex:(NSUInteger)index
{
  CGRect line = [self lineRectAtIndex:index];
  NSMutableArray<NSArray<NSNumber *> *> *ink = [NSMutableArray array];
  for (CGFloat y = CGRectGetMinY(line) + 2; y < CGRectGetMaxY(line) - 2; y++) {
    [ink addObjectsFromArray:ENRMTableTestRuns(_textView, ENRMTableTestColorBlue, NO, y)];
  }
  return ink;
}

- (void)assertColumnsOfRowAtIndex:(NSUInteger)start mirrored:(BOOL)mirrored
{
  ENRMInputTableRowLayout *row = [self rowLayoutAtIndex:start];
  XCTAssertEqual(row.rightToLeft, mirrored);
  XCTAssertEqual([self paragraphStyleAtIndex:start].baseWritingDirection,
                 mirrored ? NSWritingDirectionRightToLeft : NSWritingDirectionLeftToRight);
  NSArray<NSArray<NSNumber *> *> *text = [self inkAcrossRowAtIndex:start];
  for (NSUInteger column = 0; column < 4; column++) {
    CGFloat near = row.columnEdges[column].doubleValue + 13;
    CGFloat far = row.columnEdges[column + 1].doubleValue - 12;
    CGFloat left = mirrored ? 320 - far : near;
    CGFloat right = mirrored ? 320 - near : far;
    CGFloat textLeft = CGFLOAT_MAX;
    CGFloat textRight = 0;
    for (NSArray<NSNumber *> *run in text) {
      if (run[0].doubleValue >= left - 4 && run[1].doubleValue <= right + 4) {
        textLeft = MIN(textLeft, run[0].doubleValue);
        textRight = MAX(textRight, run[1].doubleValue);
      }
    }
    NSArray<NSNumber *> *distances = @[
      @(mirrored ? textRight - right : textLeft - left), @(textLeft - left),
      @((textLeft + textRight) / 2 - (left + right) / 2), @(textRight - right)
    ];
    XCTAssertEqualWithAccuracy(distances[column].doubleValue, 0, 2.5, @"column %lu", (unsigned long)column);
  }
}

- (void)testARightToLeftTableIsMirroredAndKeepsPhysicalAlignments
{
  _style.baseTextColor = [UIColor blueColor];
  [self importMarkdown:
            @"| \u05d0\u05d0\u05d0\u05d0\u05d0 | \u05d1\u05d1\u05d1\u05d1\u05d1 | "
            @"\u05d2\u05d2\u05d2\u05d2\u05d2 | \u05d3\u05d3\u05d3\u05d3\u05d3 |\n"
            @"| --- | :-- | :-: | --: |\n| \u05d0 | \u05d1 | \u05d2 | \u05d3 |\n| a | b | c | d |"];

  [self assertColumnsOfRowAtIndex:24 mirrored:YES];
  [self assertColumnsOfRowAtIndex:32 mirrored:YES];

  ENRMInputTableRowLayout *row = [self rowLayoutAtIndex:24];
  NSArray<NSArray<NSNumber *> *> *lines =
      ENRMTableTestRuns(_textView, ENRMTableTestColorRed, NO, CGRectGetMinY([self lineRectAtIndex:24]) + 4);
  XCTAssertEqual(lines.count, 5u);
  for (NSUInteger index = 0; index < MIN(lines.count, 5u); index++) {
    XCTAssertEqualWithAccuracy(lines[4 - index][1].doubleValue, 320 - row.columnEdges[index].doubleValue, 0.5);
  }
}

- (void)testTheFirstRowWithALetterSetsTheDirectionOfEveryRow
{
  _style.baseTextColor = [UIColor blueColor];
  NSString *body = @"| --- | :-- | :-: | --: |\n| \u05d0 | \u05d1 | \u05d2 | \u05d3 |\n| a | b | c | d |";
  [self importMarkdown:[@"| aaaaa | bbbbb | ccccc | ddddd |\n" stringByAppendingString:body]];
  [self assertColumnsOfRowAtIndex:24 mirrored:NO];
  [self assertColumnsOfRowAtIndex:32 mirrored:NO];

  [self importMarkdown:[@"| 11111 | 22222 | 33333 | 44444 |\n" stringByAppendingString:body]];
  [self assertColumnsOfRowAtIndex:24 mirrored:YES];
  [self assertColumnsOfRowAtIndex:32 mirrored:YES];
}

- (void)testATableWithNoLettersTakesTheDirectionOfTheInput
{
  _style.layoutDirection = NSWritingDirectionRightToLeft;
  [self importMarkdown:@"| 1 | 2 |\n| --- | --- |"];
  XCTAssertTrue([self rowLayoutAtIndex:0].rightToLeft);

  _style.writingDirectionMode = ENRMWritingDirectionModeLTR;
  [self importMarkdown:@"| \u05d0 | 2 |\n| --- | --- |"];
  XCTAssertFalse([self rowLayoutAtIndex:0].rightToLeft);
}

- (void)testALinkInTheHeaderKeepsItsColorWhenItIsTheTextColor
{
  _style.linkColor = _style.baseTextColor;
  _style.tableHeaderTextColor = [UIColor redColor];

  [self importMarkdown:@"| a [b](https://x.io) |\n| --- |"];

  XCTAssertEqualObjects([self attribute:NSForegroundColorAttributeName atIndex:0], [UIColor redColor]);
  XCTAssertEqualObjects([self attribute:NSForegroundColorAttributeName atIndex:2], _style.baseTextColor);
}

- (void)testTheHeaderBackgroundIsPaintedBelowTheBackgroundOfItsText
{
  _style.linkBackgroundColor = [UIColor redColor];
  _style.tableBorderColor = nil;

  [self importMarkdown:@"| [link](https://x.io) |\n| --- |"];

  CGRect text = [self textRectForRange:NSMakeRange(0, 4)];
  XCTAssertGreaterThan(ENRMTableTestRuns(_textView, ENRMTableTestColorRed, YES, CGRectGetMinX(text) + 1).count, 0u);
}

- (void)testATableThatFitsAgainGoesBackToColumns
{
  NSString *wide = @"one two three four five six seven eight nine ten";
  [self importMarkdown:[NSString stringWithFormat:@"| %@ | %@ |\n| --- | --- |", wide, wide]];
  XCTAssertTrue([self rowLayoutAtIndex:0].wraps);

  [self importMarkdown:kENRMTableTestMarkdown];

  XCTAssertFalse([self rowLayoutAtIndex:0].wraps);
  XCTAssertEqual([self paragraphStyleAtIndex:0].tabStops.count, 1u);
  XCTAssertEqual([self paragraphStyleAtIndex:0].tailIndent, 0);
}

- (void)testTextBesideATableKeepsItsOwnParagraphStyle
{
  [self importMarkdown:[NSString stringWithFormat:@"x\n\n%@\n\ny", kENRMTableTestMarkdown]];

  XCTAssertNil([self rowLayoutAtIndex:0]);
  XCTAssertNil([self rowLayoutAtIndex:10]);
  XCTAssertEqual([self paragraphStyleAtIndex:0].tabStops.count, 0u);
  XCTAssertEqual([self paragraphStyleAtIndex:10].firstLineHeadIndent, 0);
  XCTAssertEqualWithAccuracy(CGRectGetMinX([self textRectForRange:NSMakeRange(10, 1)]), 0, 0.5);
}

@end

@protocol ENRMTableTestInput <ENRMInputStyleStateDataSource>
- (void)setValue:(NSString *)markdown;
- (NSString *)currentMarkdown;
- (void)insertTable:(NSInteger)rows columns:(NSInteger)columns;
- (void)insertTableRow;
- (void)insertTableColumn;
- (void)removeTableRow;
- (void)removeTableColumn;
- (void)setTableColumnAlignment:(NSString *)alignment;
- (void)toggleBold;
- (void)toggleHeading:(NSInteger)level;
- (void)toggleUnorderedList;
- (void)toggleOrderedList;
- (void)toggleBlockquote;
- (void)toggleCodeBlock;
- (void)toggleTaskList;
- (void)indentList;
- (void)outdentList;
- (void)insertText:(NSString *)text;
- (void)pasteMarkdown:(NSString *)markdown;
- (NSString *)plainTextForSelectedRange;
- (NSString *)markdownForSelectedRange;
- (CGSize)measureSize:(CGFloat)maxWidth;
- (void)applyFormatting;
- (void)_performRelayout;
- (BOOL)textView:(UITextView *)textView shouldChangeTextInRange:(NSRange)range replacementText:(NSString *)text;
- (void)textViewDidChange:(UITextView *)textView;
- (void)textViewDidChangeSelection:(UITextView *)textView;
@end

@interface UITextView (ENRMTableTestKeys)
- (void)enrmTab:(nullable UIKeyCommand *)command;
- (void)enrmBacktab:(nullable UIKeyCommand *)command;
@end

@interface ENRMInputTableEditingTests : XCTestCase
@end

@implementation ENRMInputTableEditingTests {
  UIView<ENRMTableTestInput> *_input;
  UITextView *_textView;
  ENRMBlockStore *_blockStore;
  ENRMFormattingStore *_formattingStore;
  NSMutableArray<NSValue *> *_editedRanges;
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
  ENRMTableTestApplyStyle([_input valueForKey:@"formatterStyle"]);
}

- (void)select:(NSRange)range
{
  _textView.selectedRange = range;
  [_input textViewDidChangeSelection:_textView];
}

- (void)caret:(NSUInteger)caret
{
  [self select:NSMakeRange(caret, 0)];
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

- (void)pressReturn
{
  [self typeText:@"\n"];
}

- (void)deleteRange:(NSRange)range
{
  if (![_input textView:_textView shouldChangeTextInRange:range replacementText:@""]) {
    return;
  }
  UITextPosition *start = [_textView positionFromPosition:_textView.beginningOfDocument
                                                   offset:(NSInteger)range.location];
  UITextPosition *end = [_textView positionFromPosition:start offset:(NSInteger)range.length];
  [_textView replaceRange:[_textView textRangeFromPosition:start toPosition:end] withText:@""];
  [self finishEdit];
}

- (void)pressBackspace
{
  NSRange selection = _textView.selectedRange;
  if (selection.length == 0 && selection.location == 0) {
    [_textView deleteBackward];
    [self finishEdit];
    return;
  }
  [self deleteRange:selection.length > 0 ? selection : NSMakeRange(selection.location - 1, 1)];
}

- (void)pressForwardDelete
{
  NSRange selection = _textView.selectedRange;
  if (selection.length == 0 && selection.location >= _textView.text.length) {
    return;
  }
  [self deleteRange:selection.length > 0 ? selection : NSMakeRange(selection.location, 1)];
}

- (NSUInteger)caretOffset
{
  XCTAssertEqual(_textView.selectedRange.length, 0u);
  return _textView.selectedRange.location;
}

- (ENRMInputStyleSnapshot)state
{
  return [ENRMInputStyleStateBuilder snapshotAtCurrentCursor:_input];
}

- (NSUInteger)rowBlockCount
{
  NSUInteger count = 0;
  for (ENRMBlockRange *block in _blockStore.allRanges) {
    if (block.type == ENRMInputBlockTypeTableRow) {
      count++;
    }
  }
  return count;
}

- (id)attribute:(NSAttributedStringKey)name atIndex:(NSUInteger)index
{
  return [_textView.textStorage attribute:name atIndex:index effectiveRange:NULL];
}

- (CGRect)caretRectAtIndex:(NSUInteger)index
{
  [_textView.layoutManager ensureLayoutForTextContainer:_textView.textContainer];
  return [_textView caretRectForPosition:[_textView positionFromPosition:_textView.beginningOfDocument
                                                                  offset:(NSInteger)index]];
}

#pragma mark - Import and state

- (void)testATableImportsAsRowsAndExportsUnchanged
{
  [_input setValue:kENRMTableTestMarkdown];

  XCTAssertEqualObjects(_textView.text, @"a\tb\nc\td");
  XCTAssertEqual([self rowBlockCount], 2u);
  XCTAssertEqualObjects([_input currentMarkdown], kENRMTableTestMarkdown);
}

- (void)testAnAlignedTableKeepsItsAlignments
{
  NSString *markdown = @"| a | b | c |\n| :-- | :-: | --: |\n| d | e | f |";
  [_input setValue:markdown];

  for (ENRMBlockRange *row in _blockStore.allRanges) {
    XCTAssertEqualObjects(row.alignments, @"lcr");
  }
  XCTAssertEqualObjects([_input currentMarkdown], markdown);
}

- (void)testTheStateReportsTheCellWithTheCaret
{
  [_input setValue:@"| a | b |\n| --- | --: |\n| c | d |"];

  [self caret:7];
  ENRMInputStyleSnapshot state = [self state];
  XCTAssertTrue(state.table);
  XCTAssertEqual(state.tableRow, 1);
  XCTAssertEqual(state.tableColumn, 1);
  XCTAssertEqual(state.tableAlignment, "right");

  [self caret:0];
  state = [self state];
  XCTAssertTrue(state.table);
  XCTAssertEqual(state.tableRow, 0);
  XCTAssertEqual(state.tableColumn, 0);
  XCTAssertEqual(state.tableAlignment, "none");
}

- (void)testTheStateReportsNoTableOnAnyOtherLine
{
  [_input setValue:[@"text\n\n" stringByAppendingString:kENRMTableTestMarkdown]];

  [self caret:1];

  ENRMInputStyleSnapshot state = [self state];
  XCTAssertFalse(state.table);
  XCTAssertEqual(state.tableRow, 0);
  XCTAssertEqual(state.tableColumn, 0);
  XCTAssertEqual(state.tableAlignment, "none");
}

#pragma mark - Typing

- (void)testTypingGoesIntoTheCellWithTheCaret
{
  [_input setValue:kENRMTableTestMarkdown];

  [self caret:1];
  [self typeText:@"x"];

  XCTAssertEqualObjects(_textView.text, @"ax\tb\nc\td");
  XCTAssertEqualObjects([_input currentMarkdown], @"| ax | b |\n| --- | --- |\n| c | d |");
}

- (void)testTypingGoesIntoAnEmptyCell
{
  [_input setValue:@"| a |  |\n| --- | --- |\n| c | d |"];

  [self caret:2];
  [self typeText:@"x"];

  XCTAssertEqualObjects([_input currentMarkdown], @"| a | x |\n| --- | --- |\n| c | d |");
}

- (void)testTypedTextKeepsTheRowLayoutAndTheHeaderFont
{
  [_input setValue:kENRMTableTestMarkdown];

  [self caret:1];
  [self typeText:@"x"];
  [self caret:6];
  [self typeText:@"y"];

  XCTAssertNotNil([self attribute:ENRMTableRowLayoutAttributeName atIndex:1]);
  XCTAssertNotNil([self attribute:ENRMTableRowLayoutAttributeName atIndex:6]);
  UIFont *header = [self attribute:NSFontAttributeName atIndex:1];
  UIFont *body = [self attribute:NSFontAttributeName atIndex:6];
  XCTAssertTrue(header.fontDescriptor.symbolicTraits & UIFontDescriptorTraitBold);
  XCTAssertFalse(body.fontDescriptor.symbolicTraits & UIFontDescriptorTraitBold);
  XCTAssertEqualObjects([_input currentMarkdown], @"| ax | b |\n| --- | --- |\n| cy | d |");
}

- (void)testTheTypingAttributesCarryTheRowLayoutOnlyInsideATable
{
  [_input setValue:[kENRMTableTestMarkdown stringByAppendingString:@"\n\nx"]];

  [self caret:4];
  XCTAssertNotNil(_textView.typingAttributes[ENRMTableRowLayoutAttributeName]);
  [self typeText:@"y"];
  XCTAssertNotNil(_textView.typingAttributes[ENRMTableRowLayoutAttributeName]);

  [self caret:10];
  XCTAssertNil(_textView.typingAttributes[ENRMTableRowLayoutAttributeName]);
}

- (void)testATabOrALineBreakInInsertedTextBecomesASpace
{
  [_input setValue:kENRMTableTestMarkdown];

  [self caret:1];
  [_input pasteMarkdown:@"x\ny"];

  XCTAssertEqualObjects(_textView.text, @"ax y\tb\nc\td");
  XCTAssertEqual([self caretOffset], 4u);

  [self typeText:@"p\tq"];

  XCTAssertEqualObjects(_textView.text, @"ax yp q\tb\nc\td");
  XCTAssertEqual([self caretOffset], 7u);

  [_input insertText:@"\nz"];

  XCTAssertEqualObjects(_textView.text, @"ax yp q z\tb\nc\td");
  XCTAssertEqual([self rowBlockCount], 2u);
}

- (void)pasteDashesAt:(NSUInteger)caret
{
  UIWindow *window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 320, 300)];
  for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
    if ([scene isKindOfClass:[UIWindowScene class]]) {
      window.windowScene = (UIWindowScene *)scene;
      break;
    }
  }
  [window makeKeyAndVisible];
  [window addSubview:_input];
  [_textView becomeFirstResponder];
  [self addTeardownBlock:^{
    [self->_textView resignFirstResponder];
    [self->_input removeFromSuperview];
    window.hidden = YES;
  }];
  [self caret:caret];
  [_input pasteMarkdown:@"--"];
  [self finishEdit];
}

- (void)testPastedDashesLandAsTheyAre
{
  [self pasteDashesAt:0];

  XCTAssertEqualObjects(_textView.text, @"--");
  XCTAssertEqualObjects([_input currentMarkdown], @"\\--");
}

- (void)testPastedDashesAboveATableKeepTheTable
{
  [_input setValue:[@"Aaaa\n\n" stringByAppendingString:kENRMTableTestMarkdown]];
  XCTAssertEqualObjects(_textView.text, @"Aaaa\na\tb\nc\td");

  [self pasteDashesAt:4];

  XCTAssertEqualObjects(_textView.text, @"Aaaa--\na\tb\nc\td");
  XCTAssertEqual([self rowBlockCount], 2u);
  XCTAssertEqualObjects([_input currentMarkdown], [@"Aaaa--\n\n" stringByAppendingString:kENRMTableTestMarkdown]);
}

- (void)testPastedDashesInAHeaderCellKeepTheRowsBelow
{
  [_input setValue:@"|  |  |\n| --- | --- |\n|  |  |\n|  |  |"];

  [self pasteDashesAt:0];

  XCTAssertEqualObjects(_textView.text, @"--\t\n\t\n\t");
  XCTAssertEqual([self rowBlockCount], 3u);
  XCTAssertEqualObjects([_input currentMarkdown], @"| \\-- |  |\n| --- | --- |\n|  |  |\n|  |  |");
}

- (void)testPastedDashesInABodyCellKeepTheTable
{
  [_input setValue:@"|  |  |\n| --- | --- |\n|  |  |\n|  |  |"];

  [self pasteDashesAt:2];

  XCTAssertEqualObjects(_textView.text, @"\t\n--\t\n\t");
  XCTAssertEqual([self rowBlockCount], 3u);
}

- (void)testPastedTextKeepsItsStylesAndDropsItsBlocks
{
  [_input setValue:kENRMTableTestMarkdown];

  [self caret:1];
  [_input pasteMarkdown:@"# **x**"];

  XCTAssertEqualObjects([_input currentMarkdown], @"| a**x** | b |\n| --- | --- |\n| c | d |");
}

- (void)testATypedPipeIsEscaped
{
  [_input setValue:kENRMTableTestMarkdown];

  [self caret:1];
  [self typeText:@"|"];

  XCTAssertEqualObjects([_input currentMarkdown], @"| a\\| | b |\n| --- | --- |\n| c | d |");
}

#pragma mark - Return and Tab

- (void)testReturnMovesToTheEndOfTheNextCell
{
  [_input setValue:kENRMTableTestMarkdown];

  [self caret:0];
  [self pressReturn];

  XCTAssertEqualObjects(_textView.text, @"a\tb\nc\td");
  XCTAssertEqual([self caretOffset], 3u);

  [self pressReturn];

  XCTAssertEqual([self caretOffset], 5u);
}

- (void)testReturnInTheLastCellAddsARow
{
  [_input setValue:kENRMTableTestMarkdown];

  [self caret:7];
  [self pressReturn];

  XCTAssertEqualObjects(_textView.text, @"a\tb\nc\td\n\t");
  XCTAssertEqual([self caretOffset], 8u);
  XCTAssertEqual([self rowBlockCount], 3u);
  XCTAssertTrue([self state].table);
  XCTAssertEqual([self state].tableRow, 2);
}

- (void)testReturnInALastRowWithNothingInItEndsTheTable
{
  [_input setValue:kENRMTableTestMarkdown];

  [self caret:7];
  [self pressReturn];
  [self pressReturn];

  XCTAssertEqualObjects(_textView.text, @"a\tb\nc\td\n");
  XCTAssertEqual([self caretOffset], 8u);
  XCTAssertFalse([self state].table);

  [self typeText:@"x"];

  XCTAssertEqualObjects([_input currentMarkdown], [kENRMTableTestMarkdown stringByAppendingString:@"\n\nx"]);
  XCTAssertNil([self attribute:ENRMTableRowLayoutAttributeName atIndex:8]);
}

- (void)testReturnWalksThroughAnEmptyRowThatIsNotTheLastOne
{
  [_input setValue:@"| a | b |\n| --- | --- |\n|  |  |\n| c | d |"];

  [self caret:4];
  [self pressReturn];
  XCTAssertEqual([self caretOffset], 5u);
  [self pressReturn];
  XCTAssertEqual([self caretOffset], 7u);

  XCTAssertEqualObjects(_textView.text, @"a\tb\n\t\nc\td");
}

- (void)testTabAndShiftTabMoveBetweenCells
{
  [_input setValue:kENRMTableTestMarkdown];

  [self caret:0];
  [_textView enrmTab:nil];
  XCTAssertEqual([self caretOffset], 3u);
  [_textView enrmTab:nil];
  XCTAssertEqual([self caretOffset], 5u);
  [_textView enrmBacktab:nil];
  XCTAssertEqual([self caretOffset], 3u);
  [_textView enrmBacktab:nil];
  XCTAssertEqual([self caretOffset], 1u);
  [_textView enrmBacktab:nil];
  XCTAssertEqual([self caretOffset], 1u);

  XCTAssertEqualObjects(_textView.text, @"a\tb\nc\td");
  XCTAssertEqualObjects([_input currentMarkdown], kENRMTableTestMarkdown);
}

- (void)testATypedTabMovesToTheNextCell
{
  [_input setValue:kENRMTableTestMarkdown];

  [self caret:0];
  [self typeText:@"\t"];

  XCTAssertEqualObjects(_textView.text, @"a\tb\nc\td");
  XCTAssertEqual([self caretOffset], 3u);
}

- (void)testTabInTheLastCellAddsARowEvenFromAnEmptyRow
{
  [_input setValue:kENRMTableTestMarkdown];

  [self caret:7];
  [_textView enrmTab:nil];
  [_textView enrmTab:nil];
  [_textView enrmTab:nil];

  XCTAssertEqualObjects(_textView.text, @"a\tb\nc\td\n\t\n\t");
  XCTAssertEqual([self rowBlockCount], 4u);
}

- (void)testTabOutsideATableStillIndentsAList
{
  [_input setValue:@"- a\n- b"];

  [self caret:3];
  [_textView enrmTab:nil];

  XCTAssertEqualObjects([_input currentMarkdown], @"- a\n  - b");
}

- (void)testANewRowKeepsTheAlignmentsOfItsTable
{
  [_input setValue:@"| a | b |\n| --- | --: |"];

  [self caret:3];
  [self pressReturn];
  [self typeText:@"c"];

  ENRMInputStyleSnapshot state = [self state];
  XCTAssertTrue(state.table);
  XCTAssertEqual(state.tableRow, 1);
  XCTAssertEqual(state.tableColumn, 0);
  XCTAssertEqual(state.tableAlignment, "none");
  XCTAssertEqualObjects([_input currentMarkdown], @"| a | b |\n| --- | --: |\n| c |  |");
}

#pragma mark - Shared edits

- (void)applyEdit:(NSDictionary *)edit
{
  [_input setValue:edit[@"markdown"]];
  XCTAssertEqualObjects(_textView.text, edit[@"text"], @"%@", edit[@"name"]);
  NSUInteger start = [edit[@"select"][0] unsignedIntegerValue];
  NSUInteger end = [edit[@"select"][1] unsignedIntegerValue];
  [self select:NSMakeRange(start, end - start)];

  if ([edit[@"delete"] isEqualToString:@"backward"]) {
    [self pressBackspace];
  } else if (edit[@"delete"] != nil) {
    [self pressForwardDelete];
  } else if (edit[@"type"] != nil) {
    [self typeText:edit[@"type"]];
  } else if (edit[@"paste"] != nil) {
    [_input insertText:edit[@"paste"]];
  } else {
    NSArray<NSNumber *> *size = edit[@"insertTable"];
    [_input insertTable:size[0].integerValue columns:size[1].integerValue];
  }
}

- (void)testTheSharedEditsInAndAroundTables
{
  NSArray<NSDictionary *> *cases = ENRMTableTestEditCases();
  XCTAssertGreaterThan(cases.count, 0u);
  for (NSDictionary *edit in cases) {
    [self applyEdit:edit];

    NSDictionary *result = edit[@"result"];
    XCTAssertEqualObjects(_textView.text, result[@"text"], @"%@", edit[@"name"]);
    XCTAssertEqual([self caretOffset], [result[@"caret"] unsignedIntegerValue], @"%@", edit[@"name"]);
    XCTAssertEqualObjects([_input currentMarkdown], result[@"markdown"], @"%@", edit[@"name"]);
  }
}

- (NSArray<NSString *> *)laidOutGlyphs
{
  NSLayoutManager *layoutManager = _textView.layoutManager;
  [layoutManager ensureLayoutForTextContainer:_textView.textContainer];
  NSMutableArray<NSString *> *glyphs = [NSMutableArray array];
  for (NSUInteger glyph = 0; glyph < layoutManager.numberOfGlyphs; glyph++) {
    CGRect line = [layoutManager lineFragmentRectForGlyphAtIndex:glyph effectiveRange:NULL];
    CGPoint location = [layoutManager locationForGlyphAtIndex:glyph];
    [glyphs addObject:[NSString stringWithFormat:@"%@ %@", NSStringFromCGRect(line), NSStringFromCGPoint(location)]];
  }
  return glyphs;
}

- (void)testTheSharedEditsLeaveTheLayoutOfAFreshPass
{
  for (NSDictionary *edit in ENRMTableTestEditCases()) {
    [self applyEdit:edit];
    NSArray<NSString *> *edited = [self laidOutGlyphs];

    [_input applyFormatting];
    [_input _performRelayout];

    XCTAssertEqualObjects(edited, [self laidOutGlyphs], @"%@", edit[@"name"]);
  }
}

#pragma mark - Deleting

- (void)testBackspaceAtTheStartOfACellMovesToTheCellBefore
{
  [_input setValue:kENRMTableTestMarkdown];

  [self caret:2];
  [self pressBackspace];

  XCTAssertEqualObjects(_textView.text, @"a\tb\nc\td");
  XCTAssertEqual([self caretOffset], 1u);
}

- (void)testBackspaceAtTheStartOfARowMovesToTheRowAbove
{
  [_input setValue:kENRMTableTestMarkdown];

  [self caret:4];
  [self pressBackspace];

  XCTAssertEqualObjects(_textView.text, @"a\tb\nc\td");
  XCTAssertEqual([self caretOffset], 3u);
}

- (void)testBackspaceAtTheStartOfTheTableDoesNothing
{
  NSString *markdown = [@"x\n\n" stringByAppendingString:kENRMTableTestMarkdown];
  [_input setValue:markdown];

  [self caret:2];
  [self pressBackspace];

  XCTAssertEqualObjects(_textView.text, @"x\na\tb\nc\td");
  XCTAssertEqual([self caretOffset], 2u);
  XCTAssertEqualObjects([_input currentMarkdown], markdown);
}

- (void)testBackspaceAtTheStartOfATableThatStartsTheTextDoesNothing
{
  [_input setValue:kENRMTableTestMarkdown];

  [self caret:0];
  [self pressBackspace];

  XCTAssertEqualObjects(_textView.text, @"a\tb\nc\td");
  XCTAssertEqualObjects([_input currentMarkdown], kENRMTableTestMarkdown);
}

- (void)testBackspaceRemovesARowWithNothingInIt
{
  [_input setValue:kENRMTableTestMarkdown];

  [self caret:7];
  [self pressReturn];
  [self pressBackspace];

  XCTAssertEqualObjects(_textView.text, @"a\tb\nc\td");
  XCTAssertEqual([self caretOffset], 7u);
  XCTAssertEqualObjects([_input currentMarkdown], kENRMTableTestMarkdown);
}

- (void)testBackspaceRemovesAnEmptyFirstRowAndStaysAtTheStartOfTheNextOne
{
  [_input setValue:@"|  |  |\n| --- | --- |\n| c | d |"];

  [self caret:0];
  [self pressBackspace];

  XCTAssertEqualObjects(_textView.text, @"c\td");
  XCTAssertEqual([self caretOffset], 0u);
  XCTAssertEqualObjects([_input currentMarkdown], @"| c | d |\n| --- | --- |");
}

- (void)testBackspaceInAnEmptyCellAndAnEmptyLastRow
{
  [_input setValue:@"| a |  |\n| --- | --- |\n|  |  |"];
  XCTAssertEqualObjects(_textView.text, @"a\t\n\t");

  [self caret:2];
  [self pressBackspace];
  XCTAssertEqual([self caretOffset], 1u);
  XCTAssertEqualObjects(_textView.text, @"a\t\n\t");

  [self caret:3];
  [self pressBackspace];
  XCTAssertEqualObjects(_textView.text, @"a\t");
  XCTAssertEqual([self caretOffset], 2u);
}

- (void)testBackspaceInTheOnlyRowWithNothingInItLeavesAParagraph
{
  [_input insertTable:1 columns:2];
  XCTAssertEqualObjects(_textView.text, @"\t");

  [self pressBackspace];

  XCTAssertEqualObjects(_textView.text, @"");
  XCTAssertEqual(_blockStore.allRanges.count, 0u);
  XCTAssertFalse([self state].table);
}

- (void)testBackspaceKeepsTheTextAfterATableOutOfIt
{
  [_input setValue:[kENRMTableTestMarkdown stringByAppendingString:@"\n\nxy"]];

  [self caret:8];
  [self pressBackspace];

  XCTAssertEqualObjects(_textView.text, @"a\tb\nc\td\nxy");
  XCTAssertEqual([self caretOffset], 7u);
}

- (void)testForwardDeleteKeepsATableOutOfTheTextBeforeIt
{
  NSString *markdown = [@"xy\n\n" stringByAppendingString:kENRMTableTestMarkdown];
  [_input setValue:markdown];

  [self caret:2];
  [self pressForwardDelete];

  XCTAssertEqualObjects(_textView.text, @"xy\na\tb\nc\td");
  XCTAssertEqualObjects([_input currentMarkdown], markdown);
}

- (void)testAnEmptyLineBesideATableCanBeDeleted
{
  [_input setValue:[NSString stringWithFormat:@"x\n\n\n%@\n\n\ny", kENRMTableTestMarkdown]];
  XCTAssertEqualObjects(_textView.text, @"x\n\na\tb\nc\td\n\ny");

  [self caret:11];
  [self pressBackspace];
  XCTAssertEqualObjects(_textView.text, @"x\n\na\tb\nc\td\ny");
  XCTAssertEqual([self caretOffset], 10u);

  [self caret:2];
  [self pressForwardDelete];
  XCTAssertEqualObjects(_textView.text, @"x\na\tb\nc\td\ny");
  XCTAssertEqualObjects([_input currentMarkdown],
                        ([NSString stringWithFormat:@"x\n\n%@\n\ny", kENRMTableTestMarkdown]));
}

- (void)testBackspaceInsideACellDeletesACharacter
{
  [_input setValue:kENRMTableTestMarkdown];

  [self caret:3];
  [self pressBackspace];

  XCTAssertEqualObjects(_textView.text, @"a\t\nc\td");
  XCTAssertEqual([self rowBlockCount], 2u);
}

- (void)testAWordOrLineDeleteStaysInsideTheCell
{
  [_input setValue:@"| a b | c d |\n| --- | --- |"];
  XCTAssertEqualObjects(_textView.text, @"a b\tc d");

  [self caret:5];
  [self deleteRange:NSMakeRange(2, 3)];
  XCTAssertEqualObjects(_textView.text, @"a b\t d");
  XCTAssertEqual([self caretOffset], 4u);

  [self caret:0];
  [self deleteRange:NSMakeRange(0, 6)];
  XCTAssertEqualObjects(_textView.text, @"\t d");
  XCTAssertEqual([self caretOffset], 0u);
}

- (void)testForwardDeleteAtTheEndOfACellDoesNothing
{
  [_input setValue:kENRMTableTestMarkdown];

  [self caret:1];
  [self pressForwardDelete];
  [self caret:3];
  [self pressForwardDelete];

  XCTAssertEqualObjects(_textView.text, @"a\tb\nc\td");

  [self caret:0];
  [self pressForwardDelete];

  XCTAssertEqualObjects(_textView.text, @"\tb\nc\td");
}

- (void)testDeletingASelectionAcrossCellsEmptiesThemAndKeepsThemApart
{
  [_input setValue:@"| ab | cd | ef |\n| --- | --- | --- |"];

  [self select:NSMakeRange(1, 6)];
  [self pressBackspace];

  XCTAssertEqualObjects(_textView.text, @"a\t\tf");
  XCTAssertEqual([self caretOffset], 1u);
  XCTAssertEqualObjects([_input currentMarkdown], @"| a |  | f |\n| --- | --- | --- |");
}

- (void)testTypingOverASelectionAcrossCellsGoesIntoTheFirstOfThem
{
  [_input setValue:@"| ab | cd |\n| --- | --- |\n| e | f |"];

  [self select:NSMakeRange(1, 3)];
  [self typeText:@"x"];

  XCTAssertEqualObjects(_textView.text, @"ax\td\ne\tf");
  XCTAssertEqual([self caretOffset], 2u);
  XCTAssertEqualObjects([_input currentMarkdown], @"| ax | d |\n| --- | --- |\n| e | f |");
}

- (void)testDeletingASelectionAcrossRowsKeepsTheRowsApart
{
  [_input setValue:@"| a | b | c |\n| --- | --- | --- |\n| d | e | f |"];

  [self select:NSMakeRange(1, 8)];
  [self pressBackspace];

  XCTAssertEqualObjects(_textView.text, @"a\t\t\n\t\tf");
  XCTAssertEqual([self caretOffset], 1u);
  XCTAssertEqual([self rowBlockCount], 2u);
}

- (void)testDeletingCellsOfABoldRowLeavesNoStyleInTheEmptiedCells
{
  [_input setValue:@"| **ab** | c |\n| --- | --- |\n| d | e |"];

  [self select:NSMakeRange(1, 5)];
  [self pressBackspace];
  XCTAssertEqualObjects(_textView.text, @"a\t\n\te");
  [self caret:2];
  [self typeText:@"x"];

  XCTAssertEqualObjects([_input currentMarkdown], @"| **a** | x |\n| --- | --- |\n|  | e |");
}

- (void)testDeletingASelectionThatStartsInALinkEmptiesEveryCellOfIt
{
  [_input setValue:@"| [ab](https://e.com) | c |\n| --- | --- |\n| d | e |"];

  [self select:NSMakeRange(0, 6)];
  [self pressBackspace];

  XCTAssertEqualObjects(_textView.text, @"\te");
  XCTAssertEqualObjects([_input currentMarkdown], @"|  | e |\n| --- | --- |");
}

- (void)testAWordDeleteStopsAtTheEdgeOfATable
{
  [_input setValue:[NSString stringWithFormat:@"xy\n\n%@\n\nz", kENRMTableTestMarkdown]];
  XCTAssertEqualObjects(_textView.text, @"xy\na\tb\nc\td\nz");

  [self caret:1];
  [self deleteRange:NSMakeRange(1, 3)];
  XCTAssertEqualObjects(_textView.text, @"x\na\tb\nc\td\nz");
  XCTAssertEqual([self caretOffset], 1u);

  [self caret:10];
  [self deleteRange:NSMakeRange(8, 2)];
  XCTAssertEqualObjects(_textView.text, @"x\na\tb\nc\td\nz");
  XCTAssertEqual([self caretOffset], 9u);

  [_input setValue:[NSString stringWithFormat:@"%@\n\n\nz", kENRMTableTestMarkdown]];
  [self caret:8];
  [self deleteRange:NSMakeRange(6, 2)];
  XCTAssertEqualObjects(_textView.text, @"a\tb\nc\td\nz");
  XCTAssertEqual([self caretOffset], 7u);
}

- (void)testComposingOverSelectedRowsKeepsThemApart
{
  [_input setValue:[kENRMTableTestMarkdown stringByAppendingString:@"\n| e | f |"]];

  [self select:NSMakeRange(2, 3)];
  [_textView setMarkedText:@"k" selectedRange:NSMakeRange(1, 0)];
  [_input textViewDidChange:_textView];
  XCTAssertEqualObjects(_textView.text, @"a\tk\n\td\ne\tf");
  [_textView unmarkText];
  [_input textViewDidChange:_textView];

  XCTAssertEqualObjects([_input currentMarkdown], @"| a | k |\n| --- | --- |\n|  | d |\n| e | f |");
}

#pragma mark - Commands

- (void)testInsertTableReplacesAnEmptyLine
{
  [_input insertTable:2 columns:3];

  XCTAssertEqualObjects(_textView.text, @"\t\t\n\t\t");
  XCTAssertEqual([self caretOffset], 0u);
  XCTAssertEqual([self rowBlockCount], 2u);
  ENRMInputStyleSnapshot state = [self state];
  XCTAssertTrue(state.table);
  XCTAssertEqual(state.tableRow, 0);
  XCTAssertEqual(state.tableColumn, 0);
  XCTAssertEqual(state.tableAlignment, "none");
  XCTAssertEqualObjects([_input currentMarkdown], @"|  |  |  |\n| --- | --- | --- |\n|  |  |  |");
}

- (void)testInsertTableGoesBelowALineWithText
{
  [_input setValue:@"text"];

  [self caret:2];
  [_input insertTable:1 columns:2];
  [self typeText:@"a"];

  XCTAssertEqualObjects(_textView.text, @"text\na\t");
  XCTAssertEqualObjects([_input currentMarkdown], @"text\n\n| a |  |\n| --- | --- |");
}

- (void)testInsertTableWithOneCell
{
  [_input insertTable:1 columns:1];
  XCTAssertTrue([self state].table);

  [self typeText:@"a"];

  XCTAssertEqualObjects([_input currentMarkdown], @"| a |\n| --- |");
}

- (void)testInsertTableInsideATableDoesNothing
{
  [_input setValue:kENRMTableTestMarkdown];

  [self caret:1];
  [_input insertTable:2 columns:2];

  XCTAssertEqualObjects(_textView.text, @"a\tb\nc\td");
}

- (void)testInsertTableRowAddsARowBelowTheOneWithTheCaret
{
  [_input setValue:kENRMTableTestMarkdown];

  [self caret:1];
  [_input insertTableRow];

  XCTAssertEqualObjects(_textView.text, @"a\tb\n\t\nc\td");
  XCTAssertEqual([self caretOffset], 4u);
  XCTAssertEqual([self state].tableRow, 1);
}

- (void)testInsertTableColumnAddsAColumnAfterTheOneWithTheCaret
{
  [_input setValue:@"| a | b |\n| :-- | --: |\n| c | d |"];

  [self caret:5];
  [_input insertTableColumn];

  XCTAssertEqualObjects(_textView.text, @"a\t\tb\nc\t\td");
  XCTAssertEqual([self caretOffset], 7u);
  XCTAssertEqualObjects([_input currentMarkdown], @"| a |  | b |\n| :-- | --- | --: |\n| c |  | d |");
}

- (void)testRemoveTableRowRemovesTheRowWithTheCaret
{
  [_input setValue:[kENRMTableTestMarkdown stringByAppendingString:@"\n| e | f |"]];

  [self caret:7];
  [_input removeTableRow];

  XCTAssertEqualObjects(_textView.text, @"a\tb\ne\tf");
  XCTAssertEqual([self caretOffset], 7u);

  [_input removeTableRow];

  XCTAssertEqualObjects(_textView.text, @"a\tb");
  XCTAssertEqual([self caretOffset], 3u);
}

- (void)testRemovingTheHeaderMakesTheNextRowTheHeader
{
  [_input setValue:kENRMTableTestMarkdown];

  [self caret:0];
  [_input removeTableRow];

  XCTAssertEqualObjects([_input currentMarkdown], @"| c | d |\n| --- | --- |");
  UIFont *header = [self attribute:NSFontAttributeName atIndex:0];
  XCTAssertTrue(header.fontDescriptor.symbolicTraits & UIFontDescriptorTraitBold);
}

- (void)testRemovingTheOnlyRowRemovesTheTable
{
  [_input setValue:@"x\n\n| a | b |\n| --- | --- |"];

  [self caret:3];
  [_input removeTableRow];

  XCTAssertEqualObjects(_textView.text, @"x\n");
  XCTAssertFalse([self state].table);
  XCTAssertEqual(_blockStore.allRanges.count, 0u);
}

- (void)testRemovingTheLastRowOfTheTextLeavesTheLineAboveAlone
{
  [_input setValue:[@"x\n\n\n" stringByAppendingString:kENRMTableTestMarkdown]];
  XCTAssertEqualObjects(_textView.text, @"x\n\na\tb\nc\td");

  [self caret:3];
  [_input removeTableRow];
  [_input removeTableRow];

  XCTAssertEqualObjects(_textView.text, @"x\n\n");
  XCTAssertEqual(_blockStore.allRanges.count, 0u);
}

- (void)testRemovingARowLeavesAListItemBelowTheTableAlone
{
  [_input setValue:[kENRMTableTestMarkdown stringByAppendingString:@"\n\n- e"]];
  XCTAssertEqualObjects(_textView.text, @"a\tb\nc\td\ne");

  [self caret:5];
  [_input removeTableRow];

  XCTAssertEqualObjects([_input currentMarkdown], @"| a | b |\n| --- | --- |\n\n- e");
}

- (void)testRemoveTableColumnRemovesTheColumnWithTheCaret
{
  [_input setValue:@"| a | b | c |\n| :-- | :-: | --: |\n| d | e | f |"];

  [self caret:3];
  [_input removeTableColumn];

  XCTAssertEqualObjects([_input currentMarkdown], @"| a | c |\n| :-- | --: |\n| d | f |");
  XCTAssertEqual([self caretOffset], 3u);

  [_input removeTableColumn];

  XCTAssertEqualObjects([_input currentMarkdown], @"| a |\n| :-- |\n| d |");

  [_input removeTableColumn];

  XCTAssertEqualObjects(_textView.text, @"");
  XCTAssertFalse([self state].table);
}

- (void)testSetTableColumnAlignmentAlignsTheColumnOnEveryRow
{
  [_input setValue:kENRMTableTestMarkdown];

  [self caret:7];
  [_input setTableColumnAlignment:@"center"];

  XCTAssertEqualObjects([_input currentMarkdown], @"| a | b |\n| --- | :-: |\n| c | d |");
  XCTAssertEqual([self state].tableAlignment, "center");
  XCTAssertEqual([self caretOffset], 7u);
  for (NSNumber *index in @[ @0, @4 ]) {
    NSParagraphStyle *paragraph = [self attribute:NSParagraphStyleAttributeName atIndex:index.unsignedIntegerValue];
    XCTAssertEqual(paragraph.tabStops[0].alignment, NSTextAlignmentCenter, @"index %@", index);
  }

  [_input setTableColumnAlignment:@"none"];

  XCTAssertEqualObjects([_input currentMarkdown], kENRMTableTestMarkdown);
  NSParagraphStyle *paragraph = [self attribute:NSParagraphStyleAttributeName atIndex:0];
  XCTAssertEqual(paragraph.tabStops[0].alignment, NSTextAlignmentLeft);
}

- (void)testTableCommandsDoNothingOutsideATable
{
  [_input setValue:@"text"];

  [self caret:1];
  [_input insertTableRow];
  [_input insertTableColumn];
  [_input removeTableRow];
  [_input removeTableColumn];
  [_input setTableColumnAlignment:@"left"];

  XCTAssertEqualObjects(_textView.text, @"text");
  XCTAssertEqualObjects([_input currentMarkdown], @"text");
}

- (void)testBlockCommandsLeaveTableRowsAlone
{
  [_input setValue:kENRMTableTestMarkdown];

  [self caret:1];
  [_input toggleHeading:1];
  [_input toggleUnorderedList];
  [_input toggleOrderedList];
  [_input toggleBlockquote];
  [_input toggleCodeBlock];
  [_input toggleTaskList];
  [_input indentList];
  [_input outdentList];

  XCTAssertEqualObjects([_input currentMarkdown], kENRMTableTestMarkdown);
}

- (void)testABlockCommandFromATableRowTurnsOffAgain
{
  NSString *markdown = [kENRMTableTestMarkdown stringByAppendingString:@"\n\nx"];
  [_input setValue:markdown];
  NSRange all = NSMakeRange(0, _textView.text.length);

  [self select:all];
  [_input toggleUnorderedList];
  XCTAssertNotEqualObjects([_input currentMarkdown], markdown);
  [self select:all];
  [_input toggleUnorderedList];
  XCTAssertEqualObjects([_input currentMarkdown], markdown);

  [self select:all];
  [_input toggleBlockquote];
  XCTAssertNotEqualObjects([_input currentMarkdown], markdown);
  [self select:all];
  [_input toggleBlockquote];
  XCTAssertEqualObjects([_input currentMarkdown], markdown);
}

- (void)testABlockCommandOverATableAndTextChangesOnlyTheText
{
  [_input setValue:[NSString stringWithFormat:@"x\n\n%@\n\ny", kENRMTableTestMarkdown]];
  XCTAssertEqualObjects(_textView.text, @"x\na\tb\nc\td\ny");

  [self select:NSMakeRange(0, 11)];
  [_input toggleUnorderedList];

  XCTAssertEqualObjects([_input currentMarkdown],
                        ([NSString stringWithFormat:@"- x\n\n%@\n\n- y", kENRMTableTestMarkdown]));

  [_input toggleUnorderedList];

  XCTAssertEqualObjects([_input currentMarkdown],
                        ([NSString stringWithFormat:@"x\n\n%@\n\ny", kENRMTableTestMarkdown]));
}

- (void)testAMarkdownShortcutDoesNotTurnARowIntoAnotherBlock
{
  [_input setValue:@"|  | b |\n| --- | --- |"];

  [self caret:0];
  [self typeText:@"#"];
  [self typeText:@" "];

  XCTAssertEqualObjects(_textView.text, @"# \tb");
  XCTAssertEqual([self rowBlockCount], 1u);
}

- (void)testBoldAcrossCellsStylesEachCell
{
  [_input setValue:kENRMTableTestMarkdown];

  [self select:NSMakeRange(0, 3)];
  [_input toggleBold];

  XCTAssertEqualObjects([_input currentMarkdown], @"| **a** | **b** |\n| --- | --- |\n| c | d |");
}

#pragma mark - Clipboard

- (void)testCopyingPartOfARowTakesItsText
{
  [_input setValue:@"| ab | cd |\n| --- | --- |"];

  [self select:NSMakeRange(0, 2)];

  XCTAssertEqualObjects([_input markdownForSelectedRange], @"ab");
}

- (void)testCopyingWholeRowsTakesATable
{
  [_input setValue:kENRMTableTestMarkdown];

  [self select:NSMakeRange(0, 7)];

  XCTAssertEqualObjects([_input markdownForSelectedRange], kENRMTableTestMarkdown);
}

- (void)testCopyingRowsSelectedInPartTakesTheirText
{
  [_input setValue:@"| a | b |\n| --- | --: |\n| c | d |\n| e | f |"];

  [self select:NSMakeRange(2, 9)];
  XCTAssertEqualObjects([_input markdownForSelectedRange], @"b\n\n| c | d |\n| --- | --: |\n| e | f |");

  [self select:NSMakeRange(2, 2)];
  XCTAssertEqualObjects([_input markdownForSelectedRange], @"b\n");
}

- (void)testCopyingATableTakesItsEmptyRows
{
  NSString *markdown = @"|  |\n| --- |\n| a |\n|  |";
  [_input setValue:markdown];
  XCTAssertEqualObjects(_textView.text, @"\na\n");

  [self select:NSMakeRange(0, 3)];
  XCTAssertEqualObjects([_input markdownForSelectedRange], markdown);

  [self select:NSMakeRange(0, 2)];
  XCTAssertEqualObjects([_input markdownForSelectedRange], @"|  |\n| --- |\n| a |");
}

- (void)testPastingATableIntoAnEmptyInputMakesATable
{
  [_input pasteMarkdown:kENRMTableTestMarkdown];

  XCTAssertEqualObjects(_textView.text, @"a\tb\nc\td");
  XCTAssertEqual([self rowBlockCount], 2u);
  XCTAssertEqualObjects([_input currentMarkdown], kENRMTableTestMarkdown);
}

- (void)testPastingATableIntoACellTakesItsTextOnly
{
  [_input setValue:kENRMTableTestMarkdown];

  [self caret:1];
  [_input pasteMarkdown:@"| x | y |\n| --- | --- |"];

  XCTAssertEqualObjects(_textView.text, @"ax y\tb\nc\td");
  XCTAssertEqual([self rowBlockCount], 2u);
}

#pragma mark - Layout

- (void)testTheHeightCountsThePaddingAndTheBordersOfEveryRow
{
  [_input setValue:@"a\nc"];
  CGFloat plain = [_input measureSize:320].height;

  [_input setValue:kENRMTableTestMarkdown];

  XCTAssertEqualWithAccuracy([_input measureSize:320].height, plain + 2 * 17 + 1, 1);
}

- (void)testAWideTableMeasuresTheHeightItLaysOut
{
  NSString *wide = @"one two three four five six seven eight nine ten";
  [_input setValue:[NSString stringWithFormat:@"| %@ | %@ |\n| --- | --- |\n| c | d |", wide, wide]];
  NSLayoutManager *layoutManager = _textView.layoutManager;
  [layoutManager ensureLayoutForTextContainer:_textView.textContainer];
  ENRMInputTableRowLayout *row = [self attribute:ENRMTableRowLayoutAttributeName atIndex:0];
  XCTAssertTrue(row.wraps);

  CGFloat laidOut = CGRectGetMaxY([layoutManager usedRectForTextContainer:_textView.textContainer]);
  XCTAssertEqualWithAccuracy([_input measureSize:320].height, laidOut, 1);
}

- (void)testMeasuringAtAnotherWidthLaysTheTableOutForThatWidth
{
  [_input setValue:@"| one two three | four five six |\n| --- | --- |"];
  ENRMInputTableRowLayout *row = [self attribute:ENRMTableRowLayoutAttributeName atIndex:0];
  XCTAssertFalse(row.wraps);
  CGFloat fits = [_input measureSize:320].height;

  UIView<ENRMTableTestInput> *narrow =
      [[NSClassFromString(@"EnrichedMarkdownTextInput") alloc] initWithFrame:CGRectMake(0, 0, 150, 300)];
  UITextView *narrowTextView = [narrow valueForKey:@"contentView"];
  narrowTextView.frame = narrow.bounds;
  ENRMTableTestApplyStyle([narrow valueForKey:@"formatterStyle"]);
  [narrow setValue:@"| one two three | four five six |\n| --- | --- |"];
  ENRMInputTableRowLayout *narrowRow = [narrowTextView.textStorage attribute:ENRMTableRowLayoutAttributeName
                                                                     atIndex:0
                                                              effectiveRange:NULL];
  XCTAssertTrue(narrowRow.wraps);

  XCTAssertGreaterThan([_input measureSize:150].height, fits + 10);
  XCTAssertEqualWithAccuracy([_input measureSize:150].height, [narrow measureSize:150].height, 0.5);
  XCTAssertEqualWithAccuracy([narrow measureSize:320].height, fits, 0.5);
  XCTAssertFalse(((ENRMInputTableRowLayout *)[self attribute:ENRMTableRowLayoutAttributeName atIndex:0]).wraps);
}

- (void)testTheCaretIsOneLineTallInARowAndStandsInsideAnEmptyCell
{
  [_input setValue:@"x\n\n| a |  |\n| --- | --- |\n| c | d |"];
  XCTAssertEqualObjects(_textView.text, @"x\na\t\nc\td");
  CGFloat plain = [self caretRectAtIndex:0].size.height;
  NSLayoutManager *layoutManager = _textView.layoutManager;
  ENRMInputTableRowLayout *row = [self attribute:ENRMTableRowLayoutAttributeName atIndex:2];
  CGRect header = [layoutManager lineFragmentRectForGlyphAtIndex:2 effectiveRange:NULL];

  CGRect inEmptyCell = [self caretRectAtIndex:4];
  XCTAssertEqualWithAccuracy(inEmptyCell.size.height, plain, 1.5);
  XCTAssertEqualWithAccuracy(CGRectGetMinY(inEmptyCell), CGRectGetMinY(header) + 9, 1.5);
  XCTAssertEqualWithAccuracy(CGRectGetMinX(inEmptyCell), row.columnEdges[1].doubleValue + 13, 2);

  CGRect atCellEnd = [self caretRectAtIndex:3];
  XCTAssertLessThan(CGRectGetMinX(atCellEnd), row.columnEdges[1].doubleValue);
  XCTAssertEqualWithAccuracy([self caretRectAtIndex:8].size.height, plain, 1.5);
}

- (void)testAnEmptyLastRowDrawsItsCellAndHoldsTheCaret
{
  [_input setValue:@"| a |\n| --- |"];
  CGFloat oneRow = [_input measureSize:320].height;
  CGFloat plain = [self caretRectAtIndex:0].size.height;

  [self caret:1];
  [self pressReturn];

  XCTAssertEqualObjects(_textView.text, @"a\n");
  XCTAssertEqual([self caretOffset], 2u);
  XCTAssertTrue([self state].table);
  XCTAssertEqual([self state].tableRow, 1);
  CGFloat twoRows = [_input measureSize:320].height;
  XCTAssertEqualWithAccuracy(twoRows, oneRow + plain + 17, 2);
  NSArray<NSArray<NSNumber *> *> *left = ENRMTableTestRuns(_textView, ENRMTableTestColorRed, YES, 0.25);
  XCTAssertEqual(left.count, 1u);
  if (left.count == 1) {
    XCTAssertEqualWithAccuracy(left[0][0].doubleValue, 0, 0.5);
    XCTAssertEqualWithAccuracy(left[0][1].doubleValue, twoRows, 1);
  }
  XCTAssertEqualWithAccuracy([self caretRectAtIndex:2].size.height, plain, 1.5);
  XCTAssertEqualWithAccuracy(CGRectGetMinX([self caretRectAtIndex:2]), 13, 2);

  [self typeText:@"b"];

  XCTAssertEqualObjects([_input currentMarkdown], @"| a |\n| --- |\n| b |");

  [self pressBackspace];
  [self pressReturn];

  XCTAssertEqualObjects(_textView.text, @"a\n");
  XCTAssertFalse([self state].table);
  XCTAssertEqualObjects([_input currentMarkdown], @"| a |\n| --- |\n");
}

- (void)testAnEmptyInputThatIsATableDrawsItsCell
{
  CGFloat plain = [_input measureSize:320].height;

  [_input insertTable:1 columns:1];

  XCTAssertEqualObjects(_textView.text, @"");
  XCTAssertEqualWithAccuracy([_input measureSize:320].height, plain + 18, 2);
  NSArray<NSArray<NSNumber *> *> *left = ENRMTableTestRuns(_textView, ENRMTableTestColorRed, YES, 0.25);
  XCTAssertEqual(left.count, 1u);
  NSArray<NSArray<NSNumber *> *> *top = ENRMTableTestRuns(_textView, ENRMTableTestColorRed, NO, 0.25);
  XCTAssertEqual(top.count, 1u);
  if (top.count == 1) {
    XCTAssertEqualWithAccuracy(top[0][0].doubleValue, 0, 0.5);
    XCTAssertEqualWithAccuracy(top[0][1].doubleValue, 1 + 24 + 24 + 1, 0.5);
  }
  XCTAssertEqualWithAccuracy(CGRectGetMinX([self caretRectAtIndex:0]), 13, 2);

  [_input removeTableRow];

  XCTAssertEqual(ENRMTableTestRuns(_textView, ENRMTableTestColorRed, YES, 0.25).count, 0u);
  XCTAssertEqualWithAccuracy([_input measureSize:320].height, plain, 0.5);
}

- (void)testTheEmptyRowsOfARightToLeftInputAreMirrored
{
  ENRMInputFormatterStyle *style = [_input valueForKey:@"formatterStyle"];
  style.layoutDirection = NSWritingDirectionRightToLeft;
  [_input insertTable:1 columns:1];
  XCTAssertEqualObjects(_textView.text, @"");
  NSArray<NSArray<NSNumber *> *> *top = ENRMTableTestRuns(_textView, ENRMTableTestColorRed, NO, 0.25);
  XCTAssertEqualWithAccuracy(top.lastObject[1].doubleValue, 320, 0.5);
  XCTAssertEqualWithAccuracy(CGRectGetMaxX([self caretRectAtIndex:0]), 320 - 13, 2);

  [_input setValue:@"| \u05d0 |\n| --- |"];
  style.layoutDirection = NSWritingDirectionLeftToRight;
  [self caret:1];
  [self pressReturn];
  XCTAssertEqualObjects(_textView.text, @"\u05d0\n");
  NSArray<NSArray<NSNumber *> *> *right = ENRMTableTestRuns(_textView, ENRMTableTestColorRed, YES, 319.75);
  XCTAssertEqual(right.count, 1u);
  XCTAssertEqualWithAccuracy(right.firstObject[1].doubleValue, [_input measureSize:320].height, 1);
  XCTAssertEqualWithAccuracy(CGRectGetMaxX([self caretRectAtIndex:2]), 320 - 13, 2);
}

- (void)testTypingOnTheEmptyLastRowOfARightToLeftTableKeepsItsDirection
{
  ENRMInputFormatterStyle *style = [_input valueForKey:@"formatterStyle"];
  [_input setValue:@"| א |\n| --- |"];
  style.layoutDirection = NSWritingDirectionLeftToRight;
  [self caret:1];
  [self pressReturn];

  ENRMInputTableRowLayout *layout = _textView.typingAttributes[ENRMTableRowLayoutAttributeName];
  XCTAssertNotNil(layout);
  XCTAssertTrue(layout.rightToLeft);
}

#pragma mark - Taps

- (void)assertTapsInCellsAtMiddles:(NSArray<NSNumber *> *)middles
                      ofRowAtIndex:(NSUInteger)index
                           offsets:(NSArray<NSNumber *> *)offsets
{
  NSLayoutManager *layoutManager = _textView.layoutManager;
  CGRect line = [layoutManager lineFragmentRectForGlyphAtIndex:[layoutManager glyphIndexForCharacterAtIndex:index]
                                                effectiveRange:NULL];
  for (NSUInteger tap = 0; tap < middles.count; tap++) {
    UITextPosition *position =
        [_textView closestPositionToPoint:CGPointMake(middles[tap].doubleValue, CGRectGetMidY(line))];
    NSInteger offset = [_textView offsetFromPosition:_textView.beginningOfDocument toPosition:position];
    XCTAssertEqual(offset, offsets[tap].integerValue, @"x %@", middles[tap]);
  }
}

- (void)testATapOnABlankPartOfACellStaysInTheCell
{
  [_input setValue:@"| aaaaa | bbbbb | ccccc |\n| --- | --- | --: |\n| a |  | c |\n|  |  |  |"];
  XCTAssertEqualObjects(_textView.text, @"aaaaa\tbbbbb\tccccc\na\t\tc\n\t\t");
  NSArray<NSNumber *> *edges =
      ((ENRMInputTableRowLayout *)[self attribute:ENRMTableRowLayoutAttributeName atIndex:18]).columnEdges;
  CGFloat second = edges[1].doubleValue;
  CGFloat third = edges[2].doubleValue;

  [self assertTapsInCellsAtMiddles:@[ @(second - 4), @(second + 4), @(third - 4), @(third + 4) ]
                      ofRowAtIndex:18
                           offsets:@[ @19, @20, @20, @21 ]];
  [self assertTapsInCellsAtMiddles:@[ @4, @(second - 4), @(second + 4), @(third - 4), @(third + 4) ]
                      ofRowAtIndex:23
                           offsets:@[ @23, @23, @24, @24, @25 ]];
}

- (void)testATapOnABlankPartOfARightToLeftCellStaysInTheCell
{
  [_input setValue:
              @"| \u05d0\u05d0\u05d0\u05d0 | \u05d1\u05d1\u05d1\u05d1 |\n| --- | --- |\n| \u05d0 | \u05d1 |\n"
              @"|  | \u05d1 |"];
  CGFloat middle = 320 - ((ENRMInputTableRowLayout *)[self attribute:ENRMTableRowLayoutAttributeName atIndex:10])
                             .columnEdges[1]
                             .doubleValue;

  [self assertTapsInCellsAtMiddles:@[ @(middle + 4), @(middle - 4) ] ofRowAtIndex:10 offsets:@[ @11, @12 ]];
  [self assertTapsInCellsAtMiddles:@[ @316, @(middle + 4), @(middle - 4) ] ofRowAtIndex:14 offsets:@[ @14, @14, @15 ]];
}

- (void)testATapOnABlankPartOfAWrappedCellStaysInTheCell
{
  [_input setValue:@"| one two three four five six seven eight nine | b |\n| --- | --- |\n| a | b |\n|  | b |"];
  NSUInteger start = [_textView.text rangeOfString:@"\n"].location + 1;
  XCTAssertTrue(((ENRMInputTableRowLayout *)[self attribute:ENRMTableRowLayoutAttributeName atIndex:start]).wraps);
  CGFloat end = CGRectGetMinX([self caretRectAtIndex:start + 1]);

  [self assertTapsInCellsAtMiddles:@[ @(end + 9), @(end + 16) ]
                      ofRowAtIndex:start
                           offsets:@[ @(start + 1), @(start + 2) ]];
  [self assertTapsInCellsAtMiddles:@[ @4, @22, @29 ]
                      ofRowAtIndex:start + 4
                           offsets:@[ @(start + 4), @(start + 4), @(start + 5) ]];
}

- (void)testTheTapWordSnapStopsAtTheEdgesOfACell
{
  [_input setValue:@"x  y\n\n| a |  | c |\n| --- | --- | --- |"];
  XCTAssertEqualObjects(_textView.text, @"x  y\na\t\tc");
  BOOL (^isWordBoundary)(NSInteger) = ^(NSInteger offset) {
    UITextPosition *position = [self->_textView positionFromPosition:self->_textView.beginningOfDocument offset:offset];
    return [self->_textView.tokenizer isPosition:position
                                      atBoundary:UITextGranularityWord
                                     inDirection:UITextStorageDirectionBackward];
  };
  XCTAssertTrue(isWordBoundary(7));
  XCTAssertFalse(isWordBoundary(2));
}

#pragma mark - Typing cost

- (void)storageDidProcessEditing:(NSNotification *)notification
{
  [_editedRanges addObject:[NSValue valueWithRange:((NSTextStorage *)notification.object).editedRange]];
}

- (void)testTypingInACellEditsTheAttributesOfItsRowOnly
{
  NSString *rows =
      @"| %@ | wide cell | c |\n| --- | --: | :-: |\n| d | e | f |\n| g | h | i |\n\nx\n\n"
      @"| a | b |\n| --- | --- |\n| c | d |";
  for (NSString *first in @[ @"wide cell", @"one two three four five six seven eight nine" ]) {
    [_input setValue:[NSString stringWithFormat:rows, first]];
    NSRange row = [_textView.text paragraphRangeForRange:[_textView.text rangeOfString:@"d\te\tf"]];
    [self caret:row.location + 3];
    [self typeText:@"e"];
    row.length += 2;

    _editedRanges = [NSMutableArray array];
    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(storageDidProcessEditing:)
                                               name:NSTextStorageDidProcessEditingNotification
                                             object:_textView.textStorage];
    [self typeText:@"e"];
    [NSNotificationCenter.defaultCenter removeObserver:self];

    XCTAssertGreaterThan(_editedRanges.count, 0u);
    for (NSValue *edited in _editedRanges) {
      XCTAssertTrue(NSEqualRanges(NSUnionRange(edited.rangeValue, row), row), @"%@ outside %@", edited,
                    NSStringFromRange(row));
    }
  }
}

- (void)testRowLayoutsOfDifferentWidthsHashApart
{
  ENRMInputFormatterStyle *style = [_input valueForKey:@"formatterStyle"];
  NSMutableSet<NSNumber *> *hashes = [NSMutableSet set];
  for (NSUInteger width = 1; width <= 100; width++) {
    ENRMInputTableRowLayout *layout = [[ENRMInputTableRowLayout alloc] initWithColumnEdges:@[ @0, @(width) ]
                                                                                cellWidths:@[ @(width) ]
                                                                                     style:style
                                                                                  isHeader:NO
                                                                                 isLastRow:NO
                                                                                     wraps:NO
                                                                               rightToLeft:NO];
    [hashes addObject:@(layout.hash)];
  }
  XCTAssertGreaterThan(hashes.count, 90u);
}

#pragma mark - Relayout

- (UIView<ENRMTableTestInput> *)inputWithWidth:(CGFloat)width markdown:(NSString *)markdown
{
  UIView<ENRMTableTestInput> *input =
      [[NSClassFromString(@"EnrichedMarkdownTextInput") alloc] initWithFrame:CGRectMake(0, 0, width, 300)];
  UITextView *textView = [input valueForKey:@"contentView"];
  textView.frame = input.bounds;
  ENRMTableTestApplyStyle([input valueForKey:@"formatterStyle"]);
  [input setValue:markdown];
  return input;
}

- (CGFloat)tableLayoutWidth
{
  return [[_input valueForKey:@"tableLayoutWidth"] doubleValue];
}

- (NSAttributedString *)styledText
{
  return [[NSAttributedString alloc] initWithAttributedString:_textView.textStorage];
}

- (void)resizeTo:(CGFloat)width
{
  _input.frame = CGRectMake(0, 0, width, 300);
  _textView.frame = _input.bounds;
  [_input _performRelayout];
}

- (void)assertTablesAreLaidOutAsAFullPassWould
{
  XCTAssertEqual([self tableLayoutWidth], 320);
  NSAttributedString *edited = [self styledText];
  [_input _performRelayout];
  XCTAssertTrue([_textView.textStorage isEqualToAttributedString:edited]);
  [_input applyFormatting];
  XCTAssertTrue([_textView.textStorage isEqualToAttributedString:edited]);

  UIView<ENRMTableTestInput> *wider = [self inputWithWidth:400 markdown:[_input currentMarkdown]];
  XCTAssertEqualWithAccuracy([_input measureSize:320].height, [wider measureSize:320].height, 0.01);
}

- (void)testTypingLeavesEveryTableAsAFullFormattingPassLaysItOut
{
  [_input setValue:@"x\n\n| a | b |\n| --- | --- |\n| c | d |\n\ny"];
  XCTAssertEqualObjects(_textView.text, @"x\na\tb\nc\td\ny");
  [self assertTablesAreLaidOutAsAFullPassWould];

  [self caret:3];
  [self typeText:@"bc"];
  XCTAssertEqualObjects(_textView.text, @"x\nabc\tb\nc\td\ny");
  [self assertTablesAreLaidOutAsAFullPassWould];

  [self caret:1];
  [self typeText:@"y"];
  [self assertTablesAreLaidOutAsAFullPassWould];

  [self caret:_textView.text.length];
  [self typeText:@"z"];
  [self pressBackspace];
  [self assertTablesAreLaidOutAsAFullPassWould];

  [self caret:10];
  [self pressBackspace];
  XCTAssertEqualObjects(_textView.text, @"xy\nabc\tb\n\td\ny");
  [self assertTablesAreLaidOutAsAFullPassWould];

  [self caret:11];
  [self typeText:@"one two three four five six seven eight nine ten eleven"];
  XCTAssertTrue(((ENRMInputTableRowLayout *)[self attribute:ENRMTableRowLayoutAttributeName atIndex:3]).wraps);
  [self assertTablesAreLaidOutAsAFullPassWould];
}

- (void)testTableCommandsLeaveEveryTableAsAFullFormattingPassLaysItOut
{
  [_input setValue:@"| a | b |\n| --- | --- |\n| c | d |"];
  [self caret:1];

  [_input insertTableColumn];
  [self assertTablesAreLaidOutAsAFullPassWould];
  [_input insertTableRow];
  [self assertTablesAreLaidOutAsAFullPassWould];
  [_input setTableColumnAlignment:@"right"];
  [self assertTablesAreLaidOutAsAFullPassWould];
  [_input removeTableColumn];
  [self assertTablesAreLaidOutAsAFullPassWould];
  [self pressReturn];
  [self assertTablesAreLaidOutAsAFullPassWould];
}

- (void)testAWidthChangeRefitsTheTablesOnTheNextRelayout
{
  NSString *markdown = @"| one two three | four five six |\n| --- | --- |\n\nx";
  [_input setValue:markdown];
  NSAttributedString *wide = [self styledText];
  XCTAssertFalse(((ENRMInputTableRowLayout *)[self attribute:ENRMTableRowLayoutAttributeName atIndex:0]).wraps);

  [self resizeTo:150];

  XCTAssertEqual([self tableLayoutWidth], 150);
  UIView<ENRMTableTestInput> *narrow = [self inputWithWidth:150 markdown:markdown];
  UITextView *narrowTextView = [narrow valueForKey:@"contentView"];
  XCTAssertTrue(((ENRMInputTableRowLayout *)[self attribute:ENRMTableRowLayoutAttributeName atIndex:0]).wraps);
  XCTAssertTrue([_textView.textStorage isEqualToAttributedString:narrowTextView.textStorage]);
  XCTAssertEqualWithAccuracy([_input measureSize:150].height, [narrow measureSize:150].height, 0.01);
  XCTAssertEqualWithAccuracy([_input measureSize:320].height, [narrow measureSize:320].height, 0.01);

  [self resizeTo:320];

  XCTAssertTrue([_textView.textStorage isEqualToAttributedString:wide]);
  XCTAssertEqualWithAccuracy([_input measureSize:150].height, [narrow measureSize:150].height, 0.01);
}

- (void)testTypingAfterAWidthChangeRefitsTheOtherTablesOnTheNextRelayout
{
  NSString *markdown = @"| one two three | four five six |\n| --- | --- |\n\nx\n\n| a | b |\n| --- | --- |";
  [_input setValue:markdown];
  _input.frame = CGRectMake(0, 0, 150, 300);
  _textView.frame = _input.bounds;

  [self caret:_textView.text.length];
  [self typeText:@"c"];

  XCTAssertTrue(isnan([self tableLayoutWidth]));
  XCTAssertFalse(((ENRMInputTableRowLayout *)[self attribute:ENRMTableRowLayoutAttributeName atIndex:0]).wraps);
  [_input _performRelayout];
  XCTAssertEqual([self tableLayoutWidth], 150);
  XCTAssertTrue(((ENRMInputTableRowLayout *)[self attribute:ENRMTableRowLayoutAttributeName atIndex:0]).wraps);
}

- (void)testAnEditAwayFromTheCaretLineLaysTheTablesOutAgainOnTheNextRelayout
{
  [_input setValue:@"| a | b |\n| --- | --- |\n| c | d |\n\nmiddle line\n\nx"];
  XCTAssertEqualObjects(_textView.text, @"a\tb\nc\td\nmiddle line\n\nx");
  [self caret:_textView.text.length];

  NSRange inCell = NSMakeRange(1, 0);
  XCTAssertTrue([_input textView:_textView shouldChangeTextInRange:inCell replacementText:@"wide cell text"]);
  UITextPosition *start = [_textView positionFromPosition:_textView.beginningOfDocument offset:1];
  [_textView replaceRange:[_textView textRangeFromPosition:start toPosition:start] withText:@"wide cell text"];
  [self finishEdit];

  XCTAssertEqualObjects(_textView.text, @"awide cell text\tb\nc\td\nmiddle line\n\nx");
  UIView<ENRMTableTestInput> *fresh = [self inputWithWidth:320 markdown:[_input currentMarkdown]];
  UITextView *freshTextView = [fresh valueForKey:@"contentView"];
  ENRMInputTableRowLayout *expected = [freshTextView.textStorage attribute:ENRMTableRowLayoutAttributeName
                                                                   atIndex:0
                                                            effectiveRange:NULL];
  XCTAssertTrue(isnan([self tableLayoutWidth]));
  XCTAssertNotEqualObjects([self attribute:ENRMTableRowLayoutAttributeName atIndex:0], expected);

  [_input _performRelayout];

  XCTAssertEqual([self tableLayoutWidth], 320);
  XCTAssertEqualObjects([self attribute:ENRMTableRowLayoutAttributeName atIndex:0], expected);
}

@end
