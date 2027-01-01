#import "../../ios/internals/ENRMViewFreeMeasurement.h"
#include "../../ios/internals/MeasurementCache.h"
#import "../../ios/parser/ENRMMarkdownParser.h"
#import <XCTest/XCTest.h>
#include <react/renderer/components/EnrichedMarkdownTextSpec/Props.h>

@interface ENRMMd4cFlagsTests : XCTestCase
@end

@implementation ENRMMd4cFlagsTests

- (void)testSpoilersAreParsedUnlessTheFlagIsOff
{
  XCTAssertTrue([ENRMMd4cFlags defaultFlags].spoilers);

  facebook::react::EnrichedMarkdownTextMd4cFlagsStruct props;
  for (bool spoilers : {true, false}) {
    props.spoilers = spoilers;
    ENRMMd4cFlags *flags = [ENRMMd4cFlagsFromProps(props) copy];
    MarkdownASTNode *root = [[[ENRMMarkdownParser alloc] init] parseMarkdown:@"||x||" flags:flags];
    MarkdownNodeType type = root.children.firstObject.children.firstObject.type;
    XCTAssertEqual(type, spoilers ? MarkdownNodeTypeSpoiler : MarkdownNodeTypeText);
  }
}

- (void)testSpoilersArePartOfTheMeasurementKey
{
  facebook::react::MeasurementCacheKey on{};
  on.md4cFlagsSpoilers = true;
  facebook::react::MeasurementCacheKey off = on;
  off.md4cFlagsSpoilers = false;
  XCTAssertFalse(on == off);
  XCTAssertNotEqual(facebook::react::MeasurementCacheKeyHash{}(on), facebook::react::MeasurementCacheKeyHash{}(off));
}

@end
