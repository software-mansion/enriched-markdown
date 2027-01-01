#import "../../ios/parser/ENRMMarkdownParser.h"
#import "../../ios/parser/MarkdownASTNode.h"
#import "../../ios/renderer/AttributedRenderer.h"
#import "../../ios/renderer/ListItemRenderer.h"
#import "../../ios/renderer/RenderContext.h"
#import "../../ios/styles/StyleConfig.h"
#import "../../ios/utils/BlockquoteBorder.h"
#import "../../ios/utils/ParagraphStyleUtils.h"
#import <XCTest/XCTest.h>

@interface ENRMListBlockquoteTests : XCTestCase
@end

@implementation ENRMListBlockquoteTests

- (NSAttributedString *)renderMarkdown:(NSString *)markdown config:(StyleConfig *)config
{
  MarkdownASTNode *root = [[[ENRMMarkdownParser alloc] init] parseMarkdown:markdown
                                                                     flags:[ENRMMd4cFlags defaultFlags]
                                                                     isGFM:YES];
  AttributedRenderer *renderer = [[AttributedRenderer alloc] initWithConfig:config];
  return [renderer renderNodes:root.children context:[[RenderContext alloc] init] block:nil];
}

- (StyleConfig *)listBlockquoteConfig
{
  StyleConfig *config = [[StyleConfig alloc] init];
  [config setParagraphFontSize:16];
  [config setParagraphMarginBottom:16];
  [config setListStyleFontSize:16];
  [config setListStyleLineHeight:36];
  [config setListStyleMarginLeft:24];
  [config setListStyleGapWidth:12];
  [config setListStyleItemSpacing:4];
  [config setListStyleMarginBottom:16];
  [config setBlockquoteFontSize:16];
  [config setBlockquoteLineHeight:22];
  [config setBlockquoteBorderWidth:3];
  [config setBlockquoteGapWidth:13];
  [config setBlockquotePadding:6];
  [config setBlockquoteMarginTop:8];
  [config setBlockquoteMarginBottom:12];
  return config;
}

- (void)testBlockquoteInsideListItemKeepsOwnLineHeightIndentAndSpacers
{
  StyleConfig *config = [self listBlockquoteConfig];
  NSAttributedString *text = [self renderMarkdown:@"1. before\n\n   > quote\n\n   after" config:config];

  NSRange beforeRange = [text.string rangeOfString:@"before"];
  NSRange quoteRange = [text.string rangeOfString:@"quote"];
  NSRange afterRange = [text.string rangeOfString:@"after"];
  XCTAssertNotEqual(beforeRange.location, NSNotFound);
  XCTAssertNotEqual(quoteRange.location, NSNotFound);
  XCTAssertNotEqual(afterRange.location, NSNotFound);

  NSParagraphStyle *beforeStyle = [text attribute:NSParagraphStyleAttributeName
                                          atIndex:beforeRange.location
                                   effectiveRange:NULL];
  CGFloat listIndent = beforeStyle.firstLineHeadIndent;
  XCTAssertGreaterThan(listIndent, 0);

  // Quote text must not be overwritten by ListItemRenderer.
  XCTAssertNil([text attribute:ListDepthAttribute atIndex:quoteRange.location effectiveRange:NULL]);
  XCTAssertEqualObjects([text attribute:BlockquoteDepthAttributeName atIndex:quoteRange.location effectiveRange:NULL],
                        @0);
  NSNumber *quoteIndent = [text attribute:BlockquoteIndentAttributeName
                                  atIndex:quoteRange.location
                           effectiveRange:NULL];
  XCTAssertEqualWithAccuracy(quoteIndent.doubleValue, listIndent, 0.01);

  NSParagraphStyle *quoteStyle = [text attribute:NSParagraphStyleAttributeName
                                         atIndex:quoteRange.location
                                  effectiveRange:NULL];
  CGFloat levelSpacing = config.blockquoteBorderWidth + config.blockquoteGapWidth;
  XCTAssertEqualWithAccuracy(quoteStyle.firstLineHeadIndent, listIndent + levelSpacing, 0.01);
  XCTAssertEqualWithAccuracy(quoteStyle.headIndent, listIndent + levelSpacing, 0.01);
  XCTAssertEqualWithAccuracy(quoteStyle.minimumLineHeight, 22, 0.01);
  XCTAssertEqualWithAccuracy(quoteStyle.paragraphSpacing, 0, 0.01);

  // Padding spacers inside the quote keep their 6pt height instead of list line height (36pt).
  __block NSUInteger paddingSpacerCount = 0;
  [text enumerateAttribute:BlockquoteSpacerAttributeName
                   inRange:NSMakeRange(0, text.length)
                   options:0
                usingBlock:^(id value, NSRange range, BOOL *stop) {
                  if (![value boolValue]) {
                    return;
                  }
                  paddingSpacerCount += 1;
                  NSParagraphStyle *spacerStyle = [text attribute:NSParagraphStyleAttributeName
                                                          atIndex:range.location
                                                   effectiveRange:NULL];
                  XCTAssertEqualWithAccuracy(spacerStyle.minimumLineHeight, 6, 0.01);
                  XCTAssertEqualWithAccuracy(spacerStyle.maximumLineHeight, 6, 0.01);
                }];
  XCTAssertEqual(paddingSpacerCount, 2u);

  // Margin spacers before and after the quote keep their 1pt line height and configured spacing.
  NSMutableArray<NSNumber *> *marginSpacings = [NSMutableArray array];
  [text enumerateAttribute:ENRMBlockSpacerAttributeName
                   inRange:NSMakeRange(0, text.length)
                   options:0
                usingBlock:^(id value, NSRange range, BOOL *stop) {
                  if (![value boolValue]) {
                    return;
                  }
                  NSParagraphStyle *spacerStyle = [text attribute:NSParagraphStyleAttributeName
                                                          atIndex:range.location
                                                   effectiveRange:NULL];
                  XCTAssertEqualWithAccuracy(spacerStyle.minimumLineHeight, 1, 0.01);
                  XCTAssertEqualWithAccuracy(spacerStyle.maximumLineHeight, 1, 0.01);
                  [marginSpacings addObject:@(spacerStyle.paragraphSpacing)];
                }];
  XCTAssertEqualObjects(marginSpacings, (@[ @8, @12 ]));
}

