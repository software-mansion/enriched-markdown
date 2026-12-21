#import "ENRMMarkdownShortcutMatcher.h"

/// Upper bound on the digits accepted before `.`/`)`. Anything longer is a
/// number the user is writing, not a list marker.
static const NSUInteger kENRMMaxOrderedMarkerDigits = 9;

static NSString *const kENRMCodeFence = @"```";

@implementation ENRMMarkdownShortcutMatcher

+ (BOOL)matchPrefix:(NSString *)prefix
             config:(ENRMMarkdownShortcutsConfig)config
            outType:(ENRMInputBlockType *)outType
           outLevel:(NSInteger *)outLevel
        outLanguage:(NSString *_Nullable *_Nonnull)outLanguage
{
  NSUInteger length = prefix.length;
  if (length == 0) {
    return NO;
  }

  unichar first = [prefix characterAtIndex:0];

  // `#`{1,6} → heading at that level.
  if (first == '#') {
    if (!config.heading || length > 6) {
      return NO;
    }
    for (NSUInteger i = 1; i < length; i++) {
      if ([prefix characterAtIndex:i] != '#') {
        return NO;
      }
    }
    *outType = ENRMBlockTypeForHeadingLevel((NSInteger)length);
    *outLevel = (NSInteger)length;
    return YES;
  }

  // `-`, `*`, `+` → bullet item at depth 0.
  if (length == 1 && (first == '-' || first == '*' || first == '+')) {
    if (!config.unorderedList) {
      return NO;
    }
    *outType = ENRMInputBlockTypeUnorderedListItem;
    *outLevel = 0;
    return YES;
  }

  if (length == 1 && first == '>') {
    if (!config.blockquote) {
      return NO;
    }
    *outType = ENRMInputBlockTypeBlockquote;
    *outLevel = 0;
    return YES;
  }

  if ([prefix hasPrefix:kENRMCodeFence]) {
    NSString *language = [prefix substringFromIndex:kENRMCodeFence.length];
    if (!config.codeBlock || [language containsString:@"`"] ||
        [language rangeOfCharacterFromSet:[NSCharacterSet whitespaceCharacterSet]].location != NSNotFound) {
      return NO;
    }
    *outLanguage = language;
    *outType = ENRMInputBlockTypeCodeBlock;
    *outLevel = 0;
    return YES;
  }

  // digits followed by `.` or `)` → numbered item at depth 0.
  unichar last = [prefix characterAtIndex:length - 1];
  if ((last == '.' || last == ')') && length >= 2 && length - 1 <= kENRMMaxOrderedMarkerDigits) {
    for (NSUInteger i = 0; i < length - 1; i++) {
      unichar c = [prefix characterAtIndex:i];
      if (c < '0' || c > '9') {
        return NO;
      }
    }
    if (!config.orderedList) {
      return NO;
    }
    *outType = ENRMInputBlockTypeOrderedListItem;
    *outLevel = 0;
    return YES;
  }

  return NO;
}

+ (BOOL)matchTaskPrefix:(NSString *)prefix
     allowingListMarker:(BOOL)allowingListMarker
                 config:(ENRMMarkdownShortcutsConfig)config
             outChecked:(BOOL *)outChecked
{
  if (!config.taskList) {
    return NO;
  }
  NSString *mark = prefix;
  if (allowingListMarker && prefix.length > 2 && [prefix characterAtIndex:1] == ' ' &&
      [@"-*+" rangeOfString:[prefix substringToIndex:1]].location != NSNotFound) {
    mark = [prefix substringFromIndex:2];
  }
  if ([mark isEqualToString:@"[ ]"] || [mark isEqualToString:@"[]"]) {
    *outChecked = NO;
    return YES;
  }
  if ([mark isEqualToString:@"[x]"] || [mark isEqualToString:@"[X]"]) {
    *outChecked = YES;
    return YES;
  }
  return NO;
}

+ (BOOL)matchAdmonitionPrefix:(NSString *)prefix
             afterQuoteMarker:(BOOL)afterQuoteMarker
                       config:(ENRMMarkdownShortcutsConfig)config
                      outKind:(NSInteger *)outKind
{
  if (!config.admonition) {
    return NO;
  }
  NSString *mark = prefix;
  if (afterQuoteMarker) {
    if (![prefix hasPrefix:@">"]) {
      return NO;
    }
    mark = [prefix substringFromIndex:[prefix hasPrefix:@"> "] ? 2 : 1];
  }
  if (mark.length < 4 || ![mark hasPrefix:@"[!"] || ![mark hasSuffix:@"]"]) {
    return NO;
  }
  NSString *word = [mark substringWithRange:NSMakeRange(2, mark.length - 3)];
  for (NSInteger kind = 0; kind < kENRMInputAdmonitionKindCount; kind++) {
    if ([word caseInsensitiveCompare:ENRMInputAdmonitionTypeName(kind)] == NSOrderedSame) {
      *outKind = kind;
      return YES;
    }
  }
  return NO;
}

@end
