#import "../../ios/input/ENRMBlockRange.h"
#import "../../ios/input/ENRMBlockStore.h"
#import "../../ios/input/ENRMInputBlockType.h"
#import "../../ios/input/ENRMInputFormatterStyle.h"
#import "../../ios/input/ENRMInputLayoutManager.h"
#import "../../ios/input/ENRMInputListMarkerDrawer.h"
#import "../../ios/input/ENRMInputStyleStateBuilder.h"
#import "../../ios/input/ENRMMarkdownShortcutMatcher.h"
#import <XCTest/XCTest.h>

@protocol ENRMTaskListTestInput <ENRMInputStyleStateDataSource>
- (void)setValue:(NSString *)markdown;
- (NSString *)currentMarkdown;
- (void)toggleTaskList;
- (void)toggleTaskListItemChecked;
- (void)toggleHeading:(NSInteger)level;
- (void)indentList;
- (void)outdentList;
- (void)pasteMarkdown:(NSString *)markdown;
- (void)insertText:(NSString *)text;
- (NSString *)plainTextForSelectedRange;
- (NSString *)markdownForSelectedRange;
- (BOOL)toggleTaskItemCheckboxAtPoint:(CGPoint)point;
- (void)handleCheckboxTap:(UITapGestureRecognizer *)recognizer;
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldReceiveTouch:(UITouch *)touch;
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer
    shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer;
- (BOOL)textView:(UITextView *)textView shouldChangeTextInRange:(NSRange)range replacementText:(NSString *)text;
- (void)textViewDidChange:(UITextView *)textView;
- (void)textViewDidChangeSelection:(UITextView *)textView;
@end

@interface ENRMTaskListTestTap : UITapGestureRecognizer
@property (nonatomic, assign) CGPoint fixedLocation;
@end

@implementation ENRMTaskListTestTap

- (CGPoint)locationInView:(UIView *)view
{
  return self.fixedLocation;
}

@end

@interface ENRMTaskListTestTouch : UITouch
@property (nonatomic, assign) CGPoint fixedLocation;
@end

@implementation ENRMTaskListTestTouch

- (CGPoint)locationInView:(UIView *)view
{
  return self.fixedLocation;
}

@end

@interface ENRMInputTaskListUnitTests : XCTestCase
@end

@implementation ENRMInputTaskListUnitTests

- (BOOL)matchTask:(NSString *)prefix
    allowingListMarker:(BOOL)allowingListMarker
                config:(ENRMMarkdownShortcutsConfig)config
               checked:(BOOL *)checked
{
  return [ENRMMarkdownShortcutMatcher matchTaskPrefix:prefix
                                   allowingListMarker:allowingListMarker
                                               config:config
                                           outChecked:checked];
}

- (void)testTheTaskShortcutMatchesEveryMarkAndOnlyThem
{
  ENRMMarkdownShortcutsConfig on = {};
  on.taskList = YES;
  XCTAssertTrue(ENRMMarkdownShortcutsEnabled(on));
  BOOL checked = YES;

  XCTAssertTrue([self matchTask:@"[ ]" allowingListMarker:NO config:on checked:&checked]);
  XCTAssertFalse(checked);
  checked = YES;
  XCTAssertTrue([self matchTask:@"[]" allowingListMarker:NO config:on checked:&checked]);
  XCTAssertFalse(checked);
  XCTAssertTrue([self matchTask:@"[x]" allowingListMarker:NO config:on checked:&checked]);
  XCTAssertTrue(checked);
  checked = NO;
  XCTAssertTrue([self matchTask:@"[X]" allowingListMarker:NO config:on checked:&checked]);
  XCTAssertTrue(checked);

  for (NSString *marker in @[ @"- ", @"* ", @"+ " ]) {
    XCTAssertTrue([self matchTask:[marker stringByAppendingString:@"[x]"]
                      allowingListMarker:YES
                                  config:on
                                 checked:&checked],
                  @"%@", marker);
    XCTAssertFalse([self matchTask:[marker stringByAppendingString:@"[x]"]
                       allowingListMarker:NO
                                   config:on
                                  checked:&checked],
                   @"%@", marker);
  }

  for (NSString *other in @[ @"[ x]", @"[y]", @"[  ]", @"x[ ]", @"1. [ ]", @"-[ ]", @"- ", @"[", @"" ]) {
    XCTAssertFalse([self matchTask:other allowingListMarker:YES config:on checked:&checked], @"%@", other);
  }

  ENRMMarkdownShortcutsConfig off = {YES, YES, YES, YES, YES, NO};
  XCTAssertFalse([self matchTask:@"[ ]" allowingListMarker:YES config:off checked:&checked]);
  XCTAssertFalse([self matchTask:@"- [ ]" allowingListMarker:YES config:off checked:&checked]);
}

- (void)testTheStyleStartsEmptyAndDerivesTheCheckboxSizeFromTheBaseFont
{
  ENRMInputFormatterStyle *style = [[ENRMInputFormatterStyle alloc] init];
  XCTAssertNil(style.taskListCheckedColor);
  XCTAssertNil(style.taskListBorderColor);
  XCTAssertNil(style.taskListCheckmarkColor);
  XCTAssertNil(style.taskListCheckedTextColor);
  XCTAssertEqual(style.taskListCheckboxSize, 0);
  XCTAssertEqual(style.taskListCheckboxBorderRadius, 0);
  XCTAssertFalse(style.taskListCheckedStrikethrough);

  style.baseFont = [UIFont systemFontOfSize:16];
  XCTAssertEqual(style.effectiveTaskListCheckboxSize, 14);
  style.baseFont = [UIFont systemFontOfSize:17];
  XCTAssertEqual(style.effectiveTaskListCheckboxSize, 15);
  style.baseFont = [UIFont systemFontOfSize:25];
  XCTAssertEqual(style.effectiveTaskListCheckboxSize, 23);

  style.taskListCheckboxSize = 20;
  XCTAssertEqual(style.effectiveTaskListCheckboxSize, 20);
}

