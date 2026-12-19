#import "../../ios/parser/ENRMMarkdownParser.h"
#import "../../ios/parser/MarkdownASTNode.h"
#import "../../ios/segments/ENRMTableIOSGridView.h"
#import "../../ios/segments/TableContainerView.h"
#import "../../ios/styles/StyleConfig.h"
#import "../../ios/utils/HTMLGenerator.h"
#import <XCTest/XCTest.h>

static UIView *ENRMHeaderWeightTestGrid(UIView *view)
{
  for (UIView *subview in view.subviews) {
    if ([subview isKindOfClass:[ENRMTableIOSGridView class]])
      return subview;
    UIView *grid = ENRMHeaderWeightTestGrid(subview);
    if (grid)
      return grid;
  }
  return nil;
}

@interface ENRMTableHeaderFontWeightTests : XCTestCase
@end

@implementation ENRMTableHeaderFontWeightTests

- (StyleConfig *)configWithHeaderWeight:(NSString *)weight
{
  StyleConfig *config = [[StyleConfig alloc] init];
  [config setTableFontSize:14];
  [config setTableColor:[RCTUIColor blackColor]];
  [config setTableHeaderTextColor:[RCTUIColor blackColor]];
  [config setTableCellPaddingHorizontal:0];
  [config setTableCellPaddingVertical:0];
  [config setTableBorderWidth:0];
  [config setTableHeaderFontWeight:weight];
  return config;
}

// The header is the widest cell, so the table is as wide as the header text at its weight.
- (CGFloat)widthOfHeaderTableWithConfig:(StyleConfig *)config
{
  ENRMMarkdownParser *parser = [[ENRMMarkdownParser alloc] init];
  MarkdownASTNode *root = [parser parseMarkdown:@"| WWWWWWWWWW |\n| - |\n| a |"
                                          flags:[ENRMMd4cFlags defaultFlags]
                                          isGFM:YES];
  TableContainerView *view = [[TableContainerView alloc] initWithConfig:config];
  [view applyTableNode:root.children.firstObject];
  view.frame = CGRectMake(0, 0, 1000, [view measureHeight:1000]);
  [view layoutIfNeeded];
  return ENRMHeaderWeightTestGrid(view).frame.size.width;
}

- (void)testUnsetHeaderWeightIsBold
{
  StyleConfig *config = [self configWithHeaderWeight:nil];
  XCTAssertEqualObjects(config.tableHeaderFontWeight, @"bold");
  XCTAssertEqualWithAccuracy([self widthOfHeaderTableWithConfig:config],
                             [self widthOfHeaderTableWithConfig:[self configWithHeaderWeight:@"bold"]], 0.5);
}

- (void)testHeaderWeightAppliesToTheHeaderCells
{
  CGFloat boldWidth = [self widthOfHeaderTableWithConfig:[self configWithHeaderWeight:nil]];
  CGFloat regularWidth = [self widthOfHeaderTableWithConfig:[self configWithHeaderWeight:@"normal"]];
  XCTAssertLessThan(regularWidth, boldWidth);
}

- (NSString *)tableHTMLWithHeaderWeight:(NSString *)weight
{
  NSArray *rows = @[
    @[ @{@"attributedText" : [[NSAttributedString alloc] initWithString:@"h"], @"isHeader" : @YES, @"alignment" : @0} ],
    @[ @{@"attributedText" : [[NSAttributedString alloc] initWithString:@"b"], @"isHeader" : @NO, @"alignment" : @0} ],
  ];
  return generateTableHTML(rows, [self configWithHeaderWeight:weight]);
}

- (void)testCopiedHtmlUsesTheHeaderWeight
{
  NSString *html = [self tableHTMLWithHeaderWeight:@"500"];
  XCTAssertTrue([html containsString:@"font-weight: 500;"], @"%@", html);
  XCTAssertTrue([html containsString:@"font-weight: normal;"], @"%@", html);
  XCTAssertTrue([[self tableHTMLWithHeaderWeight:nil] containsString:@"font-weight: 700;"]);
}

- (void)testCopiedHtmlRejectsAHeaderWeightThatIsNotAFontWeight
{
  NSString *html = [self tableHTMLWithHeaderWeight:@"500;\" onmouseover=\"alert(1)"];
  XCTAssertFalse([html containsString:@"onmouseover"], @"%@", html);
  XCTAssertFalse([html containsString:@"font-weight: 500"], @"%@", html);
}

@end
