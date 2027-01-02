#import "../../ios/parser/ENRMMarkdownParser.h"
#import "../../ios/parser/MarkdownASTNode.h"
#import "../../ios/segments/ENRMBlockquoteContainerView.h"
#import "../../ios/segments/ENRMListContainerView.h"
#import "../../ios/segments/ENRMTableIOSGridView.h"
#import "../../ios/segments/TableContainerView.h"
#import "../../ios/styles/StyleConfig.h"
#import "../../ios/views/EnrichedMarkdownInternalText.h"
#import <XCTest/XCTest.h>

static MarkdownASTNode *ENRMQuoteTapNode(NSString *markdown)
{
  MarkdownASTNode *ast = [[[ENRMMarkdownParser alloc] init] parseMarkdown:markdown
                                                                    flags:[ENRMMd4cFlags defaultFlags]
                                                                    isGFM:YES];
  for (MarkdownASTNode *child in ast.children) {
    if (child.type == MarkdownNodeTypeBlockquote) {
      return child;
    }
  }
  return nil;
}

static BOOL ENRMQuoteTapPointOfWord(UIView *root, UIView *view, NSString *word, CGPoint *point)
{
  if ([view isKindOfClass:[EnrichedMarkdownInternalText class]]) {
    UITextView *textView = ((EnrichedMarkdownInternalText *)view).textView;
    NSRange range = [ENRMGetAttributedText(textView).string rangeOfString:word];
    if (range.location != NSNotFound) {
      NSLayoutManager *layoutManager = textView.layoutManager;
      NSRange glyphs = [layoutManager glyphRangeForCharacterRange:range actualCharacterRange:NULL];
      CGRect rect = [layoutManager boundingRectForGlyphRange:glyphs inTextContainer:textView.textContainer];
      CGPoint middle = CGPointMake(CGRectGetMidX(rect) + textView.textContainerInset.left,
                                   CGRectGetMidY(rect) + textView.textContainerInset.top);
      *point = [textView convertPoint:middle toView:root];
      return YES;
    }
  }
  for (UIView *subview in view.subviews) {
    if (ENRMQuoteTapPointOfWord(root, subview, word, point)) {
      return YES;
    }
  }
  return NO;
}

static id ENRMQuoteTapFindSubview(UIView *view, Class cls)
{
  if ([view isKindOfClass:cls]) {
    return view;
  }
  for (UIView *subview in view.subviews) {
    id found = ENRMQuoteTapFindSubview(subview, cls);
    if (found) {
      return found;
    }
  }
  return nil;
}

@interface BlockquotePressableItemTests : XCTestCase
@end

@implementation BlockquotePressableItemTests {
  ENRMBlockquoteContainerView *_quote;
}

- (void)setUp
{
  StyleConfig *config = [[StyleConfig alloc] init];
  [config setTableFontSize:16];
  _quote = [[ENRMBlockquoteContainerView alloc] initWithConfig:config];
  [_quote applyBlockquoteNode:ENRMQuoteTapNode(@"> [link](https://l.example) plain ||secret|| tail\n"
                                               @">\n"
                                               @"> - [ ] todo\n"
                                               @">\n"
                                               @"> | A |\n"
                                               @"> | --- |\n"
                                               @"> | ||cell|| |\n"
                                               @">\n"
                                               @"> > nested [deep](https://d.example)\n")
              taskIndexOffset:0];
  _quote.frame = CGRectMake(0, 0, 320, 1000);
  [_quote layoutIfNeeded];
}

- (CGPoint)pointOfWord:(NSString *)word
{
  CGPoint point = CGPointZero;
  XCTAssertTrue(ENRMQuoteTapPointOfWord(_quote, _quote, word, &point), @"no text view shows %@", word);
  return point;
}

- (BOOL)handlesWord:(NSString *)word includeTextPress:(BOOL)includeTextPress
{
  return [_quote handlesTapAtPoint:[self pointOfWord:word] includeImages:NO includeTextPress:includeTextPress];
}

