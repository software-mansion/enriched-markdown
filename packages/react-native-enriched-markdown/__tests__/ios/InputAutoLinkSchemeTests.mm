#import "../../ios/input/ENRMInputFormatterStyle.h"
#import <XCTest/XCTest.h>

@protocol ENRMAutoLinkSchemeInput
- (NSString *)currentMarkdown;
- (BOOL)textView:(UITextView *)textView shouldChangeTextInRange:(NSRange)range replacementText:(NSString *)text;
- (void)textViewDidChange:(UITextView *)textView;
@end

@interface ENRMInputAutoLinkSchemeTests : XCTestCase
@end

@implementation ENRMInputAutoLinkSchemeTests {
  UIView<ENRMAutoLinkSchemeInput> *_input;
  UITextView *_textView;
}

- (void)setUp
{
  [super setUp];
  _input = [[NSClassFromString(@"EnrichedMarkdownTextInput") alloc] initWithFrame:CGRectMake(0, 0, 320, 300)];
  _textView = [_input valueForKey:@"contentView"];
  _textView.frame = _input.bounds;
  ENRMInputFormatterStyle *style = [_input valueForKey:@"formatterStyle"];
  style.linkColor = [UIColor blueColor];
}

- (NSString *)markdownAfterEntering:(NSString *)text
{
  if ([_input textView:_textView shouldChangeTextInRange:_textView.selectedRange replacementText:text]) {
    [_textView insertText:text];
    NSInteger phase = [[[_input valueForKey:@"editSession"] valueForKey:@"phase"] integerValue];
    if (phase != 0) {
      [_input textViewDidChange:_textView];
    }
  }
  return [_input currentMarkdown];
}

- (void)testACapitalizedSchemeIsNotPrefixedAgain
{
  XCTAssertEqualObjects([self markdownAfterEntering:@"Https://example.com"],
                        @"[Https://example.com](Https://example.com)");
}

- (void)testAUrlWithoutASchemeGetsOne
{
  XCTAssertEqualObjects([self markdownAfterEntering:@"example.com"], @"[example.com](https://example.com)");
}

@end
