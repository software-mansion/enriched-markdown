#import "../../ios/input/ENRMBlockStore.h"
#import "../../ios/input/ENRMClipboardCoordinator.h"
#import "../../ios/input/ENRMDetectorPipeline.h"
#import "../../ios/input/ENRMEditPipeline.h"
#import "../../ios/input/ENRMFormattingRange.h"
#import "../../ios/input/ENRMFormattingStore.h"
#import "../../ios/input/ENRMInputFormatter.h"
#import "../../ios/input/ENRMInputParser.h"
#import "../../ios/input/ENRMMarkdownSerializer.h"
#import <XCTest/XCTest.h>

@interface ENRMInputImageStoreTests : XCTestCase <ENRMEditPipelineHost>
@end

@implementation ENRMInputImageStoreTests {
  ENRMFormattingStore *_store;
  NSTextStorage *_editedText;
}

- (void)setUp
{
  [super setUp];
  _store = [[ENRMFormattingStore alloc] init];
  _editedText = [[NSTextStorage alloc] init];
}

- (NSString *)plainText
{
  return _editedText.string;
}

- (NSTextStorage *)textStorage
{
  return _editedText;
}

- (ENRMEditPipeline *)editPipeline
{
  return [[ENRMEditPipeline alloc] initWithFormattingStore:_store
                                                blockStore:[[ENRMBlockStore alloc] init]
                                                 formatter:[[ENRMInputFormatter alloc] init]
                                          detectorPipeline:[[ENRMDetectorPipeline alloc] init]
                                                      host:self];
}

- (NSString *)placeholder
{
  return [NSString stringWithCharacters:&kENRMImagePlaceholder length:1];
}

- (NSString *)textWithImageBetween:(NSString *)before and:(NSString *)after
{
  return [NSString stringWithFormat:@"%@%@%@", before, [self placeholder], after];
}

- (void)addImageAt:(NSUInteger)location url:(NSString *)url alt:(NSString *)alt
{
  [_store addRange:[ENRMFormattingRange imageRangeAtLocation:location url:url alt:alt]];
}

- (NSArray<ENRMFormattingRange *> *)images
{
  return [_store rangesOfType:ENRMInputStyleTypeImage];
}

- (NSArray *)imageFixtureCases
{
  NSString *packageRoot = [[[@(__FILE__) stringByDeletingLastPathComponent] stringByDeletingLastPathComponent]
      stringByDeletingLastPathComponent];
  NSString *path = [[packageRoot stringByDeletingLastPathComponent]
      stringByAppendingPathComponent:@"core/cpp/tests/fixtures/input/images.json"];
  NSData *data = [NSData dataWithContentsOfFile:path];
  XCTAssertNotNil(data, @"images.json not found at %@", path);
  NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
  NSArray *cases = json[@"cases"];
  XCTAssertGreaterThan(cases.count, 0u);
  return cases ?: @[];
}

- (NSString *)roundTripThroughStores:(NSString *)markdown afterAnEditElsewhere:(BOOL)edits
{
  ENRMParseResult *parsed = [[[ENRMInputParser alloc] init] parseToPlainTextAndRanges:markdown];
  ENRMFormattingStore *formattingStore = [[ENRMFormattingStore alloc] init];
  [formattingStore setRanges:parsed.formattingRanges];
  ENRMBlockStore *blockStore = [[ENRMBlockStore alloc] init];
  [blockStore setRanges:parsed.blockRanges];
  [blockStore normalizeToLineBoundsInText:parsed.plainText];

  if (edits) {
    NSUInteger end = parsed.plainText.length;
    [formattingStore adjustForEditAtLocation:end deletedLength:0 insertedLength:1];
    [formattingStore adjustForEditAtLocation:end deletedLength:1 insertedLength:0];
    [formattingStore removeImageRangesOffPlaceholdersInText:parsed.plainText];
  }

  return [ENRMMarkdownSerializer serializePlainText:parsed.plainText
                                             ranges:formattingStore.allRanges
                                        blockRanges:blockStore.allRanges];
}

#pragma mark - Model and bridge

- (void)testImageStyleTypeHasTheCoreValue
{
  XCTAssertEqual((NSInteger)ENRMInputStyleTypeImage, 6);
}

