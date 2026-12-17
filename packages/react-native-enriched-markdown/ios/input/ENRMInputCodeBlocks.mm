#import "ENRMInputCodeBlocks.h"
#import "ENRMCodeBlockHighlighter.h"
#import "ENRMInputFormatter.h"

NSArray<NSArray<ENRMBlockRange *> *> *ENRMInputCodeBlocks(NSArray<ENRMBlockRange *> *blockRanges)
{
  NSMutableArray<NSMutableArray<ENRMBlockRange *> *> *blocks = [NSMutableArray array];
  for (ENRMBlockRange *line in blockRanges) {
    if (line.type != ENRMInputBlockTypeCodeBlock) {
      continue;
    }
    ENRMBlockRange *previous = blocks.lastObject.lastObject;
    if (previous != nil && NSMaxRange(previous.range) + 1 == line.range.location) {
      [blocks.lastObject addObject:line];
    } else {
      [blocks addObject:[NSMutableArray arrayWithObject:line]];
    }
  }
  return blocks;
}

NSString *ENRMInputCodeBlockLanguage(NSArray<ENRMBlockRange *> *lines)
{
  for (ENRMBlockRange *line in lines) {
    if (line.language.length > 0) {
      return line.language;
    }
  }
  return @"";
}

void ENRMApplyCodeTokenColors(NSTextStorage *textStorage, NSArray<ENRMBlockRange *> *blockRanges,
                              ENRMInputFormatterStyle *style, NSRange scope)
{
  RCTUIColor *codeColor = style.codeBlockColor ?: style.baseTextColor;
  for (NSArray<ENRMBlockRange *> *lines in ENRMInputCodeBlocks(blockRanges)) {
    NSUInteger start = lines.firstObject.range.location;
    NSUInteger end = NSMaxRange(lines.lastObject.range);
    if (end > textStorage.length || start > NSMaxRange(scope) || end < scope.location) {
      continue;
    }

    NSString *language = ENRMInputCodeBlockLanguage(lines);
    if (end == start) {
      ENRMPrepareCodeHighlighting(language);
      continue;
    }

    __block NSUInteger plainStart = start;
    NSString *code = [textStorage.string substringWithRange:NSMakeRange(start, end - start)];
    ENRMEnumerateHighlightTokens(code, language, ^(NSRange token, NSInteger tokenType) {
      NSRange tokenRange = NSMakeRange(start + token.location, token.length);
      RCTUIColor *color = [style codeBlockSyntaxColorForToken:tokenType];
      if (color == nil || tokenRange.location < plainStart || NSMaxRange(tokenRange) > end) {
        return;
      }
      ENRMSetAttributeIfChanged(textStorage, NSForegroundColorAttributeName, codeColor,
                                NSMakeRange(plainStart, tokenRange.location - plainStart), nil);
      ENRMSetAttributeIfChanged(textStorage, NSForegroundColorAttributeName, color, tokenRange, nil);
      plainStart = NSMaxRange(tokenRange);
    });
    ENRMSetAttributeIfChanged(textStorage, NSForegroundColorAttributeName, codeColor,
                              NSMakeRange(plainStart, end - plainStart), nil);
  }
}
