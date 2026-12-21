#import "../../ios/input/ENRMBlockStore.h"
#import "../../ios/input/ENRMInputBlockquoteDrawer.h"
#import "../../ios/input/ENRMInputLayoutManager.h"
#import <XCTest/XCTest.h>

@protocol ENRMBlockToggleInput <NSObject>
- (void)setValue:(NSString *)markdown;
- (void)toggleBlockquote;
- (void)toggleUnorderedList;
- (void)outdentList;
- (void)indentList;
- (BOOL)textView:(UITextView *)textView shouldChangeTextInRange:(NSRange)range replacementText:(NSString *)text;
- (void)textViewDidChange:(UITextView *)textView;
- (void)textViewDidChangeSelection:(UITextView *)textView;
@end

@interface ENRMInputBlockToggleTests : XCTestCase
@end

@implementation ENRMInputBlockToggleTests {
  UIView<ENRMBlockToggleInput> *_input;
  UITextView *_textView;
}

- (void)setUp
{
  [super setUp];
  _input = [[NSClassFromString(@"EnrichedMarkdownTextInput") alloc] initWithFrame:CGRectMake(0, 0, 320, 200)];
  _textView = [_input valueForKey:@"contentView"];
  _textView.frame = _input.bounds;
}

- (void)selectRange:(NSRange)range
{
  _textView.selectedRange = range;
  [_input textViewDidChangeSelection:_textView];
}

- (void)pressReturnAtTheEnd
{
  [self selectRange:NSMakeRange(_textView.text.length, 0)];
  if ([_input textView:_textView shouldChangeTextInRange:_textView.selectedRange replacementText:@"\n"]) {
    [_textView insertText:@"\n"];
    NSInteger phase = [[[_input valueForKey:@"editSession"] valueForKey:@"phase"] integerValue];
    if (phase != 0) {
      [_input textViewDidChange:_textView];
    }
    [_input textViewDidChangeSelection:_textView];
  }
}

- (NSArray<ENRMBlockRange *> *)blocks
{
  return ((ENRMBlockStore *)[_input valueForKey:@"blockStore"]).allRanges;
}

- (BOOL)drawsTheLastLineQuoteBar
{
  return ((ENRMInputLayoutManager *)[_input valueForKey:@"layoutManager"]).blockquoteDrawer.trailingQuote;
}

- (void)testSelectAllQuoteOffClearsTheEmptyLastQuoteLine
{
  [_input setValue:@"> a\n> b"];
  [self pressReturnAtTheEnd];
  XCTAssertEqualObjects(_textView.text, @"a\nb\n");
  XCTAssertEqual([self blocks].count, 3u);
  XCTAssertTrue([self drawsTheLastLineQuoteBar]);

  [self selectRange:NSMakeRange(0, _textView.text.length)];
  [_input toggleBlockquote];

  XCTAssertEqual([self blocks].count, 0u);
  XCTAssertFalse([self drawsTheLastLineQuoteBar]);
}

- (void)testQuoteOffOnTheLineAboveKeepsTheEmptyLastQuoteLine
{
  [_input setValue:@"> a\n> b"];
  [self pressReturnAtTheEnd];

  [self selectRange:NSMakeRange(3, 0)];
  [_input toggleBlockquote];

  XCTAssertEqual([self blocks].count, 2u);
  XCTAssertTrue([self drawsTheLastLineQuoteBar]);
}

- (void)testSelectAllListOffClearsTheEmptyLastListItem
{
  [_input setValue:@"- a\n- b"];
  [self pressReturnAtTheEnd];
  XCTAssertEqual([self blocks].count, 3u);

  [self selectRange:NSMakeRange(0, _textView.text.length)];
  [_input toggleUnorderedList];

  XCTAssertEqual([self blocks].count, 0u);
}

- (void)testSelectAllQuoteOnQuotesTheEmptyLastLineToo
{
  [_input setValue:@"a\nb"];
  [self pressReturnAtTheEnd];
  XCTAssertEqualObjects(_textView.text, @"a\nb\n");
  XCTAssertEqual([self blocks].count, 0u);

  [self selectRange:NSMakeRange(0, _textView.text.length)];
  [_input toggleBlockquote];

  XCTAssertEqual([self blocks].count, 3u);
  XCTAssertTrue([self drawsTheLastLineQuoteBar]);
}

- (void)testSelectAllListOnListsTheEmptyLastLineToo
{
  [_input setValue:@"a\nb"];
  [self pressReturnAtTheEnd];

  [self selectRange:NSMakeRange(0, _textView.text.length)];
  [_input toggleUnorderedList];

  XCTAssertEqual([self blocks].count, 3u);
}

- (void)testSelectAllOutdentAtTheTopLevelClearsTheEmptyLastListItem
{
  [_input setValue:@"- a\n- b"];
  [self pressReturnAtTheEnd];
  XCTAssertEqual([self blocks].count, 3u);

  [self selectRange:NSMakeRange(0, _textView.text.length)];
  [_input outdentList];

  XCTAssertEqual([self blocks].count, 0u);
}

- (void)testIndentOverASelectionReachingTheEndIndentsTheEmptyLastListItem
{
  [_input setValue:@"- a\n- b"];
  [self pressReturnAtTheEnd];
  XCTAssertEqual([self blocks].count, 3u);

  [self selectRange:NSMakeRange(2, _textView.text.length - 2)];
  [_input indentList];

  NSArray<ENRMBlockRange *> *blocks = [self blocks];
  XCTAssertEqual(blocks.count, 3u);
  XCTAssertEqual(blocks[0].level, 0);
  XCTAssertEqual(blocks[1].level, 1);
  XCTAssertEqual(blocks[2].level, 1);
}

@end
