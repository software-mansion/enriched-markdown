#pragma once

#import "ENRMBlockRange.h"
#import "ENRMFormattingRange.h"
#import "ENRMInputStyledRange.h"
#import <Foundation/Foundation.h>
#include <string>

NS_ASSUME_NONNULL_BEGIN

typedef struct {
  BOOL bold;
  BOOL italic;
  BOOL underline;
  BOOL strikethrough;
  BOOL spoiler;
  BOOL link;
  /// URL of the link at the selection. Note that this can be an empty string
  /// for a link with an empty URL.
  std::string linkDestination;
  NSInteger headingLevel;
  BOOL unorderedList;
  BOOL orderedList;
  NSInteger listDepth;
  BOOL blockquote;
  BOOL admonition;
  /// The lowercase word of the admonition's kind, "note" outside an admonition.
  std::string admonitionType;
  BOOL codeBlock;
  std::string codeBlockLanguage;
  BOOL taskList;
  BOOL taskListChecked;
  BOOL table;
  NSInteger tableRow;
  NSInteger tableColumn;
  std::string tableAlignment;
} ENRMInputStyleSnapshot;

@protocol ENRMInputStyleStateDataSource <NSObject>

- (NSRange)selectedRange;
- (BOOL)isEffectiveStyleActive:(ENRMInputStyleType)type atPosition:(NSUInteger)position;
- (BOOL)isStyleActive:(ENRMInputStyleType)type inRange:(NSRange)range;
- (nullable ENRMBlockRange *)blockForCursorParagraph;
- (NSString *)languageOfBlockWithCodeLine:(ENRMBlockRange *)codeLine;
- (nullable ENRMFormattingRange *)linkForSelection:(NSRange)selection;
- (BOOL)tableRow:(NSInteger *)row
          column:(NSInteger *)column
       alignment:(NSString *_Nonnull *_Nonnull)alignment
      atPosition:(NSUInteger)position;

@end

@interface ENRMInputStyleStateBuilder : NSObject

+ (ENRMInputStyleSnapshot)snapshotAtCurrentCursor:(id<ENRMInputStyleStateDataSource>)dataSource;

+ (ENRMInputStyleSnapshot)snapshotForRange:(NSRange)range dataSource:(id<ENRMInputStyleStateDataSource>)dataSource;

@end

NS_ASSUME_NONNULL_END
