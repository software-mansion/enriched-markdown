#import "../../ios/parser/ENRMMarkdownParser.h"
#import "../../ios/parser/MarkdownASTNode.h"
#import "../../ios/renderer/AttributedRenderer.h"
#import "../../ios/renderer/RenderContext.h"
#import "../../ios/styles/StyleConfig.h"
#import <XCTest/XCTest.h>

@interface ENRMHeadingSpacingTests : XCTestCase
@end

@implementation ENRMHeadingSpacingTests

- (NSAttributedString *)renderMarkdown:(NSString *)markdown
                                config:(StyleConfig *)config
                               context:(RenderContext *)context
{
  MarkdownASTNode *root = [[[ENRMMarkdownParser alloc] init] parseMarkdown:markdown];
  AttributedRenderer *renderer = [[AttributedRenderer alloc] initWithConfig:config];
  return [renderer renderNodes:root.children context:context block:nil];
}

- (void)testRegisteredHeadingRangeCoversTheHeadingTextNotTheSpacer
{
  StyleConfig *config = [[StyleConfig alloc] init];
  [config setH2MarginTop:16];
  RenderContext *context = [[RenderContext alloc] init];

  NSAttributedString *text = [self renderMarkdown:@"intro\n\n## Heading\n\nafter" config:config context:context];

  XCTAssertEqual(context.headingRanges.count, 1u);
  NSRange range = context.headingRanges.firstObject.rangeValue;
  XCTAssertEqualObjects([text.string substringWithRange:range], @"Heading");
}

- (void)testHeadingMarginTopIsAddedToThePreviousBlocksMarginBottom
{
  StyleConfig *config = [[StyleConfig alloc] init];
  [config setH2MarginTop:16];
  RenderContext *context = [[RenderContext alloc] init];

  NSAttributedString *text = [self renderMarkdown:@"intro\n\n## Heading" config:config context:context];

  NSRange heading = context.headingRanges.firstObject.rangeValue;
  XCTAssertGreaterThan(heading.location, 1u);
  NSUInteger spacerIndex = heading.location - 1;
  XCTAssertEqual([text.string characterAtIndex:spacerIndex], (unichar)'\n');
  NSParagraphStyle *spacer = [text attribute:NSParagraphStyleAttributeName atIndex:spacerIndex effectiveRange:NULL];
  NSParagraphStyle *previous = [text attribute:NSParagraphStyleAttributeName atIndex:0 effectiveRange:NULL];
  // The paragraph's own bottom margin stays; the heading's top margin sits on the spacer, so the
  // two add up instead of collapsing to the larger one.
  XCTAssertEqualWithAccuracy(spacer.paragraphSpacing, 16, 0.01);
  XCTAssertEqualWithAccuracy(previous.paragraphSpacing, config.paragraphMarginBottom, 0.01);
}

@end
