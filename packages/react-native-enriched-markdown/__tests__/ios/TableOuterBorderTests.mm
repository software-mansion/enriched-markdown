#import "../../ios/parser/ENRMMarkdownParser.h"
#import "../../ios/parser/MarkdownASTNode.h"
#import "../../ios/segments/ENRMTableIOSGridView.h"
#import "../../ios/segments/TableContainerView.h"
#import "../../ios/styles/StyleConfig.h"
#import <XCTest/XCTest.h>

static const CGFloat kOuterBorderTestLineWidth = 4;

static UIView *ENRMOuterBorderTestGrid(UIView *view)
{
  for (UIView *subview in view.subviews) {
    if ([subview isKindOfClass:[ENRMTableIOSGridView class]])
      return subview;
    UIView *grid = ENRMOuterBorderTestGrid(subview);
    if (grid)
      return grid;
  }
  return nil;
}

@interface ENRMTableOuterBorderTests : XCTestCase
@end

@implementation ENRMTableOuterBorderTests {
  NSData *_pixels;
  size_t _width;
  NSArray<NSNumber *> *_columnWidths;
  NSArray<NSNumber *> *_rowHeights;
}

// Renders a 2x2 table with invisible text, so the only dark pixels are the borders.
- (void)renderWithOuterBorder:(BOOL)outerBorder borderColor:(RCTUIColor *)borderColor
{
  StyleConfig *config = [[StyleConfig alloc] init];
  [config setTableFontSize:14];
  [config setTableColor:[RCTUIColor clearColor]];
  [config setTableHeaderTextColor:[RCTUIColor clearColor]];
  [config setTableHeaderBackgroundColor:[RCTUIColor whiteColor]];
  [config setTableRowEvenBackgroundColor:[RCTUIColor whiteColor]];
  [config setTableRowOddBackgroundColor:[RCTUIColor whiteColor]];
  [config setTableBorderColor:borderColor];
  [config setTableBorderWidth:kOuterBorderTestLineWidth];
  [config setTableCellPaddingVertical:8];
  [config setTableOuterBorder:outerBorder];

  ENRMMarkdownParser *parser = [[ENRMMarkdownParser alloc] init];
  MarkdownASTNode *root = [parser parseMarkdown:@"| a | b |\n| - | - |\n| c | d |"
                                          flags:[ENRMMd4cFlags defaultFlags]
                                          isGFM:YES];
  TableContainerView *view = [[TableContainerView alloc] initWithConfig:config];
  [view applyTableNode:root.children.firstObject];
  view.frame = CGRectMake(0, 0, 1000, [view measureHeight:1000]);
  [view layoutIfNeeded];
  UIView *grid = ENRMOuterBorderTestGrid(view);

  UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
  format.scale = 1;
  UIImage *image = [[[UIGraphicsImageRenderer alloc] initWithSize:grid.bounds.size format:format]
      imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [[UIColor whiteColor] setFill];
        UIRectFill(grid.bounds);
        [grid.layer renderInContext:context.CGContext];
      }];
  CGImageRef cgImage = image.CGImage;
  _width = CGImageGetWidth(cgImage);
  size_t height = CGImageGetHeight(cgImage);
  NSMutableData *pixels = [NSMutableData dataWithLength:_width * height * 4];
  CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
  CGContextRef bitmap = CGBitmapContextCreate(pixels.mutableBytes, _width, height, 8, _width * 4, colorSpace,
                                              kCGImageAlphaPremultipliedLast);
  CGContextDrawImage(bitmap, CGRectMake(0, 0, _width, height), cgImage);
  CGContextRelease(bitmap);
  CGColorSpaceRelease(colorSpace);
  _pixels = pixels;

  // Every column is the 60pt minimum and every row as tall as one line plus its padding.
  _columnWidths = @[ @60, @60 ];
  CGFloat rowHeight = (grid.bounds.size.height - kOuterBorderTestLineWidth) / 2;
  _rowHeights = @[ @(rowHeight), @(rowHeight) ];
}

- (uint8_t)brightnessAtX:(CGFloat)x y:(CGFloat)y
{
  return ((const uint8_t *)_pixels.bytes)[((size_t)y * _width + (size_t)x) * 4];
}

- (CGFloat)columnBoundary
{
  return [_columnWidths[0] doubleValue];
}

- (CGFloat)rowBoundary
{
  return [_rowHeights[0] doubleValue];
}

- (void)testOuterBorderIsDrawnByDefault
{
  [self renderWithOuterBorder:YES borderColor:[RCTUIColor blackColor]];
  XCTAssertLessThan([self brightnessAtX:0 y:self.rowBoundary / 2], 128);
  XCTAssertLessThan([self brightnessAtX:self.columnBoundary / 2 y:0], 128);
}

- (void)testHiddenOuterBorderKeepsTheLinesBetweenCells
{
  [self renderWithOuterBorder:NO borderColor:[RCTUIColor blackColor]];
  XCTAssertEqual([self brightnessAtX:0 y:self.rowBoundary / 2], 255);
  XCTAssertEqual([self brightnessAtX:self.columnBoundary / 2 y:0], 255);
  XCTAssertLessThan([self brightnessAtX:self.columnBoundary y:self.rowBoundary / 2], 128);
  XCTAssertLessThan([self brightnessAtX:self.columnBoundary / 2 y:self.rowBoundary], 128);
}

- (void)testTranslucentLinesAreNotDarkerWhereTheyCross
{
  [self renderWithOuterBorder:NO borderColor:[RCTUIColor colorWithWhite:0 alpha:0.5]];
  uint8_t line = [self brightnessAtX:self.columnBoundary / 2 y:self.rowBoundary];
  uint8_t crossing = [self brightnessAtX:self.columnBoundary y:self.rowBoundary];
  XCTAssertLessThan(line, 255);
  XCTAssertEqualWithAccuracy(crossing, line, 2);
}

@end