- (void)testLinksAndHiddenSpoilersBelongToTheQuote
{
  XCTAssertTrue([self handlesWord:@"link" includeTextPress:NO]);
  XCTAssertTrue([self handlesWord:@"secret" includeTextPress:NO]);
  XCTAssertTrue([self handlesWord:@"deep" includeTextPress:NO], @"a link in a nested quote");

  XCTAssertFalse([self handlesWord:@"plain" includeTextPress:NO]);
  XCTAssertFalse([self handlesWord:@"nested" includeTextPress:NO]);

  XCTAssertFalse([self handlesWord:@"todo" includeTextPress:NO]);

  XCTAssertTrue([self handlesWord:@"plain" includeTextPress:YES], @"text presses on");
}

- (void)testAHiddenSpoilerInATableInAQuoteBelongsToTheQuote
{
  ENRMTableIOSGridView *grid = ENRMQuoteTapFindSubview(_quote, [ENRMTableIOSGridView class]);
  XCTAssertNotNil(grid);
  NSValue *spoiler = nil;
  for (CGFloat y = 1; y < grid.bounds.size.height && !spoiler; y += 2) {
    for (CGFloat x = 1; x < grid.bounds.size.width && !spoiler; x += 2) {
      if ([grid hasHiddenSpoilerAtPoint:CGPointMake(x, y)]) {
        spoiler = [NSValue valueWithCGPoint:CGPointMake(x, y)];
      }
    }
  }
  XCTAssertNotNil(spoiler);
  CGPoint quotePoint = [grid convertPoint:spoiler.CGPointValue toView:_quote];
  XCTAssertTrue([_quote handlesTapAtPoint:quotePoint includeImages:NO includeTextPress:NO]);
  XCTAssertFalse([_quote handlesTapAtPoint:[grid convertPoint:CGPointMake(1, 1) toView:_quote]
                             includeImages:NO
                          includeTextPress:NO]);
}

- (void)showNativeListInQuote
{
  [_quote applyBlockquoteNode:ENRMQuoteTapNode(@"> - [link](https://l.example) ||secret|| plain\n>\n"
                                               @">   | A |\n>   | --- |\n>   | ||cell|| |\n>\n"
                                               @">   > nested ||deep||\n")
              taskIndexOffset:0];
  _quote.frame = CGRectMake(0, 0, 320, 1000);
  [_quote layoutIfNeeded];
  XCTAssertNotNil(ENRMQuoteTapFindSubview(_quote, [ENRMListContainerView class]));
}

- (void)testNativeListLinksAndSpoilersBelongToTheirContainingQuote
{
  [self showNativeListInQuote];
  XCTAssertTrue([self handlesWord:@"link" includeTextPress:NO]);
  XCTAssertTrue([self handlesWord:@"secret" includeTextPress:NO]);
  XCTAssertTrue([self handlesWord:@"deep" includeTextPress:NO]);
  XCTAssertFalse([self handlesWord:@"plain" includeTextPress:NO]);
  XCTAssertTrue([self handlesWord:@"plain" includeTextPress:YES]);
}

- (void)checkSpoilerModeOfNativeListLeaves:(ENRMSpoilerOverlay)mode
{
  NSUInteger leaves = 0;
  for (UIView *child in ENRMDescendantSegmentViews(_quote.segmentViews)) {
    if ([child isKindOfClass:[EnrichedMarkdownInternalText class]]) {
      XCTAssertEqual(((EnrichedMarkdownInternalText *)child).spoilerOverlay, mode);
      leaves++;
    } else if ([child isKindOfClass:[TableContainerView class]]) {
      XCTAssertEqual(((TableContainerView *)child).spoilerOverlay, mode);
      leaves++;
    }
  }
  XCTAssertGreaterThanOrEqual(leaves, 3u);
}

- (void)testSpoilerModeReachesNativeListLeavesOnCreationAndLiveUpdates
{
  _quote.spoilerOverlay = ENRMSpoilerOverlaySolid;
  [self showNativeListInQuote];
  [self checkSpoilerModeOfNativeListLeaves:ENRMSpoilerOverlaySolid];
  _quote.spoilerOverlay = ENRMSpoilerOverlayParticles;
  [self checkSpoilerModeOfNativeListLeaves:ENRMSpoilerOverlayParticles];
  _quote.spoilerOverlay = ENRMSpoilerOverlaySolid;
  [self checkSpoilerModeOfNativeListLeaves:ENRMSpoilerOverlaySolid];
}

@end
