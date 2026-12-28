#import "../../ios/parser/ENRMMarkdownParser.h"
#import "../../ios/styles/StyleConfig.h"
#import "../../ios/utils/ENRMStreamingEffects.h"
#import "../../ios/utils/ENRMTextHitTest.h"
#import "../../ios/utils/ENRMTextRenderer.h"
#import "../../ios/utils/ENRMTextViewSetup.h"
#import "../../ios/utils/MarkdownAccessibilityElementBuilder.h"
#import "../../ios/utils/TextViewLayoutManager.h"
#import <XCTest/XCTest.h>

static const CGFloat kENRMClampWidth = 300;

/// A numberOfLines clamp that cuts the text at a line break ends in "…", as one that cuts a paragraph
/// in the middle does.
@protocol ENRMClampPillFrame
- (CGRect)pillFrameAtIndex:(NSUInteger)index;
@end

@protocol ENRMAccessibilityFrame
- (CGRect)frameForRange:(NSRange)range inTextView:(UITextView *)textView container:(id)container;
@end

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
  // By name: the class the app's own code sees, as the test bundle can link a second copy of it.
  TextViewLayoutManager *manager = [[NSClassFromString(@"TextViewLayoutManager") alloc] init];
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

- (UIGraphicsImageRendererFormat *)imageFormat
{
  UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
  format.scale = 1;
  return format;
}

- (UIImage *)drawnBy:(NSLayoutManager *)manager glyphRanges:(NSArray<NSValue *> *)ranges
{
  UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(kENRMClampWidth, 100)
                                                                             format:self.imageFormat];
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

- (NSAttributedString *)text:(NSAttributedString *)text alignedTo:(NSTextAlignment)alignment
{
  NSMutableAttributedString *aligned = [text mutableCopy];
  NSMutableParagraphStyle *style = [[text attribute:NSParagraphStyleAttributeName atIndex:0
                                       effectiveRange:NULL] mutableCopy]
                                       ?: [[NSMutableParagraphStyle alloc] init];
  style.alignment = alignment;
  [aligned addAttribute:NSParagraphStyleAttributeName value:style range:NSMakeRange(0, aligned.length)];
  return aligned;
}

- (void)testAnAlignedLineKeepsItsTextWhenTheEllipsisFits
{
  for (NSNumber *alignment in @[ @(NSTextAlignmentRight), @(NSTextAlignmentCenter) ]) {
    NSTextAlignment value = (NSTextAlignment)alignment.integerValue;
    CGRect ink = [self inkOfText:[self text:[self textWithString:@"First\nSecond"] alignedTo:value]
                           width:kENRMClampWidth
                           lines:1
                            mode:NSLineBreakByTruncatingTail];
    CGRect expected = [self inkOfText:[self text:[self textWithString:@"First…"] alignedTo:value]
                                width:kENRMClampWidth
                                lines:0
                                 mode:NSLineBreakByWordWrapping];
    XCTAssertEqualWithAccuracy(CGRectGetMinX(ink), CGRectGetMinX(expected), 1, @"alignment %@", alignment);
    XCTAssertEqualWithAccuracy(CGRectGetMaxX(ink), CGRectGetMaxX(expected), 1, @"alignment %@", alignment);
  }
}

/// The box around the background drawn behind `text`, whose every character has one.
- (CGRect)backgroundOf:(NSAttributedString *)text
                 width:(CGFloat)width
                 lines:(NSUInteger)lines
                  mode:(NSLineBreakMode)mode
                    in:(CGRect)part
{
  NSMutableAttributedString *highlighted = [text mutableCopy];
  [text.string enumerateSubstringsInRange:NSMakeRange(0, text.length)
                                  options:NSStringEnumerationByComposedCharacterSequences
                               usingBlock:^(NSString *character, NSRange range, NSRange enclosing, BOOL *stop) {
                                 if (![character isEqualToString:@"…"]) {
                                   [highlighted addAttribute:NSBackgroundColorAttributeName
                                                       value:UIColor.yellowColor
                                                       range:range];
                                 }
                               }];
  TextViewLayoutManager *manager = [self layoutText:highlighted width:width lines:lines mode:mode];
  UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(kENRMClampWidth, 100)
                                                                             format:self.imageFormat];
  UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
    CGContextClipToRect(context.CGContext, part);
    [manager drawBackgroundForGlyphRange:NSMakeRange(0, manager.numberOfGlyphs) atPoint:CGPointZero];
  }];
  return [self inkOf:image];
}

