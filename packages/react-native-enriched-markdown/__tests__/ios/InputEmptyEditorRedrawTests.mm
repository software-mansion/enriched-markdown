#import "../../ios/input/ENRMInputBlockquoteDrawer.h"
#import "../../ios/input/ENRMInputLayoutManager.h"
#import <XCTest/XCTest.h>

@protocol ENRMEmptyEditorInput <NSObject>
- (void)setValue:(NSString *)markdown;
- (void)toggleBlockquote;
@end

@interface ENRMInputEmptyEditorRedrawTests : XCTestCase
@end

@implementation ENRMInputEmptyEditorRedrawTests {
  UIView<ENRMEmptyEditorInput> *_input;
  UITextView *_textView;
}

- (void)setUp
{
  [super setUp];
  _input = [[NSClassFromString(@"EnrichedMarkdownTextInput") alloc] initWithFrame:CGRectMake(0, 0, 320, 90)];
  _textView = [_input valueForKey:@"contentView"];
  _textView.frame = _input.bounds;
}

- (void)drawTheTextView
{
  [_textView layoutIfNeeded];
  [_textView.layer displayIfNeeded];
}

- (void)testAnEmptyQuotedEditorRedrawsWhenItsHeightChanges
{
  [_input toggleBlockquote];
  XCTAssertTrue(((ENRMInputLayoutManager *)[_input valueForKey:@"layoutManager"]).blockquoteDrawer.trailingQuote);
  [self drawTheTextView];
  XCTAssertFalse([_textView.layer needsDisplay]);

  _textView.frame = CGRectMake(0, 0, 320, 36);
  [_textView layoutIfNeeded];

  XCTAssertTrue([_textView.layer needsDisplay]);
}

- (void)testScrollingDoesNotRedrawTheTextView
{
  [_input setValue:@"a\n\nb\n\nc\n\nd\n\ne\n\nf\n\ng\n\nh"];
  [self drawTheTextView];
  XCTAssertGreaterThan(_textView.contentSize.height, _textView.bounds.size.height);

  _textView.contentOffset = CGPointMake(0, 30);
  [_textView layoutIfNeeded];

  XCTAssertFalse([_textView.layer needsDisplay]);
}

@end
