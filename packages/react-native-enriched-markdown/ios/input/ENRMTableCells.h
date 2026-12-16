#pragma once

#import "ENRMRangeStoreUtils.h"
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

static const unichar kENRMTableCellSeparator = '\t';
static const unichar kENRMTableAlignmentNone = '-';

typedef struct {
  NSUInteger index;
  NSRange range;
} ENRMTableCell;

NS_INLINE NSRange ENRMTableLineRange(NSString *text, NSUInteger position)
{
  NSRange paragraph = [text paragraphRangeForRange:NSMakeRange(MIN(position, text.length), 0)];
  return ENRMTrimLineTerminators(paragraph, text);
}

NS_INLINE NSUInteger ENRMTableSeparatorCount(NSString *text, NSRange range)
{
  NSUInteger count = 0;
  for (NSUInteger at = range.location; at < NSMaxRange(range); at++) {
    if ([text characterAtIndex:at] == kENRMTableCellSeparator) {
      count++;
    }
  }
  return count;
}

NS_INLINE NSUInteger ENRMTableCellCount(NSString *text, NSRange line)
{
  return ENRMTableSeparatorCount(text, line) + 1;
}

NS_INLINE ENRMTableCell ENRMTableCellAtPosition(NSString *text, NSRange line, NSUInteger position)
{
  NSUInteger index = 0;
  NSUInteger start = line.location;
  for (NSUInteger at = line.location; at < NSMaxRange(line); at++) {
    if ([text characterAtIndex:at] != kENRMTableCellSeparator) {
      continue;
    }
    if (at >= position) {
      return (ENRMTableCell){index, NSMakeRange(start, at - start)};
    }
    index++;
    start = at + 1;
  }
  return (ENRMTableCell){index, NSMakeRange(start, NSMaxRange(line) - start)};
}

NS_INLINE BOOL ENRMTableCellAtIndex(NSString *text, NSRange line, NSUInteger index, ENRMTableCell *cell)
{
  NSUInteger current = 0;
  NSUInteger start = line.location;
  for (NSUInteger at = line.location; at < NSMaxRange(line); at++) {
    if ([text characterAtIndex:at] != kENRMTableCellSeparator) {
      continue;
    }
    if (current == index) {
      *cell = (ENRMTableCell){index, NSMakeRange(start, at - start)};
      return YES;
    }
    current++;
    start = at + 1;
  }
  if (current != index) {
    return NO;
  }
  *cell = (ENRMTableCell){index, NSMakeRange(start, NSMaxRange(line) - start)};
  return YES;
}

NS_INLINE ENRMTableCell ENRMTableLastCell(NSString *text, NSRange line)
{
  return ENRMTableCellAtPosition(text, line, NSMaxRange(line));
}

NS_INLINE BOOL ENRMTableRowIsEmpty(NSString *text, NSRange line)
{
  return ENRMTableSeparatorCount(text, line) == line.length;
}

NS_INLINE NSString *ENRMTableSeparators(NSUInteger count)
{
  return [@"" stringByPaddingToLength:count withString:@"\t" startingAtIndex:0];
}

NS_INLINE NSString *ENRMTableEmptyRowText(NSUInteger columns)
{
  return ENRMTableSeparators(MAX(columns, (NSUInteger)1) - 1);
}

NS_INLINE NSString *ENRMTableTextWithoutCellBreaks(NSString *text)
{
  NSMutableString *result = [text mutableCopy];
  for (NSString *cellBreak in @[ @"\t", @"\n", @"\r", @"\u2028", @"\u2029" ]) {
    [result replaceOccurrencesOfString:cellBreak withString:@" " options:0 range:NSMakeRange(0, result.length)];
  }
  return result;
}

NS_INLINE unichar ENRMTableAlignmentCode(NSString *alignment)
{
  if ([alignment isEqualToString:@"left"]) {
    return 'l';
  }
  if ([alignment isEqualToString:@"center"]) {
    return 'c';
  }
  if ([alignment isEqualToString:@"right"]) {
    return 'r';
  }
  return kENRMTableAlignmentNone;
}

NS_INLINE NSString *ENRMTableAlignmentName(unichar code)
{
  switch (code) {
    case 'l':
      return @"left";
    case 'c':
      return @"center";
    case 'r':
      return @"right";
    default:
      return @"none";
  }
}

NS_INLINE NSString *ENRMTableAlignmentsForColumns(NSString *_Nullable alignments, NSUInteger columns)
{
  NSString *known = alignments ?: @"";
  if (known.length > columns) {
    return [known substringToIndex:columns];
  }
  return [known stringByPaddingToLength:columns withString:@"-" startingAtIndex:0];
}

NS_INLINE unichar ENRMTableAlignmentAtColumn(NSString *_Nullable alignments, NSUInteger column)
{
  return column < alignments.length ? [alignments characterAtIndex:column] : kENRMTableAlignmentNone;
}

NS_ASSUME_NONNULL_END