- (void)testABackgroundStaysBehindTheTextItBelongsTo
{
  CGFloat full = ceil([self textWithString:@"Hello World"].size.width);
  CGFloat hebrewFull = ceil([self textWithString:@"שלום עולם"].size.width);
  NSAttributedString * (^rtl)(NSString *) = ^(NSString *string) {
    return [self text:[self textWithString:string direction:NSWritingDirectionRightToLeft]
            alignedTo:NSTextAlignmentLeft];
  };
  NSAttributedString * (^ltr)(NSString *) =
      ^(NSString *string) { return [self text:[self textWithString:string] alignedTo:NSTextAlignmentRight]; };
  // The clamped text, the same with its "…" written out, and the width.
  NSArray<NSArray *> *cases = @[
    @[ ltr(@"First\nSecond"), ltr(@"First…"), @(kENRMClampWidth) ],
    @[ ltr(@"Hello World\nSecond"), ltr(@"Hello Wor…"), @(full) ],
    @[ rtl(@"שלום עולם\nשנית"), rtl(@"שלום עו…"), @(hebrewFull) ],
  ];
  CGRect everything = CGRectMake(0, 0, kENRMClampWidth, 100);
  for (NSArray *item in cases) {
    CGFloat width = [item[2] doubleValue];
    CGRect drawn = [self backgroundOf:item[0] width:width lines:1 mode:NSLineBreakByTruncatingTail in:everything];
    CGRect wanted = [self backgroundOf:item[1] width:width + 5 lines:0 mode:NSLineBreakByWordWrapping in:everything];
    if (width == kENRMClampWidth) {
      XCTAssertEqualWithAccuracy(CGRectGetMaxX(drawn), CGRectGetMaxX(wanted) - 5, 1);
    }
    XCTAssertEqualWithAccuracy(CGRectGetWidth(drawn), CGRectGetWidth(wanted), 1, @"%@", [item[0] string]);
    XCTAssertLessThanOrEqual(CGRectGetMaxX(drawn), width);
  }
}

- (void)testOnlyTheLastLineMovesForTheEllipsis
{
  NSAttributedString *text = [self text:[self textWithString:@"First\nFirst\nThird"] alignedTo:NSTextAlignmentRight];
  CGFloat lineHeight = [self textWithString:@"First"].size.height;
  CGRect (^line)(CGFloat) = ^CGRect(CGFloat top) {
    return [self backgroundOf:text
                        width:kENRMClampWidth
                        lines:2
                         mode:NSLineBreakByTruncatingTail
                           in:CGRectMake(0, top + 4, kENRMClampWidth, lineHeight - 8)];
  };
  XCTAssertEqualWithAccuracy(CGRectGetMaxX(line(0)), kENRMClampWidth, 1);
  XCTAssertLessThan(CGRectGetMaxX(line(lineHeight)), kENRMClampWidth - 5);
}

- (void)testANaturalRightToLeftLineEndsInItsEllipsisOnTheLeft
{
  NSString *hebrew = @"שלום עולם";
  UIImage *wanted = [self drawnBy:[self layoutText:[self textWithString:[hebrew stringByAppendingString:@"…"]
                                                              direction:NSWritingDirectionNatural]
                                             width:kENRMClampWidth
                                             lines:0
                                              mode:NSLineBreakByWordWrapping]];
  UIImage *drawn = [self drawnBy:[self layoutText:[self textWithString:[hebrew stringByAppendingString:@"\nשנית"]
                                                             direction:NSWritingDirectionNatural]
                                            width:kENRMClampWidth
                                            lines:1
                                             mode:NSLineBreakByTruncatingTail]];
  // The left end of the line: low dots, or tall letters.
  CGRect (^leftEnd)(UIImage *) = ^CGRect(UIImage *image) {
    CGFloat start = CGRectGetMinX([self inkOf:image]);
    CGImageRef part = CGImageCreateWithImageInRect(image.CGImage, CGRectMake(start, 0, 8, image.size.height));
    CGRect ink = [self inkOf:[UIImage imageWithCGImage:part]];
    CGImageRelease(part);
    return ink;
  };
  XCTAssertEqualWithAccuracy(CGRectGetMinX([self inkOf:drawn]), CGRectGetMinX([self inkOf:wanted]), 1);
  XCTAssertEqualWithAccuracy(CGRectGetMaxX([self inkOf:drawn]), CGRectGetMaxX([self inkOf:wanted]), 1);
  XCTAssertEqualWithAccuracy(CGRectGetHeight(leftEnd(drawn)), CGRectGetHeight(leftEnd(wanted)), 1);
}

