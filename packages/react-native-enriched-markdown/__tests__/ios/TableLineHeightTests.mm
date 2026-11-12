#import "../../ios/parser/ENRMMarkdownParser.h"
#import "../../ios/parser/MarkdownASTNode.h"
#import "../../ios/segments/TableContainerView.h"
#import "../../ios/styles/StyleConfig.h"
#import <XCTest/XCTest.h>

// Table cells render their inline children directly, without a paragraph, so the table's
// lineHeight has to be applied to the cells by TableContainerView itself.
static const CGFloat kTableFontSize = 14;
static const CGFloat kTableLineHeight = 40;

static MarkdownASTNode *ENRMLineHeightTestTable(NSString *markdown)
{
  ENRMMarkdownParser *parser = [[ENRMMarkdownParser alloc] init];
  MarkdownASTNode *root = [parser parseMarkdown:markdown flags:[ENRMMd4cFlags defaultFlags] isGFM:YES];
  for (MarkdownASTNode *child in root.children) {
    if (child.type == MarkdownNodeTypeTable)
      return child;
  }
  return nil;
}

@interface ENRMTableLineHeightTests : XCTestCase
@end

@implementation ENRMTableLineHeightTests

- (StyleConfig *)configWithLineHeight:(CGFloat)lineHeight
{
  StyleConfig *config = [[StyleConfig alloc] init];
  [config setTableFontSize:kTableFontSize];
  [config setTableLineHeight:lineHeight];
  [config setTableColor:[RCTUIColor blackColor]];
  [config setTableHeaderTextColor:[RCTUIColor blackColor]];
  [config setTableHeaderBackgroundColor:[RCTUIColor whiteColor]];
  [config setTableRowEvenBackgroundColor:[RCTUIColor whiteColor]];
  [config setTableRowOddBackgroundColor:[RCTUIColor whiteColor]];
  [config setTableBorderColor:[RCTUIColor clearColor]];
  [config setTableCellPaddingHorizontal:0];
  [config setTableCellPaddingVertical:0];
  [config setTableBorderWidth:0];
  return config;
}

- (CGFloat)heightOfTable:(NSString *)markdown config:(StyleConfig *)config
{
  MarkdownASTNode *table = ENRMLineHeightTestTable(markdown);
  XCTAssertNotNil(table);
  return [TableContainerView measureHeightForTableNode:table
                                                config:config
                                      allowFontScaling:NO
                                 maxFontSizeMultiplier:0
                                  writingDirectionMode:ENRMWritingDirectionModeFirstStrong
                               resolvedLayoutDirection:NSWritingDirectionLeftToRight];
}

- (void)testEveryRowIsOneTableLineHeightTall
{
  CGFloat height = [self heightOfTable:@"| a | b |\n| - | - |\n| c | d |\n| e | f |"
                                config:[self configWithLineHeight:kTableLineHeight]];
  XCTAssertEqualWithAccuracy(height, kTableLineHeight * 3, 1);
}

- (void)testWrappedCellGrowsByWholeLineHeights
{
  // Wider than the 300pt maximum column width at 14pt, so the body cell wraps onto a second line.
  NSString *longCell = [@"" stringByPaddingToLength:120 withString:@"word " startingAtIndex:0];
  NSString *markdown = [NSString stringWithFormat:@"| a |\n| - |\n| %@ |", longCell];
  CGFloat height = [self heightOfTable:markdown config:[self configWithLineHeight:kTableLineHeight]];
  XCTAssertEqualWithAccuracy(fmod(height, kTableLineHeight), 0, 1);
  XCTAssertGreaterThanOrEqual(height, kTableLineHeight * 3 - 1);
}

// The vertical centers of the dark pixel bands the table draws, one band per line of text.
- (NSArray<NSNumber *> *)inkLineCentersOfTable:(NSString *)markdown config:(StyleConfig *)config
{
  TableContainerView *view = [[TableContainerView alloc] initWithConfig:config];
  [view applyTableNode:ENRMLineHeightTestTable(markdown)];
  CGFloat height = [view measureHeight:400];
  view.frame = CGRectMake(0, 0, 400, height);
  [view layoutIfNeeded];

  UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
  format.scale = 1;
  UIImage *image = [[[UIGraphicsImageRenderer alloc] initWithSize:view.bounds.size format:format]
      imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [[UIColor whiteColor] setFill];
        UIRectFill(view.bounds);
        [view.layer renderInContext:context.CGContext];
      }];

  CGImageRef cgImage = image.CGImage;
  size_t width = CGImageGetWidth(cgImage), rows = CGImageGetHeight(cgImage);
  NSMutableData *pixels = [NSMutableData dataWithLength:width * rows * 4];
  CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
  CGContextRef bitmap =
      CGBitmapContextCreate(pixels.mutableBytes, width, rows, 8, width * 4, colorSpace, kCGImageAlphaPremultipliedLast);
  CGContextDrawImage(bitmap, CGRectMake(0, 0, width, rows), cgImage);
  CGContextRelease(bitmap);
  CGColorSpaceRelease(colorSpace);

  const uint8_t *bytes = (const uint8_t *)pixels.bytes;
  NSMutableArray<NSNumber *> *centers = [NSMutableArray array];
  NSInteger bandStart = -1;
  for (size_t y = 0; y <= rows; y++) {
    BOOL hasInk = NO;
    for (size_t x = 0; y < rows && x < width && !hasInk; x++)
      hasInk = bytes[(y * width + x) * 4] < 128;
    if (hasInk && bandStart < 0) {
      bandStart = (NSInteger)y;
    } else if (!hasInk && bandStart >= 0) {
      [centers addObject:@((bandStart + (CGFloat)y) / 2)];
      bandStart = -1;
    }
  }
  return centers;
}

- (void)testWrappedLinesAreOneLineHeightApartAndCenteredInTheirLines
{
  NSString *longCell = [@"" stringByPaddingToLength:120 withString:@"word " startingAtIndex:0];
  NSString *markdown = [NSString stringWithFormat:@"| word |\n| - |\n| %@ |", longCell];
  NSArray<NSNumber *> *centers = [self inkLineCentersOfTable:markdown
                                                      config:[self configWithLineHeight:kTableLineHeight]];

  XCTAssertGreaterThanOrEqual(centers.count, 3u);
  for (NSUInteger line = 0; line < centers.count; line++) {
    XCTAssertEqualWithAccuracy(centers[line].doubleValue, kTableLineHeight * (line + 0.5), 2, @"line %lu", line);
  }
}

- (void)testZeroLineHeightKeepsTheFontsNaturalLineHeight
{
  StyleConfig *config = [self configWithLineHeight:0];
  CGFloat height = [self heightOfTable:@"| a |\n| - |\n| b |" config:config];
  XCTAssertGreaterThan(height, 0);
  XCTAssertLessThan(height, kTableLineHeight * 2);
}

@end
