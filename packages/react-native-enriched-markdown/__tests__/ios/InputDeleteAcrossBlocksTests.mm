#import <XCTest/XCTest.h>

@protocol ENRMDeleteAcrossBlocksInput
- (void)setValue:(NSString *)markdown;
- (NSString *)currentMarkdown;
- (BOOL)textView:(UITextView *)textView shouldChangeTextInRange:(NSRange)range replacementText:(NSString *)text;
- (void)textViewDidChange:(UITextView *)textView;
- (void)textViewDidChangeSelection:(UITextView *)textView;
@end

@interface ENRMInputDeleteAcrossBlocksTests : XCTestCase
@end

@implementation ENRMInputDeleteAcrossBlocksTests {
  UIView<ENRMDeleteAcrossBlocksInput> *_input;
  UITextView *_textView;
}

- (void)setUp
{
  [super setUp];
  _input = [[NSClassFromString(@"EnrichedMarkdownTextInput") alloc] initWithFrame:CGRectMake(0, 0, 320, 300)];
  _textView = [_input valueForKey:@"contentView"];
  _textView.frame = _input.bounds;
}

- (void)finishEdit
{
  NSInteger phase = [[[_input valueForKey:@"editSession"] valueForKey:@"phase"] integerValue];
  if (phase != 0) {
    [_input textViewDidChange:_textView];
  }
  [_input textViewDidChangeSelection:_textView];
}

- (NSString *)deleteFrom:(NSString *)from thenTypeIn:(NSString *)markdown
{
  [_input setValue:markdown];
  NSUInteger start = [_textView.text rangeOfString:from].location;
  NSRange range = NSMakeRange(start, _textView.text.length - start);
  _textView.selectedRange = range;
  [_input textViewDidChangeSelection:_textView];
  if ([_input textView:_textView shouldChangeTextInRange:range replacementText:@""]) {
    [_textView deleteBackward];
    [self finishEdit];
  }
  if ([_input textView:_textView shouldChangeTextInRange:_textView.selectedRange replacementText:@"x"]) {
    [_textView insertText:@"x"];
    [self finishEdit];
  }
  return [_input currentMarkdown];
}

- (void)testDeletingEverythingDoesNotKeepTheLastLinesHeading
{
  XCTAssertEqualObjects([self deleteFrom:@"a" thenTypeIn:@"a\n# h"], @"x");
}

- (void)testDeletingALineAndTheListItemBelowKeepsTheLineAParagraph
{
  XCTAssertEqualObjects([self deleteFrom:@"a" thenTypeIn:@"p\n\na\n- b"], @"p\n\nx");
}

- (void)testDeletingOnlyAHeadingsTextKeepsTheHeading
{
  XCTAssertEqualObjects([self deleteFrom:@"h" thenTypeIn:@"a\n# h"], @"a\n# x");
}

@end