- (void)testMultiParagraphBlockquoteKeepsInternalSpacingAndZeroesTrailingSpacing
{
  StyleConfig *config = [self listBlockquoteConfig];
  [config setBlockquotePadding:0];
  NSAttributedString *text = [self renderMarkdown:@"> first\n>\n> second\n\nafter" config:config];

  NSRange firstRange = [text.string rangeOfString:@"first"];
  NSRange secondRange = [text.string rangeOfString:@"second"];
  XCTAssertNotEqual(firstRange.location, NSNotFound);
  XCTAssertNotEqual(secondRange.location, NSNotFound);

  NSParagraphStyle *firstStyle = [text attribute:NSParagraphStyleAttributeName
                                         atIndex:firstRange.location
                                  effectiveRange:NULL];
  NSParagraphStyle *secondStyle = [text attribute:NSParagraphStyleAttributeName
                                          atIndex:secondRange.location
                                   effectiveRange:NULL];
  XCTAssertEqualWithAccuracy(firstStyle.paragraphSpacing, 16, 0.01);
  XCTAssertEqualWithAccuracy(secondStyle.paragraphSpacing, 0, 0.01);
}

- (void)testListEndingInBlockquoteCollapsesTrailingBlockSpacers
{
  StyleConfig *config = [self listBlockquoteConfig];
  [config setBlockquotePadding:0];
  [config setBlockquoteMarginTop:0];
  [config setBlockquoteMarginBottom:12];
  [config setListStyleMarginBottom:18];

  NSAttributedString *text = [self renderMarkdown:@"1. item\n\n   > quote\n\nafter" config:config];
  NSRange quoteRange = [text.string rangeOfString:@"quote"];
  NSRange afterRange = [text.string rangeOfString:@"after"];
  XCTAssertNotEqual(quoteRange.location, NSNotFound);
  XCTAssertNotEqual(afterRange.location, NSNotFound);

  NSRange betweenRange = NSMakeRange(NSMaxRange(quoteRange), afterRange.location - NSMaxRange(quoteRange));
  NSMutableArray<NSNumber *> *spacers = [NSMutableArray array];
  [text enumerateAttribute:ENRMBlockSpacerAttributeName
                   inRange:betweenRange
                   options:0
                usingBlock:^(id value, NSRange range, BOOL *stop) {
                  if (![value boolValue]) {
                    return;
                  }
                  NSParagraphStyle *style = [text attribute:NSParagraphStyleAttributeName
                                                    atIndex:range.location
                                             effectiveRange:NULL];
                  [spacers addObject:@(style.paragraphSpacing)];
                }];

  XCTAssertEqual(spacers.count, 1u);
  XCTAssertEqualWithAccuracy(spacers.firstObject.doubleValue, 18, 0.01);
}

- (void)testCheckedTaskItemPreservesNestedBlockquoteTextStyle
{
  StyleConfig *config = [self listBlockquoteConfig];
  [config setBlockquoteColor:[RCTUIColor magentaColor]];
  [config setTaskListCheckedTextColor:[RCTUIColor grayColor]];
  [config setTaskListCheckedStrikethrough:YES];

  NSAttributedString *text = [self renderMarkdown:@"- [x] done\n\n  > quoted" config:config];
  NSRange doneRange = [text.string rangeOfString:@"done"];
  NSRange quoteRange = [text.string rangeOfString:@"quoted"];
  XCTAssertNotEqual(doneRange.location, NSNotFound);
  XCTAssertNotEqual(quoteRange.location, NSNotFound);

  XCTAssertNotNil([text attribute:NSStrikethroughStyleAttributeName atIndex:doneRange.location effectiveRange:NULL]);
  XCTAssertNil([text attribute:NSStrikethroughStyleAttributeName atIndex:quoteRange.location effectiveRange:NULL]);
  RCTUIColor *quoteColor = [text attribute:NSForegroundColorAttributeName
                                   atIndex:quoteRange.location
                            effectiveRange:NULL];
  XCTAssertFalse([quoteColor isEqual:[RCTUIColor grayColor]]);
}

@end