- (void)testACopyOfTheStyleKeepsTheTaskListSettings
{
  ENRMInputFormatterStyle *style = [[ENRMInputFormatterStyle alloc] init];
  style.taskListCheckedColor = [UIColor greenColor];
  style.taskListBorderColor = [UIColor redColor];
  style.taskListCheckmarkColor = [UIColor blueColor];
  style.taskListCheckboxSize = 12;
  style.taskListCheckboxBorderRadius = 2;
  style.taskListCheckedTextColor = [UIColor grayColor];
  style.taskListCheckedStrikethrough = YES;

  ENRMInputFormatterStyle *copy = [style copy];

  XCTAssertEqualObjects(copy.taskListCheckedColor, [UIColor greenColor]);
  XCTAssertEqualObjects(copy.taskListBorderColor, [UIColor redColor]);
  XCTAssertEqualObjects(copy.taskListCheckmarkColor, [UIColor blueColor]);
  XCTAssertEqual(copy.taskListCheckboxSize, 12);
  XCTAssertEqual(copy.taskListCheckboxBorderRadius, 2);
  XCTAssertEqualObjects(copy.taskListCheckedTextColor, [UIColor grayColor]);
  XCTAssertTrue(copy.taskListCheckedStrikethrough);
}

@end

@interface ENRMInputTaskListTests : XCTestCase
@end

@implementation ENRMInputTaskListTests {
  UIView<ENRMTaskListTestInput> *_input;
  UITextView *_textView;
  ENRMBlockStore *_blockStore;
  ENRMInputLayoutManager *_layoutManager;
  ENRMInputFormatterStyle *_style;
}

- (void)setUp
{
  [super setUp];
  _input = [[NSClassFromString(@"EnrichedMarkdownTextInput") alloc] initWithFrame:CGRectMake(0, 0, 320, 300)];
  _textView = [_input valueForKey:@"contentView"];
  _textView.frame = _input.bounds;
  _textView.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
  _textView.backgroundColor = [UIColor whiteColor];
  _blockStore = [_input valueForKey:@"blockStore"];
  _layoutManager = [_input valueForKey:@"layoutManager"];
  _style = [_input valueForKey:@"formatterStyle"];
  _style.baseFont = [UIFont systemFontOfSize:16];
  _style.baseTextColor = [UIColor blackColor];
  _style.linkColor = [UIColor orangeColor];
  _style.taskListCheckedColor = [UIColor greenColor];
  _style.taskListBorderColor = [UIColor redColor];
  _style.taskListCheckmarkColor = [UIColor blueColor];
  _style.taskListCheckboxBorderRadius = 3;
}

#pragma mark - Helpers

- (void)useShortcuts:(ENRMMarkdownShortcutsConfig)config
{
  [_input setValue:[NSValue valueWithBytes:&config objCType:@encode(ENRMMarkdownShortcutsConfig)]
            forKey:@"markdownShortcutsConfig"];
}

- (void)select:(NSRange)range
{
  _textView.selectedRange = range;
  [_input textViewDidChangeSelection:_textView];
}

- (void)finishEdit
{
  NSInteger phase = [[[_input valueForKey:@"editSession"] valueForKey:@"phase"] integerValue];
  if (phase != 0) {
    [_input textViewDidChange:_textView];
  }
  [_input textViewDidChangeSelection:_textView];
}

- (void)typeText:(NSString *)text
{
  if ([_input textView:_textView shouldChangeTextInRange:_textView.selectedRange replacementText:text]) {
    [_textView insertText:text];
    [self finishEdit];
  }
}

- (void)typeKeys:(NSString *)keys
{
  for (NSUInteger i = 0; i < keys.length; i++) {
    [self typeText:[keys substringWithRange:NSMakeRange(i, 1)]];
  }
}

- (void)pressBackspace
{
  NSRange selection = _textView.selectedRange;
  if (selection.length == 0 && selection.location == 0) {
    [_textView deleteBackward];
    [self finishEdit];
    return;
  }
  NSRange deleted = selection.length > 0 ? selection : NSMakeRange(selection.location - 1, 1);
  if ([_input textView:_textView shouldChangeTextInRange:deleted replacementText:@""]) {
    [_textView deleteBackward];
    [self finishEdit];
  }
}

- (ENRMInputStyleSnapshot)state
{
  return [ENRMInputStyleStateBuilder snapshotAtCurrentCursor:_input];
}

- (id)attribute:(NSAttributedStringKey)name atIndex:(NSUInteger)index
{
  return [_textView.textStorage attribute:name atIndex:index effectiveRange:NULL];
}

- (CGRect)lineRectAtIndex:(NSUInteger)index
{
  [_layoutManager ensureLayoutForTextContainer:_textView.textContainer];
  if (index >= _textView.textStorage.length) {
    return _layoutManager.extraLineFragmentRect;
  }
  return [_layoutManager lineFragmentRectForGlyphAtIndex:[_layoutManager glyphIndexForCharacterAtIndex:index]
                                          effectiveRange:NULL];
}

- (CGPoint)pointAtX:(CGFloat)x onLineAtIndex:(NSUInteger)index
{
  return CGPointMake(x, CGRectGetMidY([self lineRectAtIndex:index]));
}

- (BOOL)tapAt:(CGPoint)pointInTextView
{
  UIView *hitView = [_input hitTest:[_input convertPoint:pointInTextView fromView:_textView] withEvent:nil];
  XCTAssertTrue([hitView isDescendantOfView:_textView]);
  ENRMTaskListTestTouch *touch = [[ENRMTaskListTestTouch alloc] init];
  touch.fixedLocation = pointInTextView;
  if (![_input gestureRecognizer:[self checkboxTapRecognizer] shouldReceiveTouch:touch]) {
    return NO;
  }
  ENRMTaskListTestTap *tap = [[ENRMTaskListTestTap alloc] initWithTarget:nil action:nil];
  tap.fixedLocation = pointInTextView;
  [_input handleCheckboxTap:tap];
  return YES;
}

- (UIGestureRecognizer *)checkboxTapRecognizer
{
  NSPredicate *ownedByInput = [NSPredicate predicateWithBlock:^BOOL(UIGestureRecognizer *recognizer, id bindings) {
    return recognizer.delegate == (id)self->_input;
  }];
  return [_textView.gestureRecognizers filteredArrayUsingPredicate:ownedByInput].firstObject;
}

