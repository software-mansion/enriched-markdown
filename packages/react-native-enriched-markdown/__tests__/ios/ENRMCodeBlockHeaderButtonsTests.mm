#import "../../ios/parser/ENRMMarkdownParser.h"
#import "../../ios/segments/ENRMCodeBlockContainerView.h"
#import "../../ios/styles/StyleConfig.h"
#import <XCTest/XCTest.h>

// A code block's Copy and Wrap lines buttons were squares as tall as the header, about 31 pt at the
// default style. Each takes touches in a square of at least 44 pt (Android's side is #1248).

static const CGFloat kENRMHeaderButtonsTestWidth = 390;
static const CGFloat kENRMHeaderButtonsTestPadding = 16;

static ENRMCodeBlockContainerView *ENRMHeaderButtonsBlock(CGFloat width, CGFloat padding, BOOL showsWrapButton)
{
  MarkdownASTNode *ast = [[[ENRMMarkdownParser alloc] init] parseMarkdown:@"```ts\nconst ready = true;\n```"
                                                                    flags:[ENRMMd4cFlags defaultFlags]
                                                                    isGFM:YES];
  // The default markdownStyle's code block, which JS fills in.
  StyleConfig *config = [[StyleConfig alloc] init];
  [config setCodeBlockFontSize:14];
  [config setCodeBlockPadding:padding];
  [config setCodeBlockBorderWidth:1];
  ENRMCodeBlockContainerView *block = [[ENRMCodeBlockContainerView alloc] initWithConfig:config];
  block.showsWrapButton = showsWrapButton;
  [block applyCodeBlockNode:ast.children.firstObject];
  block.frame = CGRectMake(0, 0, width, [block measureHeight:width]);
  [block layoutIfNeeded];
  return block;
}

// The header's buttons by their left edge, so Wrap lines comes before Copy.
static NSArray<UIButton *> *ENRMHeaderButtons(UIView *block)
{
  NSMutableArray<UIButton *> *buttons = [NSMutableArray array];
  for (UIView *subview in block.subviews) {
    if ([subview isKindOfClass:[UIButton class]]) {
      [buttons addObject:(UIButton *)subview];
    }
  }
  return [buttons sortedArrayUsingComparator:^NSComparisonResult(UIButton *a, UIButton *b) {
    return [@(CGRectGetMidX(a.frame)) compare:@(CGRectGetMidX(b.frame))];
  }];
}

// The part of `block`, in whole points, whose touches reach `button`. Hit testing gives a point to one
// view, so two buttons' areas never overlap; what they can do is take room from each other.
static CGRect ENRMHeaderButtonReach(UIView *block, UIButton *button)
{
  CGRect reach = CGRectNull;
  for (CGFloat y = 0; y < block.bounds.size.height; y++) {
    for (CGFloat x = 0; x < block.bounds.size.width; x++) {
      if ([block hitTest:CGPointMake(x + 0.5, y + 0.5) withEvent:nil] == button) {
        reach = CGRectUnion(reach, CGRectMake(x, y, 1, 1));
      }
    }
  }
  return reach;
}

@interface ENRMCodeBlockHeaderButtonsTests : XCTestCase
@end

@implementation ENRMCodeBlockHeaderButtonsTests

- (void)testEachHeaderButtonTakesTouchesInA44ptSquare
{
  ENRMCodeBlockContainerView *block =
      ENRMHeaderButtonsBlock(kENRMHeaderButtonsTestWidth, kENRMHeaderButtonsTestPadding, YES);
  NSArray<UIButton *> *buttons = ENRMHeaderButtons(block);
  XCTAssertEqual(buttons.count, 2u);
  for (UIButton *button in buttons) {
    CGRect reach = ENRMHeaderButtonReach(block, button);
    XCTAssertGreaterThanOrEqual(reach.size.width, 44);
    XCTAssertGreaterThanOrEqual(reach.size.height, 44);
  }
}

- (void)testTheCopyIconEndsAtTheContentInset
{
  ENRMCodeBlockContainerView *block =
      ENRMHeaderButtonsBlock(kENRMHeaderButtonsTestWidth, kENRMHeaderButtonsTestPadding, YES);
  UIButton *copy = ENRMHeaderButtons(block).lastObject;
  [copy layoutIfNeeded];
  CGRect icon = [copy convertRect:copy.imageView.frame toView:block];
  CGFloat inset = [block.config codeBlockPadding] + [block.config codeBlockBorderWidth];
  XCTAssertEqualWithAccuracy(CGRectGetMaxX(icon), kENRMHeaderButtonsTestWidth - inset, 1);
}

- (void)testHeaderButtonsLeaveTheCodeItsTouchesAtASmallPadding
{
  for (NSNumber *padding in @[ @0, @4, @8 ]) {
    ENRMCodeBlockContainerView *block = ENRMHeaderButtonsBlock(kENRMHeaderButtonsTestWidth, padding.doubleValue, YES);
    UIView *codePane = nil;
    for (UIView *subview in block.subviews) {
      if ([subview isKindOfClass:[UIScrollView class]]) {
        codePane = subview;
      }
    }
    XCTAssertNotNil(codePane);
    CGFloat codeTop =
        CGRectGetMinY(codePane.frame) + [block.config codeBlockPadding] + [block.config codeBlockBorderWidth];
    for (UIButton *button in ENRMHeaderButtons(block)) {
      CGRect reach = ENRMHeaderButtonReach(block, button);
      XCTAssertFalse(CGRectIsNull(reach), @"padding %@", padding);
      XCTAssertLessThanOrEqual(CGRectGetMaxY(reach), ceil(codeTop), @"padding %@", padding);
    }
  }
}

// Too narrow for two 44 pt squares: the buttons share the room, so neither covers the other.
- (void)testANarrowBlockSharesTheRoomBetweenItsButtons
{
  for (NSNumber *width in @[ @80, @60, @40 ]) {
    ENRMCodeBlockContainerView *block = ENRMHeaderButtonsBlock(width.doubleValue, kENRMHeaderButtonsTestPadding, YES);
    NSArray<UIButton *> *buttons = ENRMHeaderButtons(block);
    CGRect wrap = ENRMHeaderButtonReach(block, buttons.firstObject);
    CGRect copy = ENRMHeaderButtonReach(block, buttons.lastObject);
    XCTAssertFalse(CGRectIsNull(wrap), @"%@ pt", width);
    XCTAssertFalse(CGRectIsNull(copy), @"%@ pt", width);
    XCTAssertEqualWithAccuracy(wrap.size.width, copy.size.width, 1, @"%@ pt", width);
  }
}

@end
