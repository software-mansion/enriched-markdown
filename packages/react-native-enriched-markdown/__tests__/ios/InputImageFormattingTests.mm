#import "../../ios/input/ENRMBlockStore.h"
#import "../../ios/input/ENRMFormattingRange.h"
#import "../../ios/input/ENRMInputFormatter.h"
#import "../../ios/input/ENRMInputFormatterStyle.h"
#import "../../ios/input/ENRMInputImageAttachment.h"
#import "../../ios/input/ENRMInputLayoutManager.h"
#import "../../ios/input/ENRMInputParser.h"
#import <XCTest/XCTest.h>

static const CGFloat kENRMInputImageTestSize = 24;

@interface ENRMInputImageFormattingTests : XCTestCase
@end

@implementation ENRMInputImageFormattingTests {
  UITextView *_textView;
  ENRMInputLayoutManager *_layoutManager;
  ENRMInputFormatter *_formatter;
  ENRMInputFormatterStyle *_style;
  ENRMParseResult *_parsed;
}

- (void)setUp
{
  [super setUp];
  _layoutManager = [[ENRMInputLayoutManager alloc] init];
  _layoutManager.usesFontLeading = NO;
  NSTextContainer *textContainer = [[NSTextContainer alloc] initWithSize:CGSizeMake(0, CGFLOAT_MAX)];
  textContainer.widthTracksTextView = YES;
  textContainer.lineFragmentPadding = 0;
  [_layoutManager addTextContainer:textContainer];
  NSTextStorage *textStorage = [[NSTextStorage alloc] init];
  [textStorage addLayoutManager:_layoutManager];
  _textView = [[UITextView alloc] initWithFrame:CGRectMake(0, 0, 320, 480) textContainer:textContainer];
  _textView.textContainerInset = UIEdgeInsetsZero;
  _formatter = [[ENRMInputFormatter alloc] init];
  _style = [[ENRMInputFormatterStyle alloc] init];
  _style.baseFont = [UIFont systemFontOfSize:16];
  _style.baseTextColor = [UIColor blackColor];
  _style.inlineImageSize = kENRMInputImageTestSize;
  [_style setHeadingFontSize:32 forLevel:1];
}

- (NSString *)missingImageURL
{
  return [NSString stringWithFormat:@"file:///nonexistent/%@.png", NSUUID.UUID.UUIDString];
}

- (NSString *)wideImageURL
{
  UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
  format.scale = 1;
  UIImage *image = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(40, 10) format:format]
      imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [[UIColor redColor] setFill];
        UIRectFill(CGRectMake(0, 0, 40, 10));
      }];
  NSString *name = [NSString stringWithFormat:@"%@.png", NSUUID.UUID.UUIDString];
  NSURL *file = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:name];
  [UIImagePNGRepresentation(image) writeToURL:file atomically:YES];
  return file.absoluteString;
}

- (void)importMarkdown:(NSString *)markdown
{
  _parsed = [[[ENRMInputParser alloc] init] parseToPlainTextAndRanges:markdown];
  _textView.text = _parsed.plainText;
  [self format];
}

- (void)format
{
  ENRMBlockStore *blockStore = [[ENRMBlockStore alloc] init];
  [blockStore setRanges:_parsed.blockRanges];
  [blockStore normalizeToLineBoundsInText:_parsed.plainText];
  [_formatter applyFormattingRanges:_parsed.formattingRanges toTextView:_textView style:_style];
  [_formatter applyBlockRanges:blockStore.allRanges toTextView:_textView style:_style];
}

- (ENRMInputImageAttachment *)attachmentAtIndex:(NSUInteger)index
{
  return [_textView.textStorage attribute:NSAttachmentAttributeName atIndex:index effectiveRange:NULL];
}

- (CGRect)attachmentBoundsAtIndex:(NSUInteger)index
{
  return [[self attachmentAtIndex:index] attachmentBoundsForTextContainer:_textView.textContainer
                                                     proposedLineFragment:CGRectMake(0, 0, 320, 40)
                                                            glyphPosition:CGPointZero
                                                           characterIndex:index];
}