- (void)testATrimmedLineGivesItsEllipsisTheLookOfTheTextThatIsLeft
{
  NSMutableAttributedString *text = [[self textWithString:@"Hello W\nSecond"] mutableCopy];
  [text addAttribute:NSForegroundColorAttributeName value:UIColor.redColor range:NSMakeRange(6, 1)];
  CGFloat width = ceil([self textWithString:@"Hello W"].size.width);
  NSMutableAttributedString *plain = [[self textWithString:@"Hello W\nSecond"] mutableCopy];
  UIImage *drawn = [self drawnBy:[self layoutText:text width:width lines:1 mode:NSLineBreakByTruncatingTail]];
  UIImage *wanted = [self drawnBy:[self layoutText:plain width:width lines:1 mode:NSLineBreakByTruncatingTail]];
  XCTAssertEqualObjects(UIImagePNGRepresentation(drawn), UIImagePNGRepresentation(wanted));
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

/// Where a background behind the characters in `range` of the clamped `text` is drawn.
- (CGRect)drawnRectOf:(NSRange)range in:(NSAttributedString *)text width:(CGFloat)width
{
  NSMutableAttributedString *marked = [text mutableCopy];
  [marked addAttribute:NSBackgroundColorAttributeName value:UIColor.yellowColor range:range];
  TextViewLayoutManager *manager = [self layoutText:marked width:width lines:1 mode:NSLineBreakByTruncatingTail];
  UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(kENRMClampWidth, 100)
                                                                             format:self.imageFormat];
  return [self inkOf:[renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
                 [manager drawBackgroundForGlyphRange:NSMakeRange(0, manager.numberOfGlyphs) atPoint:CGPointZero];
               }]];
}

- (void)testATapFindsTheTextOfAnAlignedLineWhereItIsDrawn
{
  NSRange link = NSMakeRange(7, 1);
  for (NSNumber *alignment in @[ @(NSTextAlignmentRight), @(NSTextAlignmentCenter) ]) {
    NSAttributedString *text = [self text:[self textWithString:@"prefix i suffix\nSecond"]
                                alignedTo:(NSTextAlignment)alignment.integerValue];
    CGRect drawn = [self drawnRectOf:link in:text width:kENRMClampWidth];
    TextViewLayoutManager *manager = [self layoutText:text
                                                width:kENRMClampWidth
                                                lines:1
                                                 mode:NSLineBreakByTruncatingTail];
    UITextView *view = [[UITextView alloc] initWithFrame:CGRectMake(0, 0, kENRMClampWidth, 100)
                                           textContainer:manager.textContainers.firstObject];
    view.textContainerInset = UIEdgeInsetsMake(10, 0, 0, 0);
    CGPoint tap = CGPointMake(CGRectGetMidX(drawn), CGRectGetMidY(drawn) + 10);
    XCTAssertEqual(ENRMCharacterIndexAtPoint(view, tap), link.location);
  }
}

- (void)testADrawnRectCoversTheTextThatIsLeft
{
  CGFloat full = ceil([self textWithString:@"Hello World"].size.width);
  NSRange last = NSMakeRange(6, 5);
  for (NSNumber *width in @[ @(kENRMClampWidth), @(full) ]) {
    NSAttributedString *text = [self text:[self textWithString:@"Hello World\nSecond"] alignedTo:NSTextAlignmentRight];
    CGRect drawn = [self drawnRectOf:last in:text width:width.doubleValue];
    TextViewLayoutManager *manager = [self layoutText:text
                                                width:width.doubleValue
                                                lines:1
                                                 mode:NSLineBreakByTruncatingTail];
    NSRange glyphs = [manager glyphRangeForCharacterRange:last actualCharacterRange:NULL];
    CGRect rect = ENRMDrawnRect(manager, [manager boundingRectForGlyphRange:glyphs
                                                            inTextContainer:manager.textContainers.firstObject]);
    XCTAssertEqualWithAccuracy(CGRectGetMinX(rect), CGRectGetMinX(drawn), 1);
    XCTAssertEqualWithAccuracy(CGRectGetMaxX(rect), CGRectGetMaxX(drawn), 1);
  }
}

