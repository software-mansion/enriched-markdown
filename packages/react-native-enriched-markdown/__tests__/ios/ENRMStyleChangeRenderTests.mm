#import "../../ios/EnrichedMarkdownText.h"
#import <XCTest/XCTest.h>
#include <react/renderer/components/EnrichedMarkdownTextSpec/Props.h>
#include <react/renderer/graphics/Color.h>

#include <memory>

using facebook::react::colorFromComponents;
using facebook::react::EnrichedMarkdownTextProps;
using facebook::react::SharedColor;

@interface ENRMStyleChangeRenderTests : XCTestCase
@end

@implementation ENRMStyleChangeRenderTests {
  EnrichedMarkdownText *_view;
  std::shared_ptr<const EnrichedMarkdownTextProps> _props;
}

- (void)setUp
{
  [super setUp];
  _view = [[EnrichedMarkdownText alloc] initWithFrame:CGRectMake(0, 0, 320, 480)];
  _props = std::make_shared<const EnrichedMarkdownTextProps>();
}

- (void)showParagraphColor:(SharedColor)color
{
  auto next = std::make_shared<EnrichedMarkdownTextProps>(*_props);
  next->markdown = "Hello";
  next->markdownStyle.paragraph.color = color;
  std::shared_ptr<const EnrichedMarkdownTextProps> applied = next;
  [_view updateProps:applied oldProps:_props];
  [_view finalizeUpdates:RNComponentViewUpdateMaskProps];
  _props = applied;
}

- (BOOL)showsTextInRed:(CGFloat)red
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:3];
  while (deadline.timeIntervalSinceNow > 0) {
    UITextView *textView = [_view valueForKey:@"_textView"];
    if (textView.textStorage.length > 0) {
      UIColor *color = [textView.textStorage attribute:NSForegroundColorAttributeName atIndex:0 effectiveRange:NULL];
      CGFloat r = 0, g = 0, b = 0, a = 0;
      if ([color getRed:&r green:&g blue:&b alpha:&a] && fabs(r - red) < 0.01 && fabs(g) < 0.01 && fabs(b) < 0.01 &&
          fabs(a - 1) < 0.01) {
        return YES;
      }
    }
    [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
  }
  return NO;
}

- (void)testEveryColorChangeIsShownIncludingAReturnToAnEarlierColor
{
  SharedColor black = colorFromComponents({0, 0, 0, 1});
  SharedColor red = colorFromComponents({1, 0, 0, 1});

  [self showParagraphColor:black];
  XCTAssertTrue([self showsTextInRed:0]);

  [self showParagraphColor:red];
  XCTAssertTrue([self showsTextInRed:1]);

  [self showParagraphColor:black];
  XCTAssertTrue([self showsTextInRed:0]);

  [self showParagraphColor:red];
  XCTAssertTrue([self showsTextInRed:1]);
}

@end