- (void)testAnImageParsesToOnePlaceholderUnderARangeWithItsURLAndAlt
{
  ENRMParseResult *parsed =
      [[[ENRMInputParser alloc] init] parseToPlainTextAndRanges:@"see ![a cat](https://x.dev/i.png) here"];

  XCTAssertEqualObjects(parsed.plainText, [self textWithImageBetween:@"see " and:@" here"]);
  XCTAssertEqual(parsed.formattingRanges.count, 1u);
  ENRMFormattingRange *image = parsed.formattingRanges.firstObject;
  XCTAssertEqual(image.type, ENRMInputStyleTypeImage);
  XCTAssertTrue(NSEqualRanges(image.range, NSMakeRange(4, 1)));
  XCTAssertEqualObjects(image.url, @"https://x.dev/i.png");
  XCTAssertEqualObjects(image.alt, @"a cat");
}

- (void)testALinkRangeCarriesNoAlt
{
  ENRMParseResult *parsed = [[[ENRMInputParser alloc] init] parseToPlainTextAndRanges:@"[docs](https://x.dev)"];

  XCTAssertEqualObjects(parsed.formattingRanges.firstObject.url, @"https://x.dev");
  XCTAssertNil(parsed.formattingRanges.firstObject.alt);
}

- (void)testAnImageRangeSerializesWithItsAlt
{
  ENRMFormattingRange *image = [ENRMFormattingRange imageRangeAtLocation:1 url:@"u" alt:@"a b"];

  XCTAssertEqualObjects([ENRMMarkdownSerializer serializePlainText:[self textWithImageBetween:@"x" and:@"y"]
                                                            ranges:@[ image ]],
                        @"x![a b](u)y");
}

- (void)testCopyingAnImageRangeKeepsItsPayload
{
  ENRMFormattingRange *image = [ENRMFormattingRange imageRangeAtLocation:3 url:@"u" alt:@"alt"];
  ENRMFormattingRange *copy = [image copy];
  ENRMFormattingRange *moved = [image rangeMovedTo:NSMakeRange(7, 1)];

  XCTAssertNotEqual(copy, image);
  XCTAssertEqual(copy.type, ENRMInputStyleTypeImage);
  XCTAssertTrue(NSEqualRanges(copy.range, NSMakeRange(3, 1)));
  XCTAssertEqualObjects(copy.url, @"u");
  XCTAssertEqualObjects(copy.alt, @"alt");
  XCTAssertTrue(NSEqualRanges(moved.range, NSMakeRange(7, 1)));
  XCTAssertEqualObjects(moved.url, @"u");
  XCTAssertEqualObjects(moved.alt, @"alt");
  XCTAssertTrue(NSEqualRanges(image.range, NSMakeRange(3, 1)));
}

#pragma mark - Shared fixtures

- (void)testImageFixturesSettleInOneRoundTripThroughTheStores
{
  for (id fixture in [self imageFixtureCases]) {
    NSString *markdown = [fixture isKindOfClass:[NSArray class]] ? fixture[0] : fixture;
    NSString *expected = [fixture isKindOfClass:[NSArray class]] ? fixture[1] : fixture;

    XCTAssertEqualObjects([self roundTripThroughStores:markdown afterAnEditElsewhere:NO], expected, @"markdown: %@",
                          markdown);
    XCTAssertEqualObjects([self roundTripThroughStores:expected afterAnEditElsewhere:NO], expected, @"settled: %@",
                          expected);
  }
}

- (void)testImageFixturesSurviveAnEditElsewhere
{
  for (id fixture in [self imageFixtureCases]) {
    NSString *expected = [fixture isKindOfClass:[NSArray class]] ? fixture[1] : fixture;

    XCTAssertEqualObjects([self roundTripThroughStores:expected afterAnEditElsewhere:YES], expected, @"markdown: %@",
                          expected);
  }
}

#pragma mark - Atomic image ranges

- (void)testAdjacentImagesWithOneURLStayTwoRanges
{
  [self addImageAt:0 url:@"u" alt:@"a"];
  [self addImageAt:1 url:@"u" alt:@"a"];
  XCTAssertEqual([self images].count, 2u);

  [_store adjustForEditAtLocation:2 deletedLength:0 insertedLength:1];
  [_store adjustForEditAtLocation:2 deletedLength:1 insertedLength:0];

  XCTAssertEqual([self images].count, 2u);
  XCTAssertTrue(NSEqualRanges([self images][0].range, NSMakeRange(0, 1)));
  XCTAssertTrue(NSEqualRanges([self images][1].range, NSMakeRange(1, 1)));
}

