#import <UIKit/UIKit.h>
#import <XCTest/XCTest.h>

#import "ENRMFeatureFlags.h"

#if ENRICHED_MARKDOWN_MATH

#import "ENRMMathContainerView.h"
#import "ENRMMathInlineAttachmentShared.h"

// A formula is parsed once for every text and math block showing it in the same size and color, and an
// inline formula is drawn into its image once for every attachment showing it, rather than each time
// TextKit draws the text around it. What is shown stays the same.
@interface ENRMMathCacheTests : XCTestCase
@end

@implementation ENRMMathCacheTests

- (void)setUp
{
  [super setUp];
  [self clearCaches];
}

- (void)tearDown
{
  [self clearCaches];
  [super tearDown];
}

- (void)clearCaches
{
  // Through the library's own copy: the test bundle links another, whose caches the library doesn't use.
  [ENRMMathInlineAttachment clearMathCachesForTesting];
}

- (ENRMMathInlineAttachment *)mathCacheAttachment:(NSString *)latex size:(CGFloat)size color:(UIColor *)color
{
  ENRMMathInlineAttachment *attachment = [[ENRMMathInlineAttachment alloc] init];
  attachment.latex = latex;
  attachment.fontSize = size;
  attachment.mathTextColor = color;
  return attachment;
}

- (id)mathCacheParsed:(ENRMMathInlineAttachment *)attachment
{
  (void)attachment.boxHeight;
  return [attachment valueForKey:@"_renderResult"];
}

- (UIImage *)mathCacheImage:(ENRMMathInlineAttachment *)attachment
{
  return [attachment imageForBounds:CGRectZero textContainer:nil characterIndex:0];
}

- (void)testAFormulaIsParsedOnceForEveryAttachmentShowingIt
{
  id first = [self mathCacheParsed:[self mathCacheAttachment:@"\\frac{a}{b}" size:16 color:UIColor.blackColor]];
  id second = [self mathCacheParsed:[self mathCacheAttachment:@"\\frac{a}{b}" size:16 color:UIColor.blackColor]];

  XCTAssertNotNil(first);
  XCTAssertTrue(first == second);
  // Another size, color or formula is parsed for itself.
  XCTAssertFalse(first == [self mathCacheParsed:[self mathCacheAttachment:@"\\frac{a}{b}"
                                                                     size:20
                                                                    color:UIColor.blackColor]]);
  XCTAssertFalse(first == [self mathCacheParsed:[self mathCacheAttachment:@"\\frac{a}{b}"
                                                                     size:16
                                                                    color:UIColor.redColor]]);
  XCTAssertFalse(first == [self mathCacheParsed:[self mathCacheAttachment:@"\\frac{a}{c}"
                                                                     size:16
                                                                    color:UIColor.blackColor]]);
}

// Inline and display style lay a formula out differently (a fraction's size, limits above a sum).
- (void)testAFormulaIsParsedForEachModeItIsShownIn
{
  ENRMMathInlineAttachment *inlineAttachment = [self mathCacheAttachment:@"\\sum_{k=1}^{n} \\frac{1}{k}"
                                                                    size:16
                                                                   color:UIColor.blackColor];
  ENRMMathInlineAttachment *displayAttachment = [self mathCacheAttachment:@"\\sum_{k=1}^{n} \\frac{1}{k}"
                                                                     size:16
                                                                    color:UIColor.blackColor];
  displayAttachment.displayMode = YES;
  id inlineParsed = [self mathCacheParsed:inlineAttachment];
  id displayParsed = [self mathCacheParsed:displayAttachment];
  XCTAssertNotNil(inlineParsed);
  XCTAssertNotNil(displayParsed);
  XCTAssertFalse(inlineParsed == displayParsed);
  XCTAssertNotEqual([[inlineParsed valueForKey:@"totalHeight"] doubleValue],
                    [[displayParsed valueForKey:@"totalHeight"] doubleValue]);
}