- (void)testAFadingImageOfAnAlignedLineIsDrawnWhole
{
  NSAttributedString *text = [self text:[self textWithImageOfWidth:20 after:@""] alignedTo:NSTextAlignmentRight];
  TextViewLayoutManager *manager = [self layoutText:text
                                              width:kENRMClampWidth
                                              lines:1
                                               mode:NSLineBreakByTruncatingTail];
  UITextView *view = [[UITextView alloc] initWithFrame:CGRectMake(0, 0, kENRMClampWidth, 100)
                                         textContainer:manager.textContainers.firstObject];
  view.textContainerInset = UIEdgeInsetsZero;
  ENRMStreamingEffects *effects = [[ENRMStreamingEffects alloc] init];
  [effects configureType:ENRMStreamingEffectFade duration:1000 length:0 startColor:nil endColor:nil];
  [effects noteArrivalIn:text.string from:0 to:text.length at:CACurrentMediaTime() - 500];
  CGFloat opacity = [effects objectOpacityAtIndex:0 time:CACurrentMediaTime()];
  XCTAssertTrue(opacity > 0 && opacity < 1);
  UIView *tile = [[NSClassFromString(@"ENRMTextTileView") alloc] initWithFrame:view.bounds];
  [tile setValue:view forKey:@"textView"];
  [tile setValue:effects forKey:@"effects"];
  [view addSubview:tile];
  UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:view.bounds.size
                                                                             format:self.imageFormat];
  CGRect ink = [self
      inkOf:[renderer imageWithActions:^(UIGraphicsImageRendererContext *context) { [tile drawRect:tile.bounds]; }]];
  XCTAssertEqualWithAccuracy(CGRectGetWidth(ink), 20, 1);
  CGRect drawn = [self drawnRectOf:NSMakeRange(0, 1) in:text width:kENRMClampWidth];
  XCTAssertEqualWithAccuracy(CGRectGetMaxX(ink), CGRectGetMaxX(drawn), 1);
  XCTAssertLessThan(CGRectGetMaxX(ink), kENRMClampWidth - 5);
}

- (void)testAPillFrameFollowsThePillAndIsEmptyWithoutIt
{
  NSAttributedString *text = [self text:[self textWithImageOfWidth:20 after:@"AB"] alignedTo:NSTextAlignmentRight];
  CGFloat full = ceil([self textWithString:@"AB"].size.width) + 20;
  for (NSNumber *width in @[ @(kENRMClampWidth), @(full) ]) {
    TextViewLayoutManager *manager = [self layoutText:text
                                                width:width.doubleValue
                                                lines:1
                                                 mode:NSLineBreakByTruncatingTail];
    UITextView *view =
        [[NSClassFromString(@"ENRMMarkdownTextView") alloc] initWithFrame:CGRectMake(0, 0, width.doubleValue, 100)
                                                            textContainer:manager.textContainers.firstObject];
    view.textContainerInset = UIEdgeInsetsZero;
    CGRect frame = [(id<ENRMClampPillFrame>)view pillFrameAtIndex:2];
    if (width.doubleValue == full) {
      XCTAssertEqual(CGRectGetWidth(frame), 0);
    } else {
      CGRect drawn = [self drawnRectOf:NSMakeRange(2, 1) in:text width:kENRMClampWidth];
      XCTAssertEqualWithAccuracy(CGRectGetMinX(frame), CGRectGetMinX(drawn), 1);
      XCTAssertEqualWithAccuracy(CGRectGetWidth(frame), 20, 1);
    }
  }
}

- (void)testOnlyRectsOnTheLastLineOfAClampMove
{
  NSAttributedString *text = [self text:[self textWithString:@"First\nFirst\nThird"] alignedTo:NSTextAlignmentRight];
  TextViewLayoutManager *manager = [self layoutText:text
                                              width:kENRMClampWidth
                                              lines:2
                                               mode:NSLineBreakByTruncatingTail];
  CGRect (^lineOf)(NSUInteger) = ^CGRect(NSUInteger character) {
    return [manager boundingRectForGlyphRange:NSMakeRange([manager glyphIndexForCharacterAtIndex:character], 5)
                              inTextContainer:manager.textContainers.firstObject];
  };
  XCTAssertTrue(CGRectEqualToRect(ENRMDrawnRect(manager, lineOf(0)), lineOf(0)));
  XCTAssertLessThan(CGRectGetMinX(ENRMDrawnRect(manager, lineOf(6))), CGRectGetMinX(lineOf(6)) - 5);
  CGRect empty = CGRectMake(0, CGRectGetMidY(lineOf(6)), 0, 0);
  XCTAssertTrue(CGRectEqualToRect(ENRMDrawnRect(manager, empty), empty));
}

