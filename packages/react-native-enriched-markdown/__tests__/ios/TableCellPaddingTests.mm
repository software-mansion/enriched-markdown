#import "../../ios/parser/ENRMMarkdownParser.h"
#import "../../ios/parser/MarkdownASTNode.h"
#import "../../ios/segments/ENRMTableIOSGridView.h"
#import "../../ios/segments/TableContainerView.h"
#import "../../ios/styles/StyleConfig.h"
#import <XCTest/XCTest.h>

static UIView *ENRMCellPaddingTestGrid(UIView *view)
{
  for (UIView *subview in view.subviews) {
    if ([subview isKindOfClass:[ENRMTableIOSGridView class]])
      return subview;
    UIView *grid = ENRMCellPaddingTestGrid(subview);
    if (grid)
      return grid;
  }
  return nil;
}

@interface ENRMTableCellPaddingTests : XCTestCase
@end

@implementation ENRMTableCellPaddingTests

- (StyleConfig *)configWithStart:(CGFloat)start end:(CGFloat)end
{
  StyleConfig *config = [[StyleConfig alloc] init];
  [config setTableFontSize:14];
  [config setTableColor:[RCTUIColor blackColor]];
  [config setTableHeaderTextColor:[RCTUIColor blackColor]];
  [config setTableHeaderBackgroundColor:[RCTUIColor whiteColor]];
  [config setTableRowEvenBackgroundColor:[RCTUIColor whiteColor]];
  [config setTableRowOddBackgroundColor:[RCTUIColor whiteColor]];
  [config setTableBorderColor:[RCTUIColor clearColor]];
  [config setTableCellPaddingVertical:0];
  [config setTableBorderWidth:0];
  [config setTableCellPaddingStart:start];
  [config setTableCellPaddingEnd:end];
  return config;
}

// One column wider than the 60pt minimum, so its width is its text plus the padding.
- (UIView *)gridForConfig:(StyleConfig *)config direction:(NSWritingDirection)direction
{
  ENRMMarkdownParser *parser = [[ENRMMarkdownParser alloc] init];
  MarkdownASTNode *root = [parser parseMarkdown:@"| WWWWWWW |\n| - |\n| WWWWWWW |"
                                          flags:[ENRMMd4cFlags defaultFlags]
                                          isGFM:YES];
  TableContainerView *view = [[TableContainerView alloc] initWithConfig:config];
  view.resolvedLayoutDirection = direction;
  [view applyTableNode:root.children.firstObject];
  view.frame = CGRectMake(0, 0, 1000, [view measureHeight:1000]);
  [view layoutIfNeeded];
  return ENRMCellPaddingTestGrid(view);
}

// The leftmost and rightmost columns holding dark pixels.
- (NSArray<NSNumber *> *)inkColumnsOfView:(UIView *)view
{
  UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
  format.scale = 1;
  UIImage *image = [[[UIGraphicsImageRenderer alloc] initWithSize:view.bounds.size format:format]
      imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [[UIColor whiteColor] setFill];
        UIRectFill(view.bounds);
        [view.layer renderInContext:context.CGContext];
      }];
  CGImageRef cgImage = image.CGImage;
  size_t width = CGImageGetWidth(cgImage), height = CGImageGetHeight(cgImage);
  NSMutableData *pixels = [NSMutableData dataWithLength:width * height * 4];
  CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
  CGContextRef bitmap = CGBitmapContextCreate(pixels.mutableBytes, width, height, 8, width * 4, colorSpace,
                                              kCGImageAlphaPremultipliedLast);
  CGContextDrawImage(bitmap, CGRectMake(0, 0, width, height), cgImage);
  CGContextRelease(bitmap);
  CGColorSpaceRelease(colorSpace);

  const uint8_t *bytes = (const uint8_t *)pixels.bytes;
  NSInteger first = -1, last = -1;
  for (size_t x = 0; x < width; x++) {
    for (size_t y = 0; y < height; y++) {
      if (bytes[(y * width + x) * 4] < 128) {
        if (first < 0)
          first = (NSInteger)x;
        last = (NSInteger)x;
        break;
      }
    }
  }
  return @[ @(first), @(last) ];
}

- (void)testStartAndEndPaddingWidenTheColumnByTheirSum
{
  CGFloat unpadded =
      [self gridForConfig:[self configWithStart:0 end:0] direction:NSWritingDirectionLeftToRight].frame.size.width;
  CGFloat padded =
      [self gridForConfig:[self configWithStart:4 end:20] direction:NSWritingDirectionLeftToRight].frame.size.width;
  XCTAssertEqualWithAccuracy(padded, unpadded + 24, 0.5);
}

- (void)testTextStartsAfterTheStartPadding
{
  UIView *grid = [self gridForConfig:[self configWithStart:30 end:0] direction:NSWritingDirectionLeftToRight];
  NSArray<NSNumber *> *ink = [self inkColumnsOfView:grid];
  XCTAssertEqualWithAccuracy(ink[0].doubleValue, 30, 2);
  XCTAssertEqualWithAccuracy(ink[1].doubleValue, grid.bounds.size.width, 3);
}

- (void)testStartPaddingIsOnTheRightInARightToLeftLayout
{
  UIView *grid = [self gridForConfig:[self configWithStart:30 end:0] direction:NSWritingDirectionRightToLeft];
  NSArray<NSNumber *> *ink = [self inkColumnsOfView:grid];
  XCTAssertEqualWithAccuracy(ink[0].doubleValue, 0, 2);
  XCTAssertEqualWithAccuracy(ink[1].doubleValue, grid.bounds.size.width - 30, 3);
}

@end