// The parsed formulas are dropped on a memory warning, also when no inline formula was ever drawn into
// an image (a document with only math blocks).
- (void)testParsedFormulasAreKeptUntilTheAppIsAskedToFreeMemory
{
  id before = [self mathCacheParsed:[self mathCacheAttachment:@"a^2+b^2" size:16 color:UIColor.blackColor]];
  XCTAssertTrue(before == [self mathCacheParsed:[self mathCacheAttachment:@"a^2+b^2"
                                                                     size:16
                                                                    color:UIColor.blackColor]]);

  [[NSNotificationCenter defaultCenter] postNotificationName:UIApplicationDidReceiveMemoryWarningNotification
                                                      object:nil];

  id after = [self mathCacheParsed:[self mathCacheAttachment:@"a^2+b^2" size:16 color:UIColor.blackColor]];
  XCTAssertNotNil(after);
  XCTAssertFalse(before == after);
}

- (void)testAFormulaThatFailsToParseIsReportedByEveryAttachmentShowingIt
{
  NSMutableArray<NSString *> *reports = [NSMutableArray array];
  for (int i = 0; i < 2; i++) {
    ENRMMathInlineAttachment *attachment = [self mathCacheAttachment:@"\\frac{a" size:16 color:UIColor.blackColor];
    attachment.onLatexError = ^(NSString *latex, NSString *message, BOOL displayMode) {
      XCTAssertTrue(message.length > 0);
      [reports addObject:latex];
    };
    XCTAssertGreaterThan(attachment.boxHeight, 0);
    // Shown as its source.
    XCTAssertNotNil([self mathCacheImage:attachment]);
  }
  XCTAssertEqualObjects(reports, (@[ @"\\frac{a", @"\\frac{a" ]));
}

- (void)testADynamicColorIsParsedForTheAppearanceItIsShownIn
{
  UIColor *color = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
    return traits.userInterfaceStyle == UIUserInterfaceStyleDark ? UIColor.whiteColor : UIColor.blackColor;
  }];
  __block id light, lightAgain, dark;
  [[UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleLight]
      performAsCurrentTraitCollection:^{
        light = [self mathCacheParsed:[self mathCacheAttachment:@"x^2" size:16 color:color]];
        lightAgain = [self mathCacheParsed:[self mathCacheAttachment:@"x^2" size:16 color:color]];
      }];
  [[UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleDark] performAsCurrentTraitCollection:^{
    dark = [self mathCacheParsed:[self mathCacheAttachment:@"x^2" size:16 color:color]];
  }];

  XCTAssertTrue(light == lightAgain);
  XCTAssertFalse(light == dark);
}

- (void)testAttachmentsShowingAFormulaShareItsImageAndItIsTheImageDrawnWithoutTheCache
{
  UIImage *first = [self mathCacheImage:[self mathCacheAttachment:@"\\sum_{k=1}^{n} k^2"
                                                             size:16
                                                            color:UIColor.blackColor]];
  UIImage *second = [self mathCacheImage:[self mathCacheAttachment:@"\\sum_{k=1}^{n} k^2"
                                                              size:16
                                                             color:UIColor.blackColor]];
  XCTAssertNotNil(first);
  XCTAssertTrue(first == second);

  [self clearCaches];
  UIImage *fresh = [self mathCacheImage:[self mathCacheAttachment:@"\\sum_{k=1}^{n} k^2"
                                                             size:16
                                                            color:UIColor.blackColor]];
  XCTAssertFalse(first == fresh);
  XCTAssertEqual(first.scale, fresh.scale);
  XCTAssertTrue(CGSizeEqualToSize(first.size, fresh.size));
  XCTAssertEqualObjects(UIImagePNGRepresentation(first), UIImagePNGRepresentation(fresh));
}

