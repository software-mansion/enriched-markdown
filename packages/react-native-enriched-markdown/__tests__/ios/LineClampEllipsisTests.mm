#import "../../ios/parser/ENRMMarkdownParser.h"
#import "../../ios/styles/StyleConfig.h"
#import "../../ios/utils/ENRMTextRenderer.h"
#import "../../ios/utils/ENRMTextViewSetup.h"
#import "../../ios/utils/TextViewLayoutManager.h"
#import <XCTest/XCTest.h>

static const CGFloat kENRMClampWidth = 300;

/// A numberOfLines clamp that cuts the text at a line break ends in "…", as one that cuts a paragraph
/// in the middle does.
@interface ENRMLineClampEllipsisTests : XCTestCase
@end

@implementation ENRMLineClampEllipsisTests {
  NSTextStorage *_storage; // owns the TextKit stack
}

- (TextViewLayoutManager *)layoutText:(NSAttributedString *)text
                                width:(CGFloat)width
                                lines:(NSUInteger)lines
                                 mode:(NSLineBreakMode)mode
{
  _storage = [[NSTextStorage alloc] initWithAttributedString:text];
  TextViewLayoutManager *manager = [[TextViewLayoutManager alloc] init];
  manager.allowsNonContiguousLayout = NO;
  NSTextContainer *container = [[NSTextContainer alloc] initWithSize:CGSizeMake(width, CGFLOAT_MAX)];
  container.lineFragmentPadding = 0;
  container.maximumNumberOfLines = lines;
  container.lineBreakMode = mode;
  [manager addTextContainer:container];
  [_storage addLayoutManager:manager];
  [manager ensureLayoutForTextContainer:container];
  return manager;
}

- (NSAttributedString *)textWithString:(NSString *)string direction:(NSWritingDirection)direction
{
  NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
  style.baseWritingDirection = direction;
  return [[NSAttributedString alloc] initWithString:string
                                         attributes:@{
                                           NSFontAttributeName : [UIFont systemFontOfSize:16],
                                           NSForegroundColorAttributeName : UIColor.blackColor,
                                           NSParagraphStyleAttributeName : style
                                         }];
}

- (NSAttributedString *)textWithString:(NSString *)string
{
  return [self textWithString:string direction:NSWritingDirectionLeftToRight];
}

- (UIImage *)drawnBy:(NSLayoutManager *)manager glyphRanges:(NSArray<NSValue *> *)ranges
{
  UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
  format.scale = 1;
  UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(kENRMClampWidth, 100)
                                                                             format:format];
  return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
    for (NSValue *range in ranges) {
      [manager drawGlyphsForGlyphRange:range.rangeValue atPoint:CGPointZero];
    }
  }];
}

- (UIImage *)drawnBy:(NSLayoutManager *)manager
{
  return [self drawnBy:manager glyphRanges:@[ [NSValue valueWithRange:NSMakeRange(0, manager.numberOfGlyphs)] ]];
}

/// The box around everything drawn in the image; CGRectNull when it is empty.
- (CGRect)inkOf:(UIImage *)image
{
  size_t width = CGImageGetWidth(image.CGImage);
  size_t height = CGImageGetHeight(image.CGImage);
  NSMutableData *alpha = [NSMutableData dataWithLength:width * height];
  CGContextRef context =
      CGBitmapContextCreate(alpha.mutableBytes, width, height, 8, width, NULL, (CGBitmapInfo)kCGImageAlphaOnly);
  CGContextDrawImage(context, CGRectMake(0, 0, width, height), image.CGImage);
  CGContextRelease(context);
  const uint8_t *pixels = (const uint8_t *)alpha.bytes;
  CGRect ink = CGRectNull;
  for (size_t y = 0; y < height; y++) {
    for (size_t x = 0; x < width; x++) {
      if (pixels[y * width + x] > 40) {
        ink = CGRectUnion(ink, CGRectMake(x, y, 1, 1));
      }
    }
  }
  return ink;
}

- (CGRect)inkOfText:(NSAttributedString *)text width:(CGFloat)width lines:(NSUInteger)lines mode:(NSLineBreakMode)mode
{
  return [self inkOf:[self drawnBy:[self layoutText:text width:width lines:lines mode:mode]]];
}

- (CGRect)inkOfString:(NSString *)string lines:(NSUInteger)lines
{
  return [self inkOfText:[self textWithString:string]
                   width:kENRMClampWidth
                   lines:lines
                    mode:NSLineBreakByTruncatingTail];
}

