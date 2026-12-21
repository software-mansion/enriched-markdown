#import "../../ios/input/ENRMBlockRange.h"
#import "../../ios/input/ENRMBlockStore.h"
#import <XCTest/XCTest.h>

@protocol ENRMListReturnInput
- (void)setValue:(NSString *)markdown;
- (NSString *)currentMarkdown;
- (BOOL)textView:(UITextView *)textView shouldChangeTextInRange:(NSRange)range replacementText:(NSString *)text;
- (void)textViewDidChange:(UITextView *)textView;
- (void)textViewDidChangeSelection:(UITextView *)textView;
@end

@interface ENRMInputListReturnTests : XCTestCase
@end

@implementation ENRMInputListReturnTests {
  UIView<ENRMListReturnInput> *_input;
  UITextView *_textView;
}

- (void)setUp
{
  [super setUp];
  _input = [[NSClassFromString(@"EnrichedMarkdownTextInput") alloc] initWithFrame:CGRectMake(0, 0, 320, 300)];
  _textView = [_input valueForKey:@"contentView"];
  _textView.frame = _input.bounds;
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

- (NSArray<NSNumber *> *)listLevels
{
  NSMutableArray<NSNumber *> *levels = [NSMutableArray array];
  for (ENRMBlockRange *block in ((ENRMBlockStore *)[_input valueForKey:@"blockStore"]).allRanges) {
    [levels addObject:@(block.level)];
  }
  return levels;
}

- (void)testReturnAtTheEndOfAnItemKeepsItsNestedItemsNested
{
  [_input setValue:@"- a\n  - b\n    - c"];
  [self select:NSMakeRange(1, 0)];

  [self typeText:@"\n"];
  XCTAssertEqualObjects([self listLevels], (@[ @0, @0, @1, @2 ]));

  [self typeText:@"x"];
  XCTAssertEqualObjects([_input currentMarkdown], @"- a\n- x\n  - b\n    - c");
}

- (void)testReturnInTheMiddleOfAnItemKeepsItsNestedItemsNested
{
  [_input setValue:@"1. ab\n   1. c"];
  [self select:NSMakeRange(1, 0)];

  [self typeText:@"\n"];

  XCTAssertEqualObjects([self listLevels], (@[ @0, @0, @1 ]));
  XCTAssertEqualObjects([_input currentMarkdown], @"1. a\n2. b\n   1. c");
}

- (void)testReturnAtTheStartOfANestedItemKeepsTheItemsBelowItNested
{
  [_input setValue:@"- a\n  - b\n    - c"];
  [self select:NSMakeRange(2, 0)];

  [self typeText:@"\n"];
  [self select:NSMakeRange(2, 0)];
  [self typeText:@"x"];

  XCTAssertEqualObjects([self listLevels], (@[ @0, @1, @1, @2 ]));
  XCTAssertEqualObjects([_input currentMarkdown], @"- a\n  - x\n  - b\n    - c");
}

- (void)testReturnInATaskItemKeepsItsNestedItemsNested
{
  [_input setValue:@"- [ ] a\n  - [x] b"];
  [self select:NSMakeRange(1, 0)];

  [self typeText:@"\n"];
  [self typeText:@"x"];

  XCTAssertEqualObjects([self listLevels], (@[ @0, @0, @1 ]));
  XCTAssertEqualObjects([_input currentMarkdown], @"- [ ] a\n- [ ] x\n  - [x] b");
}

@end
