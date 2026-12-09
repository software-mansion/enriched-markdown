#import "../../ios/input/ENRMFormattingRange.h"
#import "../../ios/input/ENRMInputImageAttachment.h"
#import "../../ios/input/ENRMInputTextView.h"
#import "../../ios/input/ENRMMentionCoordinator.h"
#import "../../ios/input/ENRMWordsUtils.h"
#import "../../ios/utils/PasteboardUtils.h"
#import <XCTest/XCTest.h>

@protocol ENRMImageEditingInput <NSObject>
- (void)setValue:(NSString *)markdown;
- (NSString *)currentMarkdown;
- (void)insertImage:(NSString *)url alt:(NSString *)alt;
- (BOOL)textView:(UITextView *)textView shouldChangeTextInRange:(NSRange)range replacementText:(NSString *)text;
- (void)textViewDidChange:(UITextView *)textView;
- (void)textViewDidChangeSelection:(UITextView *)textView;
@end

@interface ENRMInputImageEditingTests : XCTestCase
@end

@implementation ENRMInputImageEditingTests {
  UIView<ENRMImageEditingInput> *_input;
  UITextView *_textView;
  NSString *_url;
  NSString *_imageMarkdown;
}

- (void)setUp
{
  [super setUp];
  _input = [[NSClassFromString(@"EnrichedMarkdownTextInput") alloc] initWithFrame:CGRectMake(0, 0, 320, 200)];
  _textView = [_input valueForKey:@"contentView"];
  _textView.frame = _input.bounds;
  _url = [NSString stringWithFormat:@"file:///nonexistent/%@.png", NSUUID.UUID.UUIDString];
  _imageMarkdown = [NSString stringWithFormat:@"![alt](%@)", _url];
}

- (NSString *)placeholder
{
  return [NSString stringWithCharacters:&kENRMImagePlaceholder length:1];
}