- (void)testImagesAreKeptUntilTheAppIsAskedToFreeMemory
{
  ENRMMathInlineAttachment *attachment = [self mathCacheAttachment:@"e^{i\\pi}" size:16 color:UIColor.blackColor];
  UIImage *before = [self mathCacheImage:attachment];
  XCTAssertTrue(before == [self mathCacheImage:attachment]);

  [[NSNotificationCenter defaultCenter] postNotificationName:UIApplicationDidReceiveMemoryWarningNotification
                                                      object:nil];

  UIImage *after = [self mathCacheImage:attachment];
  XCTAssertFalse(before == after);
  XCTAssertEqualObjects(UIImagePNGRepresentation(before), UIImagePNGRepresentation(after));
  // The parsed formulas go with them.
  XCTAssertFalse([self mathCacheParsed:attachment] ==
                 [self mathCacheParsed:[self mathCacheAttachment:@"e^{i\\pi}" size:16 color:UIColor.blackColor]]);
}

- (void)testAColorWithoutComponentsIsParsedEachTime
{
  UIImage *pattern = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(2, 2)]
      imageWithActions:^(UIGraphicsImageRendererContext *context) { [context fillRect:CGRectMake(0, 0, 1, 1)]; }];
  UIColor *color = [UIColor colorWithPatternImage:pattern];

  id first = [self mathCacheParsed:[self mathCacheAttachment:@"x" size:16 color:color]];
  id second = [self mathCacheParsed:[self mathCacheAttachment:@"x" size:16 color:color]];

  XCTAssertNotNil(first);
  XCTAssertFalse(first == second);
}

- (void)testTheSourceShownForAFormulaThatFailsToParseIsDrawnForItsAttachment
{
  ENRMMathInlineAttachment *first = [self mathCacheAttachment:@"\\frac{a" size:16 color:UIColor.blackColor];
  ENRMMathInlineAttachment *second = [self mathCacheAttachment:@"\\frac{a" size:16 color:UIColor.blackColor];
  XCTAssertNil([self mathCacheParsed:first]);
  XCTAssertFalse([self mathCacheImage:first] == [self mathCacheImage:second]);
}

- (ENRMMathContainerView *)mathCacheBlock:(NSString *)latex reports:(NSMutableArray<NSString *> *)reports
{
  StyleConfig *config = [[StyleConfig alloc] init];
  config.mathFontSize = 20;
  config.mathColor = UIColor.blackColor;
  ENRMMathContainerView *view = [[ENRMMathContainerView alloc] initWithConfig:config];
  view.onLatexError = ^(NSString *source, NSString *message, BOOL displayMode) {
    XCTAssertTrue(displayMode);
    [reports addObject:source];
  };
  // Measured, then shown: as a math block is mounted.
  XCTAssertGreaterThan([ENRMMathContainerView measureHeightForLatex:latex config:config maxWidth:300], 0);
  [view applyLatex:latex];
  return view;
}

- (void)testAMathBlockIsParsedOnceForItsMeasureAndEveryViewShowingIt
{
  NSMutableArray<NSString *> *reports = [NSMutableArray array];
  id first = [[self mathCacheBlock:@"\\int_0^1 x\\,dx" reports:reports] valueForKeyPath:@"mathView.renderResult"];
  id second = [[self mathCacheBlock:@"\\int_0^1 x\\,dx" reports:reports] valueForKeyPath:@"mathView.renderResult"];

  XCTAssertNotNil(first);
  XCTAssertTrue(first == second);
  XCTAssertEqual(reports.count, 0u);
}

- (void)testAMathBlockThatFailsToParseIsReportedByEveryViewShowingIt
{
  NSMutableArray<NSString *> *reports = [NSMutableArray array];
  [self mathCacheBlock:@"\\frac{a" reports:reports];
  [self mathCacheBlock:@"\\frac{a" reports:reports];
  XCTAssertEqualObjects(reports, (@[ @"\\frac{a", @"\\frac{a" ]));
}

@end

#endif
