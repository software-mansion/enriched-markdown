#import <XCTest/XCTest.h>

@interface UIView (ENRMInputBlockKeyTests)
- (void)setValue:(NSString *)markdown;
- (NSString *)currentMarkdown;
- (BOOL)textView:(UITextView *)textView shouldChangeTextInRange:(NSRange)range replacementText:(NSString *)text;
- (void)textViewDidChange:(UITextView *)textView;
- (void)textViewDidChangeSelection:(UITextView *)textView;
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

- (void)type:(NSString *)text
{
  if ([_input textView:_textView shouldChangeTextInRange:_textView.selectedRange replacementText:text]) {
    [_textView insertText:text];
    if ([[[_input valueForKey:@"editSession"] valueForKey:@"phase"] integerValue] != 0) {
      [_input textViewDidChange:_textView];
    }
  }
  [_input textViewDidChangeSelection:_textView];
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

- (void)testReturnOnAnEmptyListItemMakesThatLineAParagraph
{
  [_input setValue:@"- a"];
  _textView.selectedRange = NSMakeRange(1, 0);

  [self type:@"\n"];
  XCTAssertFalse([_input textView:_textView shouldChangeTextInRange:NSMakeRange(2, 0) replacementText:@"\n"]);
  [self type:@"b"];

  XCTAssertEqualObjects(_textView.text, @"a\nb");
  XCTAssertEqualObjects([_input currentMarkdown], @"- a\n\nb");
}

- (void)testReturnOnAnEmptyQuoteLineMakesThatLineAParagraph
{
  [_input setValue:@"> a"];
  _textView.selectedRange = NSMakeRange(1, 0);

  [self type:@"\n"];
  XCTAssertFalse([_input textView:_textView shouldChangeTextInRange:NSMakeRange(2, 0) replacementText:@"\n"]);
  [self type:@"b"];

  XCTAssertEqualObjects(_textView.text, @"a\nb");
  XCTAssertEqualObjects([_input currentMarkdown], @"> a\n\nb");
}

@end