- (NSString *)textWithImageBetween:(NSString *)before and:(NSString *)after
{
  return [NSString stringWithFormat:@"%@%@%@", before, [self placeholder], after];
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

- (void)pressBackspace
{
  NSRange selection = _textView.selectedRange;
  NSRange deleted = selection.length > 0 ? selection : NSMakeRange(selection.location - 1, 1);
  if ([_input textView:_textView shouldChangeTextInRange:deleted replacementText:@""]) {
    [_textView deleteBackward];
    [self finishEdit];
  }
}

- (id)attachmentAtIndex:(NSUInteger)index
{
  return [_textView.textStorage attribute:NSAttachmentAttributeName atIndex:index effectiveRange:NULL];
}

- (BOOL)hasImageAttachmentAtIndex:(NSUInteger)index
{
  return [[self attachmentAtIndex:index] isKindOfClass:NSClassFromString(@"ENRMInputImageAttachment")];
}

- (NSString *)pasteboardStringForType:(NSString *)type
{
  id value = [[UIPasteboard generalPasteboard] valueForPasteboardType:type];
  if ([value isKindOfClass:[NSData class]]) {
    return [[NSString alloc] initWithData:value encoding:NSUTF8StringEncoding];
  }
  return value;
}

#pragma mark - Import and export

- (void)testAnImportedImageKeepsItsPlaceholderInTheTextAndComesBackAsMarkdown
{
  NSString *markdown = [NSString stringWithFormat:@"see %@ here", _imageMarkdown];
  [_input setValue:markdown];

  XCTAssertEqualObjects(_textView.text, [self textWithImageBetween:@"see " and:@" here"]);
  XCTAssertTrue([self hasImageAttachmentAtIndex:4]);
  XCTAssertEqualObjects([_input currentMarkdown], markdown);
}

- (void)testVoiceOverReadsTheAltText
{
  [_input setValue:[NSString stringWithFormat:@"see %@ here", _imageMarkdown]];

  XCTAssertEqualObjects(_input.accessibilityValue, @"see alt here");
}

#pragma mark - insertImage

- (void)testInsertImagePutsOnePlaceholderAtTheCaretAndTheCaretAfterIt
{
  [_input setValue:@"ab"];
  [self select:NSMakeRange(1, 0)];

  [_input insertImage:_url alt:@"alt"];

  XCTAssertEqualObjects(_textView.text, [self textWithImageBetween:@"a" and:@"b"]);
  XCTAssertTrue(NSEqualRanges(_textView.selectedRange, NSMakeRange(2, 0)));
  XCTAssertEqualObjects([_input currentMarkdown], ([NSString stringWithFormat:@"a%@b", _imageMarkdown]));
  XCTAssertTrue([self hasImageAttachmentAtIndex:1]);
  XCTAssertEqualObjects([[self attachmentAtIndex:1] imageURL], _url);
  XCTAssertNil([self attachmentAtIndex:0]);
  XCTAssertNil([self attachmentAtIndex:2]);
}

- (void)testInsertImageReplacesTheSelection
{
  [_input setValue:@"abcd"];
  [self select:NSMakeRange(1, 2)];

  [_input insertImage:_url alt:@"alt"];

  XCTAssertEqualObjects(_textView.text, [self textWithImageBetween:@"a" and:@"d"]);
  XCTAssertTrue(NSEqualRanges(_textView.selectedRange, NSMakeRange(2, 0)));
  XCTAssertEqualObjects([_input currentMarkdown], ([NSString stringWithFormat:@"a%@d", _imageMarkdown]));
}

- (void)testInsertImageIntoAnEmptyInput
{
  [_input insertImage:_url alt:@""];

  XCTAssertEqualObjects(_textView.text, [self placeholder]);
  XCTAssertTrue(NSEqualRanges(_textView.selectedRange, NSMakeRange(1, 0)));
  XCTAssertEqualObjects([_input currentMarkdown], ([NSString stringWithFormat:@"![](%@)", _url]));
}

- (void)testTheSameImageInsertedTwiceIsTwoImages
{
  [_input insertImage:_url alt:@"alt"];
  [_input insertImage:_url alt:@"alt"];

  XCTAssertEqualObjects([_input currentMarkdown],
                        ([NSString stringWithFormat:@"%@%@", _imageMarkdown, _imageMarkdown]));
  XCTAssertNotNil([self attachmentAtIndex:0]);
  XCTAssertNotNil([self attachmentAtIndex:1]);
  XCTAssertNotEqual([self attachmentAtIndex:0], [self attachmentAtIndex:1]);
}

- (void)testInsertImageOverAnImageReplacesIt
{
  [_input setValue:_imageMarkdown];
  [self select:NSMakeRange(0, 1)];

  [_input insertImage:@"file:///nonexistent/other.png" alt:@"other"];

  XCTAssertEqualObjects(_textView.text, [self placeholder]);
  XCTAssertEqualObjects([_input currentMarkdown], @"![other](file:///nonexistent/other.png)");
}

#pragma mark - Typing and deleting

- (void)testTextTypedAfterAnImageIsPlainText
{
  [_input insertImage:_url alt:@"alt"];

  [self typeText:@"x"];

  XCTAssertEqualObjects(_textView.text, [self textWithImageBetween:@"" and:@"x"]);
  XCTAssertEqualObjects([_input currentMarkdown], ([NSString stringWithFormat:@"%@x", _imageMarkdown]));
  XCTAssertNotNil([self attachmentAtIndex:0]);
  XCTAssertNil([self attachmentAtIndex:1]);
  XCTAssertNil(_textView.typingAttributes[NSAttachmentAttributeName]);
}

- (void)testAnAttachmentInTheTypingAttributesIsDroppedBeforeAnEdit
{
  [_input setValue:_imageMarkdown];
  [self select:NSMakeRange(1, 0)];
  NSMutableDictionary *attributes = [_textView.typingAttributes mutableCopy];
  attributes[NSAttachmentAttributeName] = [self attachmentAtIndex:0];
  _textView.typingAttributes = attributes;
  XCTAssertNotNil(_textView.typingAttributes[NSAttachmentAttributeName]);

  XCTAssertTrue([_input textView:_textView shouldChangeTextInRange:NSMakeRange(1, 0) replacementText:@"x"]);
  XCTAssertNil(_textView.typingAttributes[NSAttachmentAttributeName]);
  [_textView insertText:@"x"];
  [self finishEdit];

  XCTAssertNil(_textView.typingAttributes[NSAttachmentAttributeName]);
  XCTAssertNil([self attachmentAtIndex:1]);
  XCTAssertEqualObjects([_input currentMarkdown], ([NSString stringWithFormat:@"%@x", _imageMarkdown]));
}

- (void)testTextTypedBeforeAnImageIsPlainText
{
  [_input setValue:_imageMarkdown];
  id attachment = [self attachmentAtIndex:0];
  [self select:NSMakeRange(0, 0)];

  [self typeText:@"x"];

  XCTAssertEqualObjects([_input currentMarkdown], ([NSString stringWithFormat:@"x%@", _imageMarkdown]));
  XCTAssertNil([self attachmentAtIndex:0]);
  XCTAssertEqual([self attachmentAtIndex:1], attachment);
}

- (void)testTextTypedOverASelectAllIsPlainText
{
  [_input setValue:[NSString stringWithFormat:@"%@ab", _imageMarkdown]];
  [self select:NSMakeRange(0, 3)];

  [self typeText:@"x"];

  XCTAssertEqualObjects(_textView.text, @"x");
  XCTAssertEqualObjects([_input currentMarkdown], @"x");
  XCTAssertNil([self attachmentAtIndex:0]);
  XCTAssertNil(_textView.typingAttributes[NSAttachmentAttributeName]);
}

- (void)testBackspaceAfterAnImageDeletesIt
{
  [_input setValue:[NSString stringWithFormat:@"a%@b", _imageMarkdown]];
  [self select:NSMakeRange(2, 0)];

  [self pressBackspace];

  XCTAssertEqualObjects(_textView.text, @"ab");
  XCTAssertEqualObjects([_input currentMarkdown], @"ab");
  XCTAssertNil([self attachmentAtIndex:0]);
  XCTAssertNil([self attachmentAtIndex:1]);
}

- (void)testDeletingTextNextToAnImageKeepsIt
{
  [_input setValue:[NSString stringWithFormat:@"a%@b", _imageMarkdown]];
  id attachment = [self attachmentAtIndex:1];
  [self select:NSMakeRange(3, 0)];

  [self pressBackspace];
  [self select:NSMakeRange(1, 0)];
  [self pressBackspace];

  XCTAssertEqualObjects(_textView.text, [self placeholder]);
  XCTAssertEqualObjects([_input currentMarkdown], _imageMarkdown);
  XCTAssertEqual([self attachmentAtIndex:0], attachment);
}

- (void)testAPlaceholderTypedNextToAnImageIsNotAnImage
{
  [_input setValue:_imageMarkdown];
  [self select:NSMakeRange(1, 0)];

  [self typeText:[self placeholder]];

  XCTAssertNotNil([self attachmentAtIndex:0]);
  XCTAssertNil([self attachmentAtIndex:1]);
  XCTAssertEqualObjects([_input currentMarkdown],
                        ([NSString stringWithFormat:@"%@%@", _imageMarkdown, [self placeholder]]));
}

#pragma mark - Words and mentions

- (void)testAnImageEndsAWord
{
  NSString *text = [self textWithImageBetween:@"ab" and:@"cd"];
  NSArray<ENRMWordResult *> *words = [ENRMWordsUtils getAffectedWordsFromText:text
                                                            modificationRange:NSMakeRange(0, text.length)];

  XCTAssertEqualObjects([words valueForKey:@"word"], (@[ @"ab", @"cd" ]));
  XCTAssertEqual([ENRMWordsUtils tokenStartInText:[self textWithImageBetween:@"" and:@"@jo"] beforePosition:4], 1u);
}

- (void)testAMentionStartsRightAfterAnImage
{
  ENRMMentionCoordinator *mentions = [_input valueForKey:@"mentionCoordinator"];
  [mentions setIndicators:@[ @"@" ]];
  [_input insertImage:_url alt:@"alt"];

  [self typeText:@"@"];
  [self typeText:@"jo"];

  XCTAssertEqualObjects(mentions.activeText, @"jo");
  XCTAssertTrue(NSEqualRanges(mentions.activeRange, NSMakeRange(1, 3)));
}

#pragma mark - Clipboard

- (void)testCopyWritesTheImageAsMarkdownAndItsAltAsPlainText
{
  [_input setValue:[NSString stringWithFormat:@"a%@b", _imageMarkdown]];
  [self select:NSMakeRange(0, 3)];

  [_textView copy:nil];

  XCTAssertEqualObjects([self pasteboardStringForType:kENRMMarkdownPasteboardType],
                        ([NSString stringWithFormat:@"a%@b", _imageMarkdown]));
  XCTAssertEqualObjects([self pasteboardStringForType:kUTIPlainText], @"aaltb");
}

- (void)testPastingCopiedMarkdownRestoresTheImage
{
  [_input setValue:[NSString stringWithFormat:@"a%@b", _imageMarkdown]];
  [self select:NSMakeRange(1, 1)];
  [_textView copy:nil];
  [self select:NSMakeRange(3, 0)];

  [_textView paste:nil];

  XCTAssertEqualObjects(_textView.text,
                        ([NSString stringWithFormat:@"a%@b%@", [self placeholder], [self placeholder]]));
  XCTAssertEqualObjects([_input currentMarkdown],
                        ([NSString stringWithFormat:@"a%@b%@", _imageMarkdown, _imageMarkdown]));
  XCTAssertTrue([self hasImageAttachmentAtIndex:3]);
  XCTAssertTrue(NSEqualRanges(_textView.selectedRange, NSMakeRange(4, 0)));
}

- (void)testCutRemovesTheImage
{
  [_input setValue:[NSString stringWithFormat:@"a%@b", _imageMarkdown]];
  [self select:NSMakeRange(1, 1)];

  [_textView cut:nil];

  XCTAssertEqualObjects(_textView.text, @"ab");
  XCTAssertEqualObjects([_input currentMarkdown], @"ab");
  XCTAssertEqualObjects([self pasteboardStringForType:kENRMMarkdownPasteboardType], _imageMarkdown);
}

@end
