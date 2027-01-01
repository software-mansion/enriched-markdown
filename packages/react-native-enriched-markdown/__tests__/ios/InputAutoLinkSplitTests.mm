#import "../../ios/input/ENRMInputFormatterStyle.h"
#import <XCTest/XCTest.h>

@protocol ENRMAutoLinkSplitInput
- (void)pasteMarkdown:(NSString *)markdown;
- (NSString *)currentMarkdown;
- (BOOL)textView:(UITextView *)textView shouldChangeTextInRange:(NSRange)range replacementText:(NSString *)text;
- (void)textViewDidChange:(UITextView *)textView;
- (void)textViewDidChangeSelection:(UITextView *)textView;
@end

@interface ENRMInputAutoLinkSplitTests : XCTestCase
@end

@implementation ENRMInputAutoLinkSplitTests {
  UIView<ENRMAutoLinkSplitInput> *_input;
  UITextView *_textView;
}

- (void)setUp
{
  [super setUp];
  _input = [[NSClassFromString(@"EnrichedMarkdownTextInput") alloc] initWithFrame:CGRectMake(0, 0, 320, 300)];
  _textView = [_input valueForKey:@"contentView"];
  _textView.frame = _input.bounds;
  ENRMInputFormatterStyle *style = [_input valueForKey:@"formatterStyle"];
  style.baseFont = [UIFont systemFontOfSize:16];
  style.baseTextColor = [UIColor blackColor];
  style.linkColor = [UIColor blueColor];
  style.linkUnderline = YES;
}

- (void)select:(NSRange)range
{
  _textView.selectedRange = range;
  [_input textViewDidChangeSelection:_textView];
}

- (void)typeText:(NSString *)text
{
  if ([_input textView:_textView shouldChangeTextInRange:_textView.selectedRange replacementText:text]) {
    [_textView insertText:text];
    NSInteger phase = [[[_input valueForKey:@"editSession"] valueForKey:@"phase"] integerValue];
    if (phase != 0) {
      [_input textViewDidChange:_textView];
    }
    [_input textViewDidChangeSelection:_textView];
  }
}

- (NSString *)textStyledAsLink
{
  NSMutableString *styled = [NSMutableString string];
  NSTextStorage *storage = _textView.textStorage;
  for (NSUInteger i = 0; i < storage.length; i++) {
    NSDictionary *attributes = [storage attributesAtIndex:i effectiveRange:NULL];
    if ([attributes[NSForegroundColorAttributeName] isEqual:[UIColor blueColor]] ||
        attributes[NSUnderlineStyleAttributeName] != nil) {
      [styled appendString:[storage.string substringWithRange:NSMakeRange(i, 1)]];
    }
  }
  return styled;
}

- (void)testWhitespaceTypedIntoALinkRemovesIt
{
  [self typeText:@"hello.how"];
  XCTAssertEqualObjects([self textStyledAsLink], @"hello.how");

  [self select:NSMakeRange(6, 0)];
  [self typeText:@" "];

  XCTAssertEqualObjects([_input currentMarkdown], @"hello. how");
  XCTAssertEqualObjects([self textStyledAsLink], @"");
}

- (void)testWhitespaceReplacingPartOfALinkRemovesIt
{
  [self typeText:@"hello.how"];

  [self select:NSMakeRange(5, 1)];
  [self typeText:@" "];

  XCTAssertEqualObjects([_input currentMarkdown], @"hello how");
  XCTAssertEqualObjects([self textStyledAsLink], @"");
}

- (void)testWhitespacePastedIntoALinkRemovesIt
{
  [self typeText:@"hello.how"];

  [self select:NSMakeRange(6, 0)];
  [_input pasteMarkdown:@"x y"];

  XCTAssertEqualObjects([_input currentMarkdown], @"hello.x yhow");
  XCTAssertEqualObjects([self textStyledAsLink], @"");
}

- (void)testAHalfThatIsStillAUrlStaysLinked
{
  [self typeText:@"example.com/path"];

  [self select:NSMakeRange(11, 0)];
  [self typeText:@" "];

  XCTAssertEqualObjects([_input currentMarkdown], @"[example.com](https://example.com) /path");
  XCTAssertEqualObjects([self textStyledAsLink], @"example.com");
}

- (void)testAUrlPastedInsideACodeBlockIsNotDetected
{
  NSMutableArray<NSString *> *detected = [NSMutableArray array];
  [[_input valueForKey:@"autoLinkDetector"]
      setValue:^(NSString *text, NSString *url, NSRange range) { [detected addObject:text]; }
        forKey:@"onLinkDetected"];

  [_input pasteMarkdown:@"```\nexample.com\n```"];

  XCTAssertEqualObjects(detected, @[]);
  XCTAssertEqualObjects([_input currentMarkdown], @"```\nexample.com\n```");
}

@end