- (void)testACutAtALineBreakLooksLikeTheTextWithAnEllipsis
{
  for (NSString *lineBreak in @[ @"\n", @"\u2028" ]) {
    NSString *clamped = [NSString stringWithFormat:@"First%@Second%@Third", lineBreak, lineBreak];
    NSString *expected = [NSString stringWithFormat:@"First%@Second…", lineBreak];
    CGRect ink = [self inkOfString:clamped lines:2];
    CGRect expectedInk = [self inkOfString:expected lines:0];
    XCTAssertEqualWithAccuracy(CGRectGetMaxX(ink), CGRectGetMaxX(expectedInk), 1);
    XCTAssertEqualWithAccuracy(CGRectGetMaxY(ink), CGRectGetMaxY(expectedInk), 1);
  }
}

- (void)testAnEllipsisFollowsTheBaselineOffsetOfItsLine
{
  NSMutableAttributedString *clamped = [[self textWithString:@"First\nSecond"] mutableCopy];
  [clamped addAttribute:NSBaselineOffsetAttributeName value:@6 range:NSMakeRange(0, clamped.length)];
  NSMutableAttributedString *expected = [[self textWithString:@"First…"] mutableCopy];
  [expected addAttribute:NSBaselineOffsetAttributeName value:@6 range:NSMakeRange(0, expected.length)];
  UIImage *drawn = [self drawnBy:[self layoutText:clamped
                                            width:kENRMClampWidth
                                            lines:1
                                             mode:NSLineBreakByTruncatingTail]];
  UIImage *wanted = [self drawnBy:[self layoutText:expected
                                             width:kENRMClampWidth
                                             lines:0
                                              mode:NSLineBreakByWordWrapping]];
  // The dots alone: the right end of the line.
  CGFloat dotsX = CGRectGetMaxX([self inkOf:wanted]) - 10;
  CGRect (^dots)(UIImage *) = ^CGRect(UIImage *image) {
    CGImageRef part = CGImageCreateWithImageInRect(image.CGImage, CGRectMake(dotsX, 0, 40, image.size.height));
    CGRect ink = [self inkOf:[UIImage imageWithCGImage:part]];
    CGImageRelease(part);
    return ink;
  };
  XCTAssertEqualWithAccuracy(CGRectGetMinY(dots(drawn)), CGRectGetMinY(dots(wanted)), 1);
  XCTAssertEqualWithAccuracy(CGRectGetMaxY(dots(drawn)), CGRectGetMaxY(dots(wanted)), 1);
}

- (void)testNoEllipsisWhenNothingIsHidden
{
  CGRect ink = [self inkOfString:@"First\nSecond" lines:0];
  XCTAssertTrue(CGRectEqualToRect([self inkOfString:@"First\nSecond" lines:2], ink));
  XCTAssertTrue(CGRectEqualToRect([self inkOfString:@"First\nSecond\n \n" lines:2], ink), @"only blanks are hidden");
}

- (void)testClipCutsWithNoEllipsis
{
  NSAttributedString *text = [self textWithString:@"First\nSecond"];
  CGRect ink = [self inkOfText:text width:kENRMClampWidth lines:1 mode:NSLineBreakByClipping];
  XCTAssertTrue(CGRectEqualToRect(ink, [self inkOfString:@"First" lines:0]));
}

- (void)testAFullLineMakesRoomForTheEllipsis
{
  CGFloat width = ceil([self textWithString:@"A full line"].size.width);
  CGRect ink = [self inkOfText:[self textWithString:@"A full line\nSecond"]
                         width:width
                         lines:1
                          mode:NSLineBreakByTruncatingTail];
  XCTAssertLessThanOrEqual(CGRectGetMaxX(ink), width);
  XCTAssertFalse(CGRectEqualToRect(ink, [self inkOfString:@"A full line" lines:0]));
}

- (void)testARightToLeftLineEndsInItsEllipsisOnTheLeft
{
  NSString *hebrew = @"שלום עולם";
  CGRect plain = [self inkOfText:[self textWithString:hebrew direction:NSWritingDirectionRightToLeft]
                           width:kENRMClampWidth
                           lines:0
                            mode:NSLineBreakByWordWrapping];
  CGRect ink = [self inkOfText:[self textWithString:[hebrew stringByAppendingString:@"\nשנית"]
                                          direction:NSWritingDirectionRightToLeft]
                         width:kENRMClampWidth
                         lines:1
                          mode:NSLineBreakByTruncatingTail];
  XCTAssertLessThan(CGRectGetMinX(ink), CGRectGetMinX(plain) - 5);
  XCTAssertEqualWithAccuracy(CGRectGetMaxX(ink), CGRectGetMaxX(plain), 1);
}

