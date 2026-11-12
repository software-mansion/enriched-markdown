#import "../../ios/parser/ENRMMarkdownParser.h"
#import "../../ios/parser/MarkdownASTNode.h"
#import "../../ios/segments/ENRMTableIOSGridView.h"
#import "../../ios/segments/TableContainerView.h"
#import "../../ios/styles/StyleConfig.h"
#import <XCTest/XCTest.h>

static MarkdownASTNode *ENRMColumnWidthTestTable(NSString *markdown)
{
  ENRMMarkdownParser *parser = [[ENRMMarkdownParser alloc] init];
  MarkdownASTNode *root = [parser parseMarkdown:markdown flags:[ENRMMd4cFlags defaultFlags] isGFM:YES];
  for (MarkdownASTNode *child in root.children) {
    if (child.type == MarkdownNodeTypeTable)
      return child;
  }
  return nil;
}

static UIView *ENRMColumnWidthTestGrid(UIView *view)
{
  for (UIView *subview in view.subviews) {
    if ([subview isKindOfClass:[ENRMTableIOSGridView class]])
      return subview;
    UIView *grid = ENRMColumnWidthTestGrid(subview);
    if (grid)
      return grid;
  }
  return nil;
}

@interface ENRMTableColumnWidthTests : XCTestCase
@end

@implementation ENRMTableColumnWidthTests

- (StyleConfig *)config
{
  StyleConfig *config = [[StyleConfig alloc] init];
  [config setTableFontSize:14];
  [config setTableColor:[RCTUIColor blackColor]];
  [config setTableHeaderTextColor:[RCTUIColor blackColor]];
  [config setTableCellPaddingHorizontal:0];
  [config setTableCellPaddingVertical:0];
  [config setTableBorderWidth:0];
  return config;
}

- (NSString *)longCellTable
{
  NSString *longCell = [@"" stringByPaddingToLength:200 withString:@"word " startingAtIndex:0];
  return [NSString stringWithFormat:@"| a |\n| - |\n| %@ |", longCell];
}

- (CGFloat)widthOfTable:(NSString *)markdown config:(StyleConfig *)config
{
  TableContainerView *view = [[TableContainerView alloc] initWithConfig:config];
  [view applyTableNode:ENRMColumnWidthTestTable(markdown)];
  view.frame = CGRectMake(0, 0, 1000, [view measureHeight:1000]);
  [view layoutIfNeeded];
  return ENRMColumnWidthTestGrid(view).frame.size.width;
}

- (CGFloat)heightOfTable:(NSString *)markdown config:(StyleConfig *)config
{
  return [TableContainerView measureHeightForTableNode:ENRMColumnWidthTestTable(markdown)
                                                config:config
                                      allowFontScaling:NO
                                 maxFontSizeMultiplier:0
                                  writingDirectionMode:ENRMWritingDirectionModeFirstStrong
                               resolvedLayoutDirection:NSWritingDirectionLeftToRight];
}

- (void)testDefaultsKeepTheColumnsBetween60And300
{
  XCTAssertEqualWithAccuracy([self widthOfTable:@"| a | b |\n| - | - |\n| c | d |" config:[self config]], 120, 0.5);
  // A wrapped column is as wide as its widest line, so it ends up a little narrower than the limit.
  CGFloat wrappedWidth = [self widthOfTable:[self longCellTable] config:[self config]];
  XCTAssertLessThanOrEqual(wrappedWidth, 300);
  XCTAssertGreaterThan(wrappedWidth, 250);
}

- (void)testMinColumnWidthWidensShortColumns
{
  StyleConfig *config = [self config];
  [config setTableMinColumnWidth:120];
  XCTAssertEqualWithAccuracy([self widthOfTable:@"| a | b |\n| - | - |\n| c | d |" config:config], 240, 0.5);
}

- (void)testMaxColumnWidthCapsColumnsAndWrapsTheirText
{
  StyleConfig *config = [self config];
  [config setTableMaxColumnWidth:100];
  CGFloat cappedWidth = [self widthOfTable:[self longCellTable] config:config];
  XCTAssertLessThanOrEqual(cappedWidth, 100);
  XCTAssertGreaterThan(cappedWidth, 50);
  CGFloat cappedHeight = [self heightOfTable:[self longCellTable] config:config];
  CGFloat defaultHeight = [self heightOfTable:[self longCellTable] config:[self config]];
  XCTAssertGreaterThan(cappedHeight, defaultHeight);
}

- (void)testMaxColumnWidthExcludesTheCellPadding
{
  StyleConfig *unpadded = [self config];
  [unpadded setTableMaxColumnWidth:100];
  StyleConfig *padded = [self config];
  [padded setTableMaxColumnWidth:100];
  [padded setTableCellPaddingHorizontal:10];
  // The text wraps at the same width either way, and the padding is added around it.
  XCTAssertEqualWithAccuracy([self widthOfTable:[self longCellTable] config:padded],
                             [self widthOfTable:[self longCellTable] config:unpadded] + 20, 0.5);
}

@end