- (void)testAnAccessibilityFrameCoversTheTextWhereItIsDrawn
{
  for (NSString *string in @[ @"MMMM\nHidden", @"i\u2028MMMM\nHidden" ]) {
    for (NSNumber *alignment in @[ @(NSTextAlignmentRight), @(NSTextAlignmentCenter) ]) {
      NSAttributedString *text = [self text:[self textWithString:string]
                                  alignedTo:(NSTextAlignment)alignment.integerValue];
      NSUInteger lines = [string hasPrefix:@"i"] ? 2 : 1;
      TextViewLayoutManager *manager = [self layoutText:text
                                                  width:kENRMClampWidth
                                                  lines:lines
                                                   mode:NSLineBreakByTruncatingTail];
      CGRect ink = [self inkOf:[self drawnBy:manager]];
      XCTAssertFalse(CGRectIsNull(ink));
      // The frame is that of the text, without the "…" after it.
      ink.size.width -= [self textWithString:@"…"].size.width;
      UITextView *view = [[UITextView alloc] initWithFrame:CGRectMake(0, 0, kENRMClampWidth, 100)
                                             textContainer:manager.textContainers.firstObject];
      view.textContainerInset = UIEdgeInsetsZero;
      AccessibilityInfo *info = nil;
      ENRMAccessibilityLabels *labels = nil;
      NSArray<UIAccessibilityElement *> *elements =
          [NSClassFromString(@"MarkdownAccessibilityElementBuilder") buildElementsForTextView:view
                                                                                         info:info
                                                                                       labels:labels
                                                                                    container:view];
      CGRect frame = elements.firstObject.accessibilityFrameInContainerSpace;
      XCTAssertTrue(CGRectContainsRect(frame, ink), @"%@, alignment %@: %@ in %@", string, alignment,
                    NSStringFromCGRect(ink), NSStringFromCGRect(frame));
    }
  }
}

- (void)testAnAccessibilityFrameOfTextTheEllipsisReplacesIsThatOfTheEllipsis
{
  CGFloat ellipsisWidth = [self textWithString:@"…"].size.width;
  for (NSString *line in @[ @"MMMMMM", @"שלום שלום", @"MMM שלום" ]) {
    BOOL isRTL = ![line hasPrefix:@"M"];
    // A short line above, then a full one: the "…" replaces at least its last character.
    NSString *shown = [NSString stringWithFormat:@"%@\n%@", [line substringToIndex:1], line];
    NSAttributedString *text =
        [self textWithString:[shown stringByAppendingString:@"\nHidden"]
                   direction:isRTL ? NSWritingDirectionRightToLeft : NSWritingDirectionLeftToRight];
    CGFloat width = ceil([self textWithString:line].size.width);
    TextViewLayoutManager *manager = [self layoutText:text width:width lines:2 mode:NSLineBreakByTruncatingTail];
    CGRect ink = [self inkOf:[self drawnBy:manager]];
    XCTAssertFalse(CGRectIsNull(ink));
    // The dots end the drawing on the baseline of the second line.
    CGFloat dotsWidth = ellipsisWidth - 3;
    CGRect dots =
        CGRectMake(isRTL ? CGRectGetMinX(ink) : CGRectGetMaxX(ink) - dotsWidth, CGRectGetMaxY(ink) - 1, dotsWidth, 1);
    UITextView *view = [[UITextView alloc] initWithFrame:CGRectMake(0, 0, width, 100)
                                           textContainer:manager.textContainers.firstObject];
    view.textContainerInset = UIEdgeInsetsZero;
    id<ENRMAccessibilityFrame> builder = (id)NSClassFromString(@"MarkdownAccessibilityElementBuilder");
    CGRect frame = [builder frameForRange:NSMakeRange(shown.length - 1, 1) inTextView:view container:view];
    XCTAssertTrue(CGRectContainsRect(frame, dots), @"%@: %@ in %@", line, NSStringFromCGRect(dots),
                  NSStringFromCGRect(frame));
    CGFloat padding = 4;
    XCTAssertEqualWithAccuracy(CGRectGetWidth(frame), ellipsisWidth + padding, 2);
  }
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