- (void)testImagesLeftAdjacentByADeleteStayTwoRanges
{
  [self addImageAt:0 url:@"u" alt:@"a"];
  [self addImageAt:2 url:@"u" alt:@"a"];

  [_store adjustForEditAtLocation:1 deletedLength:1 insertedLength:0];

  XCTAssertEqual([self images].count, 2u);
  XCTAssertTrue(NSEqualRanges([self images][1].range, NSMakeRange(1, 1)));
}

- (void)testAnImageAddedOnAnImageReplacesIt
{
  [self addImageAt:1 url:@"old" alt:@"old alt"];
  [self addImageAt:1 url:@"new" alt:@"new alt"];

  XCTAssertEqual([self images].count, 1u);
  XCTAssertEqualObjects([self images].firstObject.url, @"new");
  XCTAssertEqualObjects([self images].firstObject.alt, @"new alt");
}

- (void)testTextTypedBeforeAnImageShiftsItWithoutGrowingIt
{
  [self addImageAt:1 url:@"u" alt:@"a"];

  [_store adjustForEditAtLocation:1 deletedLength:0 insertedLength:3];

  XCTAssertTrue(NSEqualRanges([self images].firstObject.range, NSMakeRange(4, 1)));
}

- (void)testTextTypedAfterAnImageLeavesItAlone
{
  [self addImageAt:1 url:@"u" alt:@"a"];

  [_store adjustForEditAtLocation:2 deletedLength:0 insertedLength:3];

  XCTAssertTrue(NSEqualRanges([self images].firstObject.range, NSMakeRange(1, 1)));
}

- (void)testReplacingTheCharacterBeforeAnImageDoesNotGrowIt
{
  [self addImageAt:1 url:@"u" alt:@"a"];

  [_store adjustForEditAtLocation:0 deletedLength:1 insertedLength:2];

  XCTAssertTrue(NSEqualRanges([self images].firstObject.range, NSMakeRange(2, 1)));
}

- (void)testReplacingTheCharacterAfterAnImageDoesNotGrowIt
{
  [self addImageAt:1 url:@"u" alt:@"a"];

  [_store adjustForEditAtLocation:2 deletedLength:1 insertedLength:2];

  XCTAssertTrue(NSEqualRanges([self images].firstObject.range, NSMakeRange(1, 1)));
}

- (void)testDeletingTheImageCharacterRemovesTheImage
{
  [self addImageAt:1 url:@"u" alt:@"a"];

  [_store adjustForEditAtLocation:1 deletedLength:1 insertedLength:0];

  XCTAssertEqual([self images].count, 0u);
}

- (void)testTextTypedOverAnImageDoesNotInheritIt
{
  [self addImageAt:1 url:@"u" alt:@"a"];

  [_store adjustForEditAtLocation:1 deletedLength:1 insertedLength:1];

  XCTAssertEqual([self images].count, 0u);
}

- (void)testTextTypedOverASelectionStartingAtAnImageDoesNotInheritIt
{
  [self addImageAt:1 url:@"u" alt:@"a"];

  [_store adjustForEditAtLocation:1 deletedLength:3 insertedLength:2];

  XCTAssertEqual([self images].count, 0u);
}

- (void)testAStyleCoveringADeletedImageKeepsItsOtherCharacters
{
  [_store addRange:[ENRMFormattingRange rangeWithType:ENRMInputStyleTypeStrong range:NSMakeRange(0, 3)]];
  [self addImageAt:1 url:@"u" alt:@"a"];

  [_store adjustForEditAtLocation:1 deletedLength:1 insertedLength:0];

  XCTAssertEqual([self images].count, 0u);
  XCTAssertTrue(NSEqualRanges([_store rangesOfType:ENRMInputStyleTypeStrong].firstObject.range, NSMakeRange(0, 2)));
}

- (void)testAStyleToggledOverAnImageCoversIt
{
  NSString *text = [self textWithImageBetween:@"a" and:@"b"];
  [self addImageAt:1 url:@"u" alt:@"alt"];

  [_store toggleStyle:ENRMInputStyleTypeStrong inRange:NSMakeRange(0, 3) conflictingStyles:[NSSet set]];

  XCTAssertEqual([self images].count, 1u);
  XCTAssertEqualObjects([ENRMMarkdownSerializer serializePlainText:text ranges:_store.allRanges], @"**a![alt](u)b**");
}