- (CGSize)laidOutAttachmentSizeAtIndex:(NSUInteger)index
{
  [_layoutManager ensureLayoutForTextContainer:_textView.textContainer];
  return [_layoutManager attachmentSizeForGlyphAtIndex:[_layoutManager glyphIndexForCharacterAtIndex:index]];
}

- (UIImage *)drawnImageAtIndex:(NSUInteger)index
{
  CGRect box = CGRectMake(0, 0, kENRMInputImageTestSize, kENRMInputImageTestSize);
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5];
  UIImage *image = nil;
  do {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    image = [[self attachmentAtIndex:index] imageForBounds:box
                                             textContainer:_textView.textContainer
                                            characterIndex:index];
  } while (image.size.width != kENRMInputImageTestSize && deadline.timeIntervalSinceNow > 0);
  return image;
}

- (CGFloat)alphaOf:(UIImage *)image atPoint:(CGPoint)point
{
  uint8_t pixel[4] = {0, 0, 0, 0};
  CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
  CGContextRef bitmap =
      CGBitmapContextCreate(pixel, 1, 1, 8, 4, colorSpace, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
  CGContextTranslateCTM(bitmap, -point.x, point.y - image.size.height + 1);
  CGContextDrawImage(bitmap, CGRectMake(0, 0, image.size.width, image.size.height), image.CGImage);
  CGContextRelease(bitmap);
  CGColorSpaceRelease(colorSpace);
  return pixel[3] / 255.0;
}

- (void)testAnImageGetsAnAttachmentOnItsPlaceholder
{
  NSString *url = [self missingImageURL];
  [self importMarkdown:[NSString stringWithFormat:@"a ![a cat](%@) b", url]];

  ENRMInputImageAttachment *attachment = [self attachmentAtIndex:2];
  XCTAssertTrue([attachment isKindOfClass:[ENRMInputImageAttachment class]]);
  XCTAssertEqualObjects(attachment.imageURL, url);
  XCTAssertEqualObjects(attachment.accessibilityLabel, @"a cat");
  XCTAssertNil([self attachmentAtIndex:1]);
  XCTAssertNil([self attachmentAtIndex:3]);
}

- (void)testTheImageBoxIsASquareOfTheStyleSizeCenteredOnTheCapHeight
{
  [self importMarkdown:[NSString stringWithFormat:@"a ![alt](%@) b", [self missingImageURL]]];

  CGRect bounds = [self attachmentBoundsAtIndex:2];
  XCTAssertEqual(bounds.size.width, kENRMInputImageTestSize);
  XCTAssertEqual(bounds.size.height, kENRMInputImageTestSize);
  XCTAssertEqualWithAccuracy(bounds.origin.y, (_style.baseFont.capHeight - kENRMInputImageTestSize) / 2, 0.001);
  XCTAssertTrue(CGSizeEqualToSize([self laidOutAttachmentSizeAtIndex:2],
                                  CGSizeMake(kENRMInputImageTestSize, kENRMInputImageTestSize)));
}

- (void)testAnImageInAHeadingCentersOnTheHeadingFont
{
  [self importMarkdown:[NSString stringWithFormat:@"# ![alt](%@) Title", [self missingImageURL]]];

  UIFont *headingFont = [_textView.textStorage attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL];
  XCTAssertEqual(headingFont.pointSize, 32);
  CGRect bounds = [self attachmentBoundsAtIndex:0];
  XCTAssertEqual(bounds.size.height, kENRMInputImageTestSize);
  XCTAssertEqualWithAccuracy(bounds.origin.y, (headingFont.capHeight - kENRMInputImageTestSize) / 2, 0.001);
}

- (void)testTheBoxKeepsItsSizeWhileAWideImageLoadsAndIsDrawnAspectFit
{
  [self importMarkdown:[NSString stringWithFormat:@"![wide](%@)", [self wideImageURL]]];
  CGSize box = CGSizeMake(kENRMInputImageTestSize, kENRMInputImageTestSize);

  XCTAssertTrue(CGSizeEqualToSize([self attachmentBoundsAtIndex:0].size, box));

  UIImage *drawn = [self drawnImageAtIndex:0];
  XCTAssertTrue(CGSizeEqualToSize(drawn.size, box));
  XCTAssertTrue(CGSizeEqualToSize([self attachmentBoundsAtIndex:0].size, box));
  XCTAssertTrue(CGSizeEqualToSize([self laidOutAttachmentSizeAtIndex:0], box));
  XCTAssertEqualWithAccuracy([self alphaOf:drawn atPoint:CGPointMake(12, 12)], 1.0, 0.01);
  XCTAssertEqualWithAccuracy([self alphaOf:drawn atPoint:CGPointMake(1, 12)], 1.0, 0.01);
  XCTAssertEqualWithAccuracy([self alphaOf:drawn atPoint:CGPointMake(12, 2)], 0.0, 0.01);
  XCTAssertEqualWithAccuracy([self alphaOf:drawn atPoint:CGPointMake(12, 21)], 0.0, 0.01);
}

- (void)testFormattingAgainKeepsTheAttachment
{
  [self importMarkdown:[NSString stringWithFormat:@"a ![alt](%@) b", [self missingImageURL]]];
  ENRMInputImageAttachment *attachment = [self attachmentAtIndex:2];

  [self format];
  [_formatter applyFormattingRanges:_parsed.formattingRanges
                         toTextView:_textView
                              style:_style
                      scopedToRange:NSMakeRange(0, 3)];

  XCTAssertEqual([self attachmentAtIndex:2], attachment);
}

- (void)testANewURLOrSizeReplacesTheAttachment
{
  [self importMarkdown:[NSString stringWithFormat:@"![alt](%@)", [self missingImageURL]]];
  ENRMInputImageAttachment *first = [self attachmentAtIndex:0];

  NSString *otherURL = [self missingImageURL];
  _parsed.formattingRanges.firstObject.url = otherURL;
  [self format];
  ENRMInputImageAttachment *second = [self attachmentAtIndex:0];
  XCTAssertNotEqual(second, first);
  XCTAssertEqualObjects(second.imageURL, otherURL);

  _style.inlineImageSize = 40;
  [self format];
  XCTAssertNotEqual([self attachmentAtIndex:0], second);
  XCTAssertEqual([self attachmentBoundsAtIndex:0].size.width, 40);
}

- (void)testAPlaceholderThatLostItsImageLosesItsAttachment
{
  [self importMarkdown:[NSString stringWithFormat:@"a ![alt](%@) b", [self missingImageURL]]];
  XCTAssertNotNil([self attachmentAtIndex:2]);

  [_formatter applyFormattingRanges:@[] toTextView:_textView style:_style];

  XCTAssertNil([self attachmentAtIndex:2]);
}

- (void)testAPlaceholderThatInheritedAnAttachmentLosesItOnFormatting
{
  [self importMarkdown:[NSString stringWithFormat:@"![alt](%@)", [self missingImageURL]]];
  ENRMInputImageAttachment *attachment = [self attachmentAtIndex:0];

  [_textView.textStorage replaceCharactersInRange:NSMakeRange(1, 0)
                                       withString:[NSString stringWithCharacters:&kENRMImagePlaceholder length:1]];
  XCTAssertEqual([self attachmentAtIndex:1], attachment);
  [self format];

  XCTAssertEqual([self attachmentAtIndex:0], attachment);
  XCTAssertNil([self attachmentAtIndex:1]);
}

- (void)testAStyleCoveringAnImageKeepsItsAttachment
{
  [self importMarkdown:[NSString stringWithFormat:@"**a ![alt](%@) b**", [self missingImageURL]]];

  XCTAssertNotNil([self attachmentAtIndex:2]);
  UIFont *font = [_textView.textStorage attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL];
  XCTAssertTrue(font.fontDescriptor.symbolicTraits & UIFontDescriptorTraitBold);
}

@end
