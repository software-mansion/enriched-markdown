#import <XCTest/XCTest.h>

@interface UIView (ENRMInputBlockKeyTests)
- (void)setValue:(NSString *)markdown;
- (NSString *)currentMarkdown;
- (BOOL)textView:(UITextView *)textView shouldChangeTextInRange:(NSRange)range replacementText:(NSString *)text;
@end

@interface ENRMInputBlockKeyTests : XCTestCase
@end

@implementation ENRMInputBlockKeyTests {
  UIView *_input;
  UITextView *_textView;
}

- (void)setUp
{
  _input = [[NSClassFromString(@"EnrichedMarkdownTextInput") alloc] initWithFrame:CGRectMake(0, 0, 200, 120)];
  _textView = [_input valueForKey:@"contentView"];
  [_input setValue:@"> a\n> b"];
}

- (BOOL)allowsDeletingRange:(NSRange)range withSelection:(NSRange)selection
{
  _textView.selectedRange = selection;
  return [_input textView:_textView shouldChangeTextInRange:range replacementText:@""];
}

- (void)testBackspaceAtTheStartOfAQuoteLineEndsTheQuote
{
  XCTAssertFalse([self allowsDeletingRange:NSMakeRange(1, 1) withSelection:NSMakeRange(2, 0)]);
  XCTAssertEqualObjects([_input currentMarkdown], @"> a\n\nb");
}

- (void)testForwardDeleteAtTheEndOfTheLineAboveKeepsBothQuoteLines
{
  XCTAssertTrue([self allowsDeletingRange:NSMakeRange(1, 1) withSelection:NSMakeRange(1, 0)]);
  XCTAssertEqualObjects([_input currentMarkdown], @"> a\n> b");
}

- (void)testDeletingASelectedLineBreakKeepsBothQuoteLines
{
  XCTAssertTrue([self allowsDeletingRange:NSMakeRange(1, 1) withSelection:NSMakeRange(1, 1)]);
  XCTAssertEqualObjects([_input currentMarkdown], @"> a\n> b");
}

@end