- (NSString *)lineKinds
{
  NSMutableArray<NSString *> *kinds = [NSMutableArray array];
  NSUInteger lineStart = 0;
  for (NSString *line in [_textView.text componentsSeparatedByString:@"\n"]) {
    ENRMBlockRange *block = [_blockStore blockStartingAtLocation:lineStart];
    NSString *kind = @"p";
    if (block.type == ENRMInputBlockTypeTaskListItem) {
      kind = [NSString stringWithFormat:@"%@%ld", block.checked ? @"x" : @"t", (long)block.level];
    } else if (block.type == ENRMInputBlockTypeUnorderedListItem) {
      kind = [NSString stringWithFormat:@"b%ld", (long)block.level];
    } else if (block.type == ENRMInputBlockTypeOrderedListItem) {
      kind = [NSString stringWithFormat:@"o%ld", (long)block.level];
    } else if (ENRMHeadingLevelForBlockType(block.type) > 0) {
      kind = [NSString stringWithFormat:@"h%ld", (long)ENRMHeadingLevelForBlockType(block.type)];
    } else if (block.type == ENRMInputBlockTypeBlockquote) {
      kind = @"q";
    } else if (block.type == ENRMInputBlockTypeCodeBlock) {
      kind = @"c";
    }
    [kinds addObject:kind];
    lineStart += line.length + 1;
  }
  return [kinds componentsJoinedByString:@" "];
}

- (CGRect)drawnBoundsOfColor:(UIColor *)color
{
  return [self drawnBoundsOfColor:color inRect:CGRectInfinite];
}

