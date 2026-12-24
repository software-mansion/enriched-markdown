#import "../../ios/styles/StyleConfig.h"
#import "../../ios/utils/CodeBackground.h"
#import <XCTest/XCTest.h>

static const CGFloat kContainerWidth = 300;
static const CGFloat kLineHeight = 40;

@interface ENRMCodeBackgroundRTLTests : XCTestCase
@end

@implementation ENRMCodeBackgroundRTLTests {
  // NSLayoutManager holds its storage weakly.
  NSTextStorage *_storage;
}

static BOOL ENRMIsMagenta(const uint8_t *pixel)
{
  return pixel[0] > 200 && pixel[1] < 60 && pixel[2] > 200;
}

// A right-to-left paragraph of prose followed by an inline code run long enough to wrap onto a
// second line, drawn through CodeBackground at 1x so a pixel is a point.
- (void)drawWrappedCodeRunWithLayoutManager:(NSLayoutManager **)outLayoutManager
                                  codeRange:(NSRange *)outCodeRange
                                     pixels:(NSData **)outPixels
{
  NSString *prose = @"نص عربي طويل قبل ";
  NSString *code = @"كود طويل جدا يمتد عبر عدة اسطر من النص هنا";
  NSString *tail = @" ونص بعده";

  NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
  paragraph.baseWritingDirection = NSWritingDirectionRightToLeft;
  paragraph.minimumLineHeight = kLineHeight;
  paragraph.maximumLineHeight = kLineHeight;

  NSDictionary *attributes = @{
    NSFontAttributeName : [UIFont systemFontOfSize:18],
    NSParagraphStyleAttributeName : paragraph,
  };
  NSMutableAttributedString *text =
      [[NSMutableAttributedString alloc] initWithString:[@[ prose, code, tail ] componentsJoinedByString:@""]
                                             attributes:attributes];
  NSRange codeRange = NSMakeRange(prose.length, code.length);
  [text addAttribute:CodeAttributeName value:@YES range:codeRange];

  NSTextStorage *storage = [[NSTextStorage alloc] initWithAttributedString:text];
  _storage = storage;
  NSLayoutManager *layoutManager = [[NSLayoutManager alloc] init];
  NSTextContainer *container = [[NSTextContainer alloc] initWithSize:CGSizeMake(kContainerWidth, CGFLOAT_MAX)];
  container.lineFragmentPadding = 0;
  [layoutManager addTextContainer:container];
  [storage addLayoutManager:layoutManager];
  [layoutManager ensureLayoutForTextContainer:container];

  StyleConfig *config = [[StyleConfig alloc] init];
  [config setCodeBackgroundColor:[UIColor colorWithRed:1 green:0 blue:1 alpha:1]];
  CodeBackground *background = [[CodeBackground alloc] initWithConfig:config];

  CGSize size = CGSizeMake(kContainerWidth, kLineHeight * 3);
  UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
  format.scale = 1;
  UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
  UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
    [[UIColor whiteColor] setFill];
    UIRectFill(CGRectMake(0, 0, size.width, size.height));
    [background drawBackgroundsForGlyphRange:[layoutManager glyphRangeForTextContainer:container]
                               layoutManager:layoutManager
                               textContainer:container
                                     atPoint:CGPointZero];
  }];

  size_t width = (size_t)size.width, height = (size_t)size.height;
  NSMutableData *pixels = [NSMutableData dataWithLength:width * height * 4];
  CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
  CGContextRef bitmap = CGBitmapContextCreate(pixels.mutableBytes, width, height, 8, width * 4, colorSpace,
                                              kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
  CGContextDrawImage(bitmap, CGRectMake(0, 0, width, height), image.CGImage);
  CGContextRelease(bitmap);
  CGColorSpaceRelease(colorSpace);

  *outLayoutManager = layoutManager;
  *outCodeRange = codeRange;
  *outPixels = pixels;
}

- (BOOL)pixelsMagenta:(NSData *)pixels atX:(NSInteger)x y:(NSInteger)y
{
  const uint8_t *bytes = (const uint8_t *)pixels.bytes;
  return ENRMIsMagenta(bytes + ((size_t)y * (size_t)kContainerWidth + (size_t)x) * 4);
}

- (void)testWrappedRunInRightToLeftTextIsClosedOnTheRightOfTheFirstLineAndTheLeftOfTheLast
{
  NSLayoutManager *layoutManager = nil;
  NSRange codeRange = NSMakeRange(0, 0);
  NSData *pixels = nil;
  [self drawWrappedCodeRunWithLayoutManager:&layoutManager codeRange:&codeRange pixels:&pixels];

  NSRange codeGlyphs = [layoutManager glyphRangeForCharacterRange:codeRange actualCharacterRange:NULL];
  NSMutableArray<NSValue *> *lines = [NSMutableArray array];
  NSMutableArray<NSValue *> *codeGlyphsOnLine = [NSMutableArray array];
  [layoutManager
      enumerateLineFragmentsForGlyphRange:codeGlyphs
                               usingBlock:^(CGRect rect, CGRect usedRect, NSTextContainer *tc, NSRange lineRange,
                                            BOOL *stop) {
                                 [lines addObject:[NSValue valueWithCGRect:rect]];
                                 [codeGlyphsOnLine
                                     addObject:[NSValue valueWithRange:NSIntersectionRange(lineRange, codeGlyphs)]];
                               }];
  XCTAssertEqual(lines.count, 2u, @"the code run should wrap onto two lines");
  if (lines.count != 2) {
    return;
  }
  NSInteger firstLineY = (NSInteger)CGRectGetMidY(lines[0].CGRectValue);
  NSInteger lastLineY = (NSInteger)CGRectGetMidY(lines[1].CGRectValue);

  // The prose before the code sits at the right end of the first line; the run must not be
  // drawn under it.
  XCTAssertFalse([self pixelsMagenta:pixels atX:(NSInteger)kContainerWidth - 2 y:firstLineY],
                 @"the first fragment's box reaches into the prose at the line start");

  // The run ends at the left of the last line, where it is closed and padded off the text.
  CGRect textRect = [layoutManager boundingRectForGlyphRange:codeGlyphsOnLine[1].rangeValue
                                             inTextContainer:layoutManager.textContainers.firstObject];
  NSInteger boxLeft = -1;
  for (NSInteger x = 0; x < (NSInteger)kContainerWidth; x++) {
    if ([self pixelsMagenta:pixels atX:x y:lastLineY]) {
      boxLeft = x;
      break;
    }
  }
  XCTAssertGreaterThanOrEqual(boxLeft, 0);
  XCTAssertLessThanOrEqual(boxLeft, (NSInteger)floor(CGRectGetMinX(textRect) - 1.5),
                           @"the closed left end should stand off the text");
}

@end