- (void)testAnImageRangeOffItsPlaceholderIsDropped
{
  [self addImageAt:1 url:@"u" alt:@"a"];
  [self addImageAt:3 url:@"v" alt:@"b"];

  [_store removeImageRangesOffPlaceholdersInText:[self textWithImageBetween:@"x" and:@"yz"]];

  XCTAssertEqual([self images].count, 1u);
  XCTAssertEqualObjects([self images].firstObject.url, @"u");
}

- (void)testAnImageRangeLongerThanItsPlaceholderIsDropped
{
  ENRMFormattingRange *wide = [ENRMFormattingRange imageRangeAtLocation:1 url:@"u" alt:@"a"];
  wide.range = NSMakeRange(1, 2);
  [_store setRanges:@[ wide ]];

  [_store removeImageRangesOffPlaceholdersInText:[self textWithImageBetween:@"x" and:@"yz"]];

  XCTAssertEqual([self images].count, 0u);
}

- (void)testAnImageRangePastTheTextEndIsDropped
{
  [self addImageAt:5 url:@"u" alt:@"a"];

  [_store removeImageRangesOffPlaceholdersInText:@"abc"];

  XCTAssertEqual([self images].count, 0u);
}

- (void)testAnEditThatMovesTheTextUnderAnImageRangeDropsIt
{
  [self addImageAt:2 url:@"u" alt:@"a"];
  [_editedText.mutableString setString:[self textWithImageBetween:@"abcd" and:@""]];

  [[self editPipeline] adjustStoresForEditAtLocation:3 deletedLength:0 insertedLength:2];

  XCTAssertEqual([self images].count, 0u);
}

- (void)testAnEditThatKeepsAnImageOnItsPlaceholderKeepsIt
{
  [self addImageAt:2 url:@"u" alt:@"a"];
  [_editedText.mutableString setString:[self textWithImageBetween:@"abcd" and:@""]];

  [[self editPipeline] adjustStoresForEditAtLocation:0 deletedLength:0 insertedLength:2];

  XCTAssertEqual([self images].count, 1u);
  XCTAssertTrue(NSEqualRanges([self images].firstObject.range, NSMakeRange(4, 1)));
}

#pragma mark - Clipboard

- (ENRMClipboardCoordinator *)clipboardCoordinator
{
  id<ENRMTransientRangeProvider> noTransientRanges = nil;
  return [[ENRMClipboardCoordinator alloc] initWithFormattingStore:_store
                                                        blockStore:[[ENRMBlockStore alloc] init]
                                            transientRangeProvider:noTransientRanges];
}

- (void)testACopiedSelectionSerializesItsImages
{
  NSString *text = [self textWithImageBetween:@"see " and:@" here"];
  [self addImageAt:4 url:@"https://x.dev/i.png" alt:@"a cat"];

  XCTAssertEqualObjects([[self clipboardCoordinator] serializeSelectedRange:NSMakeRange(2, 5) inText:text],
                        @"e ![a cat](https://x.dev/i.png) h");
}

- (void)testThePlainTextOfASelectionReadsTheAltText
{
  NSString *text = [NSString stringWithFormat:@"a%@b%@", [self placeholder], [self placeholder]];
  [self addImageAt:1 url:@"u" alt:@"first"];
  [self addImageAt:3 url:@"v" alt:@""];

  ENRMClipboardCoordinator *coordinator = [self clipboardCoordinator];
  XCTAssertEqualObjects([coordinator plainTextWithImageAltsInRange:NSMakeRange(0, 4) ofText:text], @"afirstb");
  XCTAssertEqualObjects([coordinator plainTextWithImageAltsInRange:NSMakeRange(1, 2) ofText:text], @"firstb");
  XCTAssertEqualObjects([coordinator plainTextWithImageAltsInRange:NSMakeRange(2, 1) ofText:text], @"b");
}

- (void)testAPlaceholderWithoutAnImageStaysInThePlainText
{
  NSString *text = [self textWithImageBetween:@"a" and:@"b"];

  XCTAssertEqualObjects([[self clipboardCoordinator] plainTextWithImageAltsInRange:NSMakeRange(0, 3) ofText:text],
                        text);
}

@end