- (CGRect)drawnBoundsOfColor:(UIColor *)color inRect:(CGRect)area
{
  [_textView layoutIfNeeded];
  UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
  format.scale = 4;
  format.opaque = YES;
  UITextView *textView = _textView;
  UIImage *image = [[[UIGraphicsImageRenderer alloc] initWithSize:textView.bounds.size format:format]
      imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [[UIColor whiteColor] setFill];
        UIRectFill(textView.bounds);
        [textView.layer renderInContext:context.CGContext];
      }];

  size_t width = CGImageGetWidth(image.CGImage);
  size_t height = CGImageGetHeight(image.CGImage);
  NSMutableData *pixels = [NSMutableData dataWithLength:width * height * 4];
  CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
  CGContextRef bitmap = CGBitmapContextCreate(pixels.mutableBytes, width, height, 8, width * 4, colorSpace,
                                              (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
  CGContextDrawImage(bitmap, CGRectMake(0, 0, width, height), image.CGImage);
  CGContextRelease(bitmap);
  CGColorSpaceRelease(colorSpace);

  CGFloat red = 0, green = 0, blue = 0;
  [color getRed:&red green:&green blue:&blue alpha:NULL];
  const uint8_t *bytes = (const uint8_t *)pixels.bytes;
  NSInteger minX = NSIntegerMax, minY = NSIntegerMax, maxX = -1, maxY = -1;
  for (size_t row = 0; row < height; row++) {
    for (size_t column = 0; column < width; column++) {
      if (!CGRectContainsPoint(area, CGPointMake((column + 0.5) / format.scale, (row + 0.5) / format.scale))) {
        continue;
      }
      const uint8_t *pixel = bytes + (row * width + column) * 4;
      BOOL matches = abs(pixel[0] - (int)(red * 255)) < 40 && abs(pixel[1] - (int)(green * 255)) < 40 &&
                     abs(pixel[2] - (int)(blue * 255)) < 40;
      if (matches) {
        minX = MIN(minX, (NSInteger)column);
        maxX = MAX(maxX, (NSInteger)column);
        minY = MIN(minY, (NSInteger)row);
        maxY = MAX(maxY, (NSInteger)row);
      }
    }
  }
  if (maxX < 0) {
    return CGRectNull;
  }
  CGFloat scale = format.scale;
  return CGRectMake(minX / scale, minY / scale, (maxX + 1 - minX) / scale, (maxY + 1 - minY) / scale);
}

#pragma mark - Model

- (void)testCheckedItemsAndNestingSurviveARoundTrip
{
  NSString *markdown = @"- [ ] a\n- [x] b\n  - [x] c\n  - [ ] d\n    - e\n- [ ] ";
  [_input setValue:markdown];

  XCTAssertEqualObjects(_textView.text, @"a\nb\nc\nd\ne\n");
  NSArray<ENRMBlockRange *> *blocks = _blockStore.allRanges;
  XCTAssertEqual(blocks.count, 6u);
  NSArray<NSNumber *> *levels = @[ @0, @0, @1, @1, @2, @0 ];
  NSArray<NSNumber *> *checked = @[ @NO, @YES, @YES, @NO, @NO, @NO ];
  for (NSUInteger i = 0; i < MIN(blocks.count, levels.count); i++) {
    ENRMInputBlockType expectedType = i == 4 ? ENRMInputBlockTypeUnorderedListItem : ENRMInputBlockTypeTaskListItem;
    XCTAssertEqual(blocks[i].type, expectedType, @"line %lu", (unsigned long)i);
    XCTAssertEqual(blocks[i].level, levels[i].integerValue, @"line %lu", (unsigned long)i);
    XCTAssertEqual(blocks[i].checked, checked[i].boolValue, @"line %lu", (unsigned long)i);
  }
  XCTAssertEqualObjects([_input currentMarkdown], markdown);
}

- (void)testEveryTaskMarkerLoadsAsATaskItemAndSavesWithADash
{
  [_input setValue:@"1. [ ] a\n2. [X] b"];
  XCTAssertEqualObjects([_input currentMarkdown], @"- [ ] a\n- [x] b");

  [_input setValue:@"* [x] a\n+ [ ] b"];
  XCTAssertEqualObjects(_textView.text, @"a\nb");
  XCTAssertEqualObjects([_input currentMarkdown], @"- [x] a\n- [ ] b");
}

- (void)testPastedAndInsertedTaskItemsKeepTheirCheckedState
{
  [_input pasteMarkdown:@"- [x] a\n- [ ] b"];
  XCTAssertEqualObjects([_input currentMarkdown], @"- [x] a\n- [ ] b");

  [_input setValue:@"x"];
  [self select:NSMakeRange(1, 0)];
  [self typeText:@"\n"];
  [_input insertText:@"- [X] c"];
  XCTAssertEqualObjects([self lineKinds], @"p x0");
  XCTAssertEqualObjects([_input currentMarkdown], @"x\n- [x] c");
}

- (void)testPlainTextHasNoCheckbox
{
  [_input setValue:@"- [x] a\n- [ ] b"];

  XCTAssertEqualObjects(_textView.text, @"a\nb");
  [self select:NSMakeRange(0, 3)];
  XCTAssertEqualObjects([_input plainTextForSelectedRange], @"a\nb");
}

- (void)testCopiedMarkdownKeepsTheCheckedState
{
  [_input setValue:@"- [ ] a\n- [x] bc"];

  [self select:NSMakeRange(2, 1)];
  XCTAssertEqualObjects([_input markdownForSelectedRange], @"- [x] b");
  [self select:NSMakeRange(0, 4)];
  XCTAssertEqualObjects([_input markdownForSelectedRange], @"- [ ] a\n- [x] bc");
}

#pragma mark - Toggle

- (void)testToggleMakesEveryKindOfLineAnUncheckedItemAndListsKeepTheirDepth
{
  [_input setValue:@"a\n# b\n> c\n- d\n  1. e\n```\nf\n```"];
  XCTAssertEqualObjects(_textView.text, @"a\nb\nc\nd\ne\nf");
  XCTAssertEqualObjects([self lineKinds], @"p h1 q b0 o1 c");
  [self select:NSMakeRange(0, _textView.text.length)];

  [_input toggleTaskList];

  XCTAssertEqualObjects([self lineKinds], @"t0 t0 t0 t0 t1 t0");
  XCTAssertEqualObjects([_input currentMarkdown], @"- [ ] a\n- [ ] b\n- [ ] c\n- [ ] d\n  - [ ] e\n- [ ] f");
  ENRMInputStyleSnapshot state = [self state];
  XCTAssertTrue(state.taskList);
  XCTAssertFalse(state.unorderedList);
  XCTAssertFalse(state.taskListChecked);
}

- (void)testToggleFromATaskItemTurnsEveryTouchedLineIntoAParagraph
{
  [_input setValue:@"- [x] a\n  - [ ] b\n- [x] c\n- [ ] d"];
  XCTAssertEqualObjects([self lineKinds], @"x0 t1 x0 t0");
  [self select:NSMakeRange(0, 5)];

  [_input toggleTaskList];

  XCTAssertEqualObjects([self lineKinds], @"p p p t0");
  XCTAssertFalse([self state].taskList);
}

- (void)testToggleOnLeavesTouchedTaskItemsAsTheyAre
{
  [_input setValue:@"a\n- [x] b\n  - [ ] c"];
  [self select:NSMakeRange(0, _textView.text.length)];

  [_input toggleTaskList];

  XCTAssertEqualObjects([_input currentMarkdown], @"- [ ] a\n- [x] b\n  - [ ] c");
}

- (void)testToggleInAnEmptyInputMakesAnEmptyItem
{
  [_input toggleTaskList];

  XCTAssertTrue([self state].taskList);
  [self typeText:@"a"];
  XCTAssertEqualObjects([_input currentMarkdown], @"- [ ] a");
}

#pragma mark - Checked toggle

- (void)testToggleCheckedFlipsTheItemAtTheCaret
{
  [_input setValue:@"- [ ] a\n- [ ] b"];
  [self select:NSMakeRange(3, 0)];

  [_input toggleTaskListItemChecked];
  XCTAssertEqualObjects([_input currentMarkdown], @"- [ ] a\n- [x] b");
  XCTAssertTrue([self state].taskListChecked);

  [_input toggleTaskListItemChecked];
  XCTAssertEqualObjects([_input currentMarkdown], @"- [ ] a\n- [ ] b");
  XCTAssertFalse([self state].taskListChecked);
}

- (void)testToggleCheckedFollowsTheFirstTouchedItemAndSkipsOtherLines
{
  [_input setValue:@"x\n- [ ] a\n- [x] b\n- y\n- [ ] c"];
  XCTAssertEqualObjects(_textView.text, @"x\na\nb\ny\nc");
  XCTAssertEqualObjects([self lineKinds], @"p t0 x0 b0 t0");
  [self select:NSMakeRange(0, _textView.text.length)];

  [_input toggleTaskListItemChecked];
  XCTAssertEqualObjects([self lineKinds], @"p x0 x0 b0 x0");

  [_input toggleTaskListItemChecked];
  XCTAssertEqualObjects([self lineKinds], @"p t0 t0 b0 t0");

  [self select:NSMakeRange(4, 3)];
  [_input toggleTaskListItemChecked];
  XCTAssertEqualObjects([self lineKinds], @"p t0 x0 b0 t0");

  [self select:NSMakeRange(2, 3)];
  [_input toggleTaskListItemChecked];
  XCTAssertEqualObjects([self lineKinds], @"p x0 x0 b0 t0");

  [self select:NSMakeRange(6, 3)];
  [_input toggleTaskListItemChecked];
  XCTAssertEqualObjects([self lineKinds], @"p x0 x0 b0 x0");
  XCTAssertEqualObjects([_input currentMarkdown], @"x\n- [x] a\n- [x] b\n- y\n- [x] c");
}

- (void)testToggleCheckedWithoutATaskItemDoesNothing
{
  [_input setValue:@"x\n\n- y"];
  [self select:NSMakeRange(0, _textView.text.length)];

  [_input toggleTaskListItemChecked];

  XCTAssertEqualObjects([_input currentMarkdown], @"x\n\n- y");
}

- (void)testToggleCheckedReachesTheEmptyLastItem
{
  [_input setValue:@"- [ ] a"];
  [self select:NSMakeRange(1, 0)];
  [self typeText:@"\n"];
  [self select:NSMakeRange(0, 2)];

  [_input toggleTaskListItemChecked];

  XCTAssertEqualObjects([_input currentMarkdown], @"- [x] a\n- [x] ");
}

#pragma mark - Return

- (void)testReturnAtTheEndAddsAnUncheckedItemAtTheSameDepth
{
  [_input setValue:@"- [ ] a\n  - [x] b"];
  [self select:NSMakeRange(3, 0)];

  [self typeText:@"\n"];
  XCTAssertTrue([self state].taskList);
  XCTAssertFalse([self state].taskListChecked);
  XCTAssertEqual([self state].listDepth, 1);
  [self typeText:@"c"];

  XCTAssertEqualObjects([_input currentMarkdown], @"- [ ] a\n  - [x] b\n  - [ ] c");
}

- (void)testReturnInTheMiddleKeepsTheStateOnTheFirstPart
{
  [_input setValue:@"- [x] ab"];
  [self select:NSMakeRange(1, 0)];

  [self typeText:@"\n"];

  XCTAssertEqualObjects([_input currentMarkdown], @"- [x] a\n- [ ] b");
}

- (void)testReturnAtTheStartInsertsAnUncheckedItemAboveAndKeepsTheText
{
  [_input setValue:@"- [x] ab"];
  [self select:NSMakeRange(0, 0)];

  [self typeText:@"\n"];

  XCTAssertEqualObjects(_textView.text, @"\nab");
  XCTAssertEqualObjects([_input currentMarkdown], @"- [ ] \n- [x] ab");
  XCTAssertTrue([self state].taskListChecked);
}

- (void)testReturnOverASelectionKeepsTheStateOfTheNextItem
{
  [_input setValue:@"- [ ] ab\n- [x] c"];
  [self select:NSMakeRange(1, 2)];

  [self typeText:@"\n"];

  XCTAssertEqualObjects(_textView.text, @"a\nc");
  XCTAssertEqualObjects([_input currentMarkdown], @"- [ ] a\n- [x] c");
}

- (void)testReturnOnAnEmptyItemEndsTheList
{
  [_input setValue:@"- [x] a"];
  [self select:NSMakeRange(1, 0)];
  [self typeText:@"\n"];

  [self typeText:@"\n"];

  XCTAssertFalse([self state].taskList);
  [self typeText:@"p"];
  XCTAssertEqualObjects([self lineKinds], @"x0 p");
}

#pragma mark - Backspace, depth and merges

- (void)testBackspaceAtTheStartOutdentsAndThenLeavesTheList
{
  [_input setValue:@"- [ ] a\n  - [x] b"];
  [self select:NSMakeRange(2, 0)];

  [self pressBackspace];
  XCTAssertEqualObjects([_input currentMarkdown], @"- [ ] a\n- [x] b");

  [self pressBackspace];
  XCTAssertEqualObjects([self lineKinds], @"t0 p");
}

- (void)testIndentOutdentAndTabKeepTheCheckedState
{
  [_input setValue:@"- [ ] a\n- [x] b"];
  [self select:NSMakeRange(3, 0)];

  [_input indentList];
  XCTAssertEqualObjects([_input currentMarkdown], @"- [ ] a\n  - [x] b");
  [_input outdentList];
  XCTAssertEqualObjects([_input currentMarkdown], @"- [ ] a\n- [x] b");
  [self typeText:@"\t"];
  XCTAssertEqualObjects([_input currentMarkdown], @"- [ ] a\n  - [x] b");
}

- (void)testALineMergedIntoACheckedItemKeepsItChecked
{
  [_input setValue:@"- [x] a\n- [ ] b"];
  [self select:NSMakeRange(2, 0)];
  [self pressBackspace];
  XCTAssertEqualObjects([self lineKinds], @"x0 p");

  [self pressBackspace];

  XCTAssertEqualObjects(_textView.text, @"ab");
  XCTAssertEqualObjects([_input currentMarkdown], @"- [x] ab");
}

- (void)testDeletingTheTextOfACheckedItemKeepsTheEmptyItemChecked
{
  [_input setValue:@"- [x] a\n- [ ] b"];
  [self select:NSMakeRange(1, 0)];

  [self pressBackspace];

  XCTAssertEqualObjects(_textView.text, @"\nb");
  XCTAssertEqualObjects([_input currentMarkdown], @"- [x] \n- [ ] b");

  [_input setValue:@"- [x] a"];
  [self select:NSMakeRange(1, 0)];
  [self pressBackspace];
  XCTAssertEqualObjects([_input currentMarkdown], @"- [x] ");
  [self typeText:@"c"];
  XCTAssertEqualObjects([_input currentMarkdown], @"- [x] c");
}

#pragma mark - Shortcut

- (void)testEveryTaskMarkTypedOnAParagraphMakesATaskItem
{
  ENRMMarkdownShortcutsConfig shortcuts = {};
  shortcuts.taskList = YES;
  [self useShortcuts:shortcuts];
  NSDictionary<NSString *, NSString *> *expected = @{
    @"[ ] " : @"- [ ] t",
    @"[] " : @"- [ ] t",
    @"[x] " : @"- [x] t",
    @"[X] " : @"- [x] t",
    @"- [ ] " : @"- [ ] t",
    @"* [x] " : @"- [x] t",
    @"+ [] " : @"- [ ] t",
  };
  for (NSString *keys in expected) {
    [_input setValue:@""];
    [self typeKeys:keys];
    XCTAssertEqualObjects(_textView.text, @"", @"%@", keys);
    [self typeText:@"t"];
    XCTAssertEqualObjects([_input currentMarkdown], expected[keys], @"%@", keys);
  }
}

- (void)testATaskMarkTypedOnAListItemKeepsItsDepth
{
  ENRMMarkdownShortcutsConfig shortcuts = {};
  shortcuts.taskList = YES;
  [self useShortcuts:shortcuts];
  [_input setValue:@"- a\n  - b"];
  [self select:NSMakeRange(3, 0)];
  [self typeText:@"\n"];

  [self typeKeys:@"[x] "];

  XCTAssertEqualObjects([_input currentMarkdown], @"- a\n  - b\n  - [x] ");

  [_input setValue:@"1. a"];
  [self select:NSMakeRange(1, 0)];
  [self typeText:@"\n"];
  [self typeKeys:@"[ ] "];
  XCTAssertTrue([self state].taskList);
  XCTAssertFalse([self state].orderedList);
}

- (void)testADashTypedFirstMakesABulletAndThenATaskItem
{
  ENRMMarkdownShortcutsConfig shortcuts = {};
  shortcuts.unorderedList = YES;
  shortcuts.taskList = YES;
  [self useShortcuts:shortcuts];

  [self typeKeys:@"- "];
  XCTAssertTrue([self state].unorderedList);
  [self typeKeys:@"[ ] t"];

  XCTAssertEqualObjects([_input currentMarkdown], @"- [ ] t");
}

- (void)testTaskMarksStayTextWhenTheShortcutIsOffOrTheLineIsNotAList
{
  ENRMMarkdownShortcutsConfig shortcuts = {YES, YES, YES, YES, YES, NO};
  [self useShortcuts:shortcuts];
  [self typeKeys:@"[ ] "];
  XCTAssertEqualObjects(_textView.text, @"[ ] ");
  XCTAssertFalse([self state].taskList);

  shortcuts.taskList = YES;
  [self useShortcuts:shortcuts];
  [_input setValue:@"# h"];
  [self select:NSMakeRange(0, 0)];
  [self typeKeys:@"[x] "];
  XCTAssertEqualObjects(_textView.text, @"[x] h");
  XCTAssertFalse([self state].taskList);

  [_input setValue:@"- [ ] a"];
  [self select:NSMakeRange(0, 0)];
  [self typeKeys:@"[x] "];
  XCTAssertEqualObjects(_textView.text, @"[x] a");
  XCTAssertFalse([self state].taskListChecked);

  [_input setValue:@"- a"];
  [self select:NSMakeRange(0, 0)];
  [self typeKeys:@"- [ ] "];
  XCTAssertEqualObjects(_textView.text, @"- [ ] a");
  XCTAssertFalse([self state].taskList);
}

#pragma mark - Checkbox tap

- (void)testATapOnTheCheckboxTogglesItWithoutMovingTheCaret
{
  [_input setValue:@"- [ ] a\n- [x] b"];
  [self select:NSMakeRange(3, 0)];

  XCTAssertTrue([self tapAt:[self pointAtX:8 onLineAtIndex:0]]);
  XCTAssertEqualObjects([_input currentMarkdown], @"- [x] a\n- [x] b");
  XCTAssertTrue([self tapAt:[self pointAtX:1 onLineAtIndex:2]]);
  XCTAssertEqualObjects([_input currentMarkdown], @"- [x] a\n- [ ] b");

  XCTAssertTrue(NSEqualRanges(_textView.selectedRange, NSMakeRange(3, 0)));
  XCTAssertFalse(_textView.isFirstResponder);
  XCTAssertFalse([self state].taskListChecked);
}

- (void)testATapBesideTheCheckboxGoesToTheText
{
  [_input setValue:@"- [ ] a\n- b\n\nc"];

  XCTAssertFalse([self tapAt:[self pointAtX:22 onLineAtIndex:0]]);
  XCTAssertFalse([self tapAt:[self pointAtX:16 onLineAtIndex:0]]);
  XCTAssertFalse([self tapAt:[self pointAtX:8 onLineAtIndex:2]]);
  XCTAssertFalse([self tapAt:[self pointAtX:8 onLineAtIndex:4]]);
  XCTAssertFalse([self tapAt:CGPointMake(8, CGRectGetMaxY([self lineRectAtIndex:4]) + 20)]);
  XCTAssertEqualObjects([_input currentMarkdown], @"- [ ] a\n- b\n\nc");
}

- (void)testTapsAndTheCaretGrabOfTheTextViewWaitForTheCheckboxTap
{
  UIGestureRecognizer *checkboxTap = [self checkboxTapRecognizer];
  UITapGestureRecognizer *textTap = [[UITapGestureRecognizer alloc] init];
  [_textView addGestureRecognizer:textTap];
  UITapGestureRecognizer *outerTap = [[UITapGestureRecognizer alloc] init];
  [_input addGestureRecognizer:outerTap];

  XCTAssertTrue([_input gestureRecognizer:checkboxTap shouldBeRequiredToFailByGestureRecognizer:textTap]);
  XCTAssertFalse([_input gestureRecognizer:checkboxTap shouldBeRequiredToFailByGestureRecognizer:outerTap]);
  XCTAssertFalse([_input gestureRecognizer:checkboxTap
      shouldBeRequiredToFailByGestureRecognizer:_textView.panGestureRecognizer]);

  UILongPressGestureRecognizer *press = [[UILongPressGestureRecognizer alloc] init];
  [_textView addGestureRecognizer:press];
  XCTAssertFalse([_input gestureRecognizer:checkboxTap shouldBeRequiredToFailByGestureRecognizer:press]);
  press.minimumPressDuration = 0.07;
  XCTAssertTrue([_input gestureRecognizer:checkboxTap shouldBeRequiredToFailByGestureRecognizer:press]);
}

- (void)testATickRestylesOnlyItsOwnItem
{
  _style.taskListCheckedStrikethrough = YES;
  [_input setValue:@"- [ ] a\n- [ ] b\n- [ ] c"];
  NSMutableIndexSet *edited = [NSMutableIndexSet indexSet];
  id observer = [NSNotificationCenter.defaultCenter
      addObserverForName:NSTextStorageDidProcessEditingNotification
                  object:_textView.textStorage
                   queue:nil
              usingBlock:^(NSNotification *notification) {
                [edited addIndexesInRange:((NSTextStorage *)notification.object).editedRange];
              }];

  XCTAssertTrue([self tapAt:[self pointAtX:8 onLineAtIndex:2]]);
  [NSNotificationCenter.defaultCenter removeObserver:observer];

  XCTAssertEqualObjects(edited, [NSIndexSet indexSetWithIndexesInRange:NSMakeRange(2, 2)]);
  XCTAssertEqualObjects([self attribute:NSStrikethroughStyleAttributeName atIndex:2], @(NSUnderlineStyleSingle));
  XCTAssertNil([self attribute:NSStrikethroughStyleAttributeName atIndex:0]);
}

- (void)testATapJustBeforeTheCheckboxAlsoTogglesIt
{
  _textView.frame = CGRectInset(_input.bounds, 12, 0);
  [_input setValue:@"- [ ] a\n  - [ ] b"];

  XCTAssertFalse([self tapAt:[self pointAtX:-9 onLineAtIndex:0]]);
  XCTAssertTrue([self tapAt:[self pointAtX:-7 onLineAtIndex:0]]);
  XCTAssertTrue([self tapAt:[self pointAtX:11 onLineAtIndex:2]]);
  XCTAssertEqualObjects([_input currentMarkdown], @"- [x] a\n  - [x] b");
}

- (void)testATickKeepsTheScrollPositionWhenTheCaretIsOutOfView
{
  UIWindow *window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 320, 480)];
  [window addSubview:_input];
  [_input setValue:[@"" stringByPaddingToLength:40 * 8 withString:@"- [ ] a\n" startingAtIndex:0]];
  XCTAssertTrue([_textView becomeFirstResponder]);
  [self select:NSMakeRange(0, 0)];
  [_textView layoutIfNeeded];
  _textView.contentOffset = CGPointMake(0, 300);

  XCTAssertTrue([self tapAt:[self pointAtX:8 onLineAtIndex:50]]);
  [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
  XCTAssertEqual(_textView.contentOffset.y, 300);
}