/// `start`, an image `width` points wide as the renderer makes it, and a second line.
- (NSAttributedString *)textWithImageOfWidth:(CGFloat)width after:(NSString *)start
{
  NSTextAttachment *attachment = [[NSTextAttachment alloc] init];
  CGRect bounds = CGRectMake(0, 0, width, 10);
  attachment.bounds = bounds;
  attachment.image = [[[UIGraphicsImageRenderer alloc] initWithSize:bounds.size]
      imageWithActions:^(UIGraphicsImageRendererContext *context) { [context fillRect:bounds]; }];
  NSMutableAttributedString *text = [[self textWithString:start] mutableCopy];
  [text appendAttributedString:[NSAttributedString attributedStringWithAttachment:attachment]];
  [text appendAttributedString:[self textWithString:@"\nSecond"]];
  return text;
}

- (void)testAnEllipsisAfterAnImageLooksLikeTheTextBeforeIt
{
  TextViewLayoutManager *manager = [self layoutText:[self textWithImageOfWidth:20 after:@"A"]
                                              width:kENRMClampWidth
                                              lines:1
                                               mode:NSLineBreakByTruncatingTail];
  NSRange line;
  NSAttributedString *ellipsis = ENRMMissingClampEllipsis(manager, &line);
  XCTAssertEqualObjects([ellipsis attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL],
                        [UIFont systemFontOfSize:16]);
}

- (void)testAnImageThatFillsTheLineIsKept
{
  CGRect ink = [self inkOfText:[self textWithImageOfWidth:kENRMClampWidth after:@""]
                         width:kENRMClampWidth
                         lines:1
                          mode:NSLineBreakByTruncatingTail];
  XCTAssertEqualWithAccuracy(CGRectGetWidth(ink), kENRMClampWidth, 1);
}

- (void)testNoSpaceIsLeftBeforeTheEllipsis
{
  CGFloat width = ceil([self textWithString:@"Hello W"].size.width);
  CGRect ink = [self inkOfText:[self textWithString:@"Hello W\nSecond"]
                         width:width
                         lines:1
                          mode:NSLineBreakByTruncatingTail];
  XCTAssertEqualWithAccuracy(CGRectGetMaxX(ink), CGRectGetMaxX([self inkOfString:@"Hello…" lines:0]), 1);
}

// Streaming text draws a line in several passes, one for each run of a color.
- (void)testALineDrawnInPartsDrawsItsEllipsisOnce
{
  TextViewLayoutManager *manager = [self layoutText:[self textWithString:@"First\nSecond"]
                                              width:kENRMClampWidth
                                              lines:1
                                               mode:NSLineBreakByTruncatingTail];
  NSMutableArray<NSValue *> *glyphs = [NSMutableArray array];
  for (NSUInteger i = 0; i < manager.numberOfGlyphs; i++) {
    [glyphs addObject:[NSValue valueWithRange:NSMakeRange(i, 1)]];
  }
  XCTAssertEqualObjects(UIImagePNGRepresentation([self drawnBy:manager glyphRanges:glyphs]),
                        UIImagePNGRepresentation([self drawnBy:manager]));
}

// A view sized to its text must not cut letters to fit the ellipsis in.
- (void)testTheMeasuredWidthHoldsTheEllipsis
{
  StyleConfig *config = [[StyleConfig alloc] init];
  MarkdownASTNode *ast = [[[ENRMMarkdownParser alloc] init] parseMarkdown:@"- Item 1\n- Item 2\n- Item 3"
                                                                    flags:[ENRMMd4cFlags defaultFlags]
                                                                    isGFM:YES];
  NSAttributedString *text =
      ENRMRenderASTNodes(ast.children, config, NO, YES, 0, NSLineBreakStrategyStandard, 0).attributedText;
  CGFloat (^widthOf)(NSUInteger) = ^CGFloat(NSUInteger lines) {
    TextViewLayoutManager *manager = [self layoutText:text
                                                width:kENRMClampWidth
                                                lines:lines
                                                 mode:NSLineBreakByTruncatingTail];
    return ENRMContentWidth(manager, kENRMClampWidth, 0);
  };
  XCTAssertGreaterThan(widthOf(2), widthOf(0) + 5);
  XCTAssertLessThan(widthOf(2), kENRMClampWidth);
  XCTAssertEqual(widthOf(3), widthOf(0));
}

@end