- (void)testOnlyTheFirstLineOfAWrappedItemAndItsOwnDepthSlotAreTheHitArea
{
  NSString *words = [@"" stringByPaddingToLength:119 withString:@"word " startingAtIndex:0];
  [_input setValue:[NSString stringWithFormat:@"- [ ] a\n  - [ ] %@", words]];
  NSUInteger nested = 2;
  CGRect firstLineRect = [self lineRectAtIndex:nested];
  NSRange firstLineGlyphs = NSMakeRange(0, 0);
  [_layoutManager lineFragmentRectForGlyphAtIndex:[_layoutManager glyphIndexForCharacterAtIndex:nested]
                                   effectiveRange:&firstLineGlyphs];
  NSUInteger secondLine = [_layoutManager characterIndexForGlyphAtIndex:NSMaxRange(firstLineGlyphs)];
  XCTAssertGreaterThan(CGRectGetMinY([self lineRectAtIndex:secondLine]), CGRectGetMinY(firstLineRect));

  XCTAssertFalse([self tapAt:[self pointAtX:27 onLineAtIndex:secondLine]]);
  XCTAssertFalse([self tapAt:[self pointAtX:8 onLineAtIndex:nested]]);
  XCTAssertTrue([self tapAt:[self pointAtX:20 onLineAtIndex:nested]]);
  XCTAssertTrue([[_input currentMarkdown] hasPrefix:@"- [ ] a\n  - [x] word"]);
}

- (void)testAReadOnlyInputIgnoresCheckboxTaps
{
  [_input setValue:@"- [ ] a"];
  _textView.editable = NO;

  XCTAssertFalse([self tapAt:[self pointAtX:8 onLineAtIndex:0]]);
  XCTAssertFalse([_input toggleTaskItemCheckboxAtPoint:[self pointAtX:8 onLineAtIndex:0]]);
  XCTAssertEqualObjects([_input currentMarkdown], @"- [ ] a");
}

- (void)testTheEmptyLastItemAndAnEmptyInputHaveATappableCheckbox
{
  [_input setValue:@"- [ ] a"];
  [self select:NSMakeRange(1, 0)];
  [self typeText:@"\n"];

  XCTAssertTrue([self tapAt:[self pointAtX:8 onLineAtIndex:2]]);
  XCTAssertEqualObjects([_input currentMarkdown], @"- [ ] a\n- [x] ");
  XCTAssertTrue([self state].taskListChecked);

  [_input setValue:@""];
  [_input toggleTaskList];
  XCTAssertTrue([self tapAt:CGPointMake(8, 8)]);
  XCTAssertEqualObjects([_input currentMarkdown], @"- [x] ");
}

#pragma mark - Checked text

- (void)testCheckedTextTakesTheCheckedColorAndStrikethroughButLinksKeepTheirColor
{
  _style.taskListCheckedTextColor = [UIColor grayColor];
  _style.taskListCheckedStrikethrough = YES;
  [_input setValue:@"- [x] a [l](https://x.y)\n- [ ] b"];
  XCTAssertEqualObjects(_textView.text, @"a l\nb");

  XCTAssertEqualObjects([self attribute:NSForegroundColorAttributeName atIndex:0], [UIColor grayColor]);
  XCTAssertEqualObjects([self attribute:NSStrikethroughStyleAttributeName atIndex:0], @(NSUnderlineStyleSingle));
  XCTAssertEqualObjects([self attribute:NSForegroundColorAttributeName atIndex:2], [UIColor orangeColor]);
  XCTAssertEqualObjects([self attribute:NSForegroundColorAttributeName atIndex:4], [UIColor blackColor]);
  XCTAssertNil([self attribute:NSStrikethroughStyleAttributeName atIndex:4]);
  XCTAssertFalse([ENRMInputStyleStateBuilder snapshotAtCurrentCursor:_input].strikethrough);

  [self select:NSMakeRange(1, 0)];
  XCTAssertEqualObjects(_textView.typingAttributes[NSForegroundColorAttributeName], [UIColor grayColor]);

  [_input toggleTaskListItemChecked];
  XCTAssertEqualObjects([self attribute:NSForegroundColorAttributeName atIndex:0], [UIColor blackColor]);
  XCTAssertNil([self attribute:NSStrikethroughStyleAttributeName atIndex:0]);
  XCTAssertEqualObjects(_textView.typingAttributes[NSForegroundColorAttributeName], [UIColor blackColor]);
}

- (void)testCheckedTextKeepsItsLookWhenTheOptionsAreOff
{
  [_input setValue:@"- [x] a"];

  XCTAssertEqualObjects([self attribute:NSForegroundColorAttributeName atIndex:0], [UIColor blackColor]);
  XCTAssertNil([self attribute:NSStrikethroughStyleAttributeName atIndex:0]);
}

#pragma mark - Drawing

- (void)testTheCheckboxSitsInTheMarkerSlotCenteredOnTheCapHeight
{
  [_input setValue:@"- [ ] a\n  - [ ] b"];

  CGRect nestedLine = [self lineRectAtIndex:2];
  CGRect box = [self drawnBoundsOfColor:[UIColor redColor] inRect:nestedLine];
  XCTAssertFalse(CGRectIsNull(box));
  XCTAssertEqualWithAccuracy(CGRectGetMaxX(box), 2 * 18 - 4, 0.5);
  XCTAssertEqualWithAccuracy(box.size.width, 14, 0.5);
  XCTAssertEqualWithAccuracy(box.size.height, 14, 0.5);

  NSUInteger glyph = [_layoutManager glyphIndexForCharacterAtIndex:2];
  CGFloat baseline = CGRectGetMinY(nestedLine) + [_layoutManager locationForGlyphAtIndex:glyph].y;
  XCTAssertEqualWithAccuracy(CGRectGetMidY(box), baseline - _style.baseFont.capHeight / 2.0, 0.5);

  CGRect firstBox = [self drawnBoundsOfColor:[UIColor redColor] inRect:[self lineRectAtIndex:0]];
  XCTAssertEqualWithAccuracy(CGRectGetMaxX(firstBox), 18 - 4, 0.5);
}

- (void)testACheckedBoxIsFilledWithACheckmarkAndAnUncheckedOneIsOutlined
{
  [_input setValue:@"- [x] a"];
  XCTAssertFalse(CGRectIsNull([self drawnBoundsOfColor:[UIColor greenColor]]));
  XCTAssertFalse(CGRectIsNull([self drawnBoundsOfColor:[UIColor blueColor]]));
  XCTAssertTrue(CGRectIsNull([self drawnBoundsOfColor:[UIColor redColor]]));

  [_input setValue:@"- [ ] a"];
  XCTAssertTrue(CGRectIsNull([self drawnBoundsOfColor:[UIColor greenColor]]));
  XCTAssertTrue(CGRectIsNull([self drawnBoundsOfColor:[UIColor blueColor]]));
  XCTAssertFalse(CGRectIsNull([self drawnBoundsOfColor:[UIColor redColor]]));
}

- (void)testTheCheckboxSizeFollowsTheStyle
{
  _style.taskListCheckboxSize = 10;
  [_input setValue:@"- [ ] a\n  - [ ] b"];

  CGRect nestedBox = [self drawnBoundsOfColor:[UIColor redColor] inRect:[self lineRectAtIndex:2]];
  XCTAssertEqualWithAccuracy(nestedBox.size.width, 10, 0.5);
  XCTAssertEqualWithAccuracy(nestedBox.size.height, 10, 0.5);
  XCTAssertEqualWithAccuracy(CGRectGetMaxX(nestedBox), 2 * 18 - 4, 0.5);
}

- (void)testALargeCheckboxMovesTheTextAndIsTappableAcrossItsWidth
{
  _style.taskListCheckboxSize = 32;
  [_input setValue:@"- [ ] a\n  - [ ] b"];

  NSParagraphStyle *paragraph = [self attribute:NSParagraphStyleAttributeName atIndex:0];
  XCTAssertEqual(paragraph.firstLineHeadIndent, 36);
  XCTAssertEqual(paragraph.headIndent, 36);
  paragraph = [self attribute:NSParagraphStyleAttributeName atIndex:2];
  XCTAssertEqual(paragraph.firstLineHeadIndent, 18 + 36);

  XCTAssertTrue([self tapAt:[self pointAtX:1 onLineAtIndex:0]]);
  XCTAssertTrue([self tapAt:[self pointAtX:31 onLineAtIndex:0]]);
  XCTAssertTrue([self tapAt:[self pointAtX:49 onLineAtIndex:2]]);
  XCTAssertEqualObjects([_input currentMarkdown], @"- [ ] a\n  - [x] b");

  CGRect nestedBox = [self drawnBoundsOfColor:[UIColor greenColor]];
  XCTAssertEqualWithAccuracy(CGRectGetMinX(nestedBox), 18, 0.5);
  XCTAssertEqualWithAccuracy(CGRectGetMaxX(nestedBox), 18 + 32, 0.5);

  [self select:NSMakeRange(1, 0)];
  paragraph = _textView.typingAttributes[NSParagraphStyleAttributeName];
  XCTAssertEqual(paragraph.firstLineHeadIndent, 36);
}

- (void)testTheDefaultCheckboxIsNotCutOffInLargeText
{
  for (NSNumber *pointSize in @[ @16, @17, @28 ]) {
    _style.baseFont = [UIFont systemFontOfSize:pointSize.doubleValue];
    [_input setValue:@"- [ ] a"];

    CGRect box = [self drawnBoundsOfColor:[UIColor redColor]];
    XCTAssertEqualWithAccuracy(box.size.width, _style.effectiveTaskListCheckboxSize, 0.5, @"%@", pointSize);
    NSParagraphStyle *paragraph = [self attribute:NSParagraphStyleAttributeName atIndex:0];
    XCTAssertEqualWithAccuracy(CGRectGetMaxX(box), paragraph.firstLineHeadIndent - 4, 0.5, @"%@", pointSize);
  }
}

- (void)testAnRTLItemMirrorsItsCheckbox
{
  [_input setValue:@"- [ ] שלום"];

  CGRect box = [self drawnBoundsOfColor:[UIColor redColor]];
  XCTAssertFalse(CGRectIsNull(box));
  XCTAssertEqualWithAccuracy(CGRectGetMinX(box), 320 - 18 + 4, 0.5);
  XCTAssertTrue([self tapAt:[self pointAtX:312 onLineAtIndex:0]]);
  XCTAssertEqualObjects([_input currentMarkdown], @"- [x] שלום");
}

- (void)testEmptyItemsDrawTheirCheckbox
{
  [_input setValue:@"- [ ] a\n- [x] \n- [ ] b"];
  CGRect emptyLine = [self lineRectAtIndex:2];
  XCTAssertFalse(CGRectIsNull([self drawnBoundsOfColor:[UIColor greenColor] inRect:emptyLine]));

  [_input setValue:@"- [x] a"];
  [self select:NSMakeRange(1, 0)];
  [self typeText:@"\n"];
  CGRect lastLine = [self lineRectAtIndex:2];
  XCTAssertGreaterThan(CGRectGetMinY(lastLine), 0);
  CGRect red = [self drawnBoundsOfColor:[UIColor redColor]];
  XCTAssertFalse(CGRectIsNull(red));
  XCTAssertGreaterThanOrEqual(CGRectGetMinY(red), CGRectGetMinY(lastLine) - 0.5);
  XCTAssertLessThanOrEqual(CGRectGetMaxY(red), CGRectGetMaxY(lastLine) + 0.5);
}

- (void)testTheEmptyLastItemKeepsItsCheckboxWhenTheCaretLeaves
{
  [_input setValue:@"p\n- [x] a\n- [ ] "];
  CGRect lastLine = [self lineRectAtIndex:4];
  XCTAssertFalse(CGRectIsNull([self drawnBoundsOfColor:[UIColor redColor] inRect:lastLine]));

  for (NSNumber *caret in @[ @3, @0 ]) {
    [self select:NSMakeRange(caret.unsignedIntegerValue, 0)];
    CGRect box = [self drawnBoundsOfColor:[UIColor redColor] inRect:[self lineRectAtIndex:4]];
    XCTAssertFalse(CGRectIsNull(box), @"%@", caret);
    XCTAssertEqualWithAccuracy(CGRectGetMaxX(box), 18 - 4, 0.5, @"%@", caret);
  }

  XCTAssertTrue([self tapAt:[self pointAtX:8 onLineAtIndex:4]]);
  XCTAssertEqualObjects([_input currentMarkdown], @"p\n- [x] a\n- [x] ");
  XCTAssertFalse(CGRectIsNull([self drawnBoundsOfColor:[UIColor greenColor] inRect:[self lineRectAtIndex:4]]));
}

- (void)testAnEmptyMiddleItemAndTheEmptyLastItemBothDrawTheirCheckbox
{
  [_input setValue:@"- [ ] a\n- [ ] "];
  [self select:NSMakeRange(1, 0)];
  [self typeText:@"\n"];

  XCTAssertEqualObjects(_textView.text, @"a\n\n");
  XCTAssertFalse(CGRectIsNull([self drawnBoundsOfColor:[UIColor redColor] inRect:[self lineRectAtIndex:2]]));
  XCTAssertFalse(CGRectIsNull([self drawnBoundsOfColor:[UIColor redColor] inRect:[self lineRectAtIndex:3]]));
}

- (void)testAnEmptyInputThatIsATaskItemDrawsItsCheckbox
{
  [_input toggleTaskList];

  CGRect red = [self drawnBoundsOfColor:[UIColor redColor]];
  XCTAssertFalse(CGRectIsNull(red));
  XCTAssertEqualWithAccuracy(CGRectGetMaxX(red), 18 - 4, 0.5);
  XCTAssertLessThan(CGRectGetMaxY(red), 30);
}

@end
