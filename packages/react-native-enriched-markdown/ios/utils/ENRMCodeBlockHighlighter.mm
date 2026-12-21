#import "ENRMCodeBlockHighlighter.h"
#include "CodeBlockHighlighter.hpp"
#include "CodeBlockLanguages.hpp"
#import "ENRMUIKit.h"
#import "StyleConfig.h"

BOOL ENRMApplyHighlightTokens(NSMutableAttributedString *output, NSRange range, NSString *code,
                              NSString *_Nullable language, StyleConfig *config)
{
  if (code.length == 0) {
    return NO;
  }

  std::vector<Markdown::HighlightToken> tokens;
  try {
    tokens = Markdown::highlightCode(code.UTF8String ?: "", language.UTF8String ?: "");
  } catch (...) {
    return NO;
  }
  if (tokens.empty()) {
    return NO;
  }

  NSUInteger cap = MIN(NSMaxRange(range), output.length);
  BOOL applied = NO;
  for (const auto &token : tokens) {
    RCTUIColor *color = [config codeBlockSyntaxColorForToken:(NSInteger)token.type];
    if (!color || token.end <= token.start) {
      continue;
    }
    NSUInteger start = range.location + token.start;
    NSUInteger end = range.location + token.end;
    if (end > cap) {
      continue;
    }
    [output addAttribute:NSForegroundColorAttributeName value:color range:NSMakeRange(start, end - start)];
    applied = YES;
  }
  return applied;
}

NSAttributedString *ENRMHighlightedAttributedCode(NSAttributedString *plainCode, NSString *code,
                                                  NSString *_Nullable language, StyleConfig *config)
{
  if (code.length == 0) {
    return nil;
  }

  NSMutableAttributedString *highlighted = [plainCode mutableCopy];
  BOOL applied = ENRMApplyHighlightTokens(highlighted, NSMakeRange(0, highlighted.length), code, language, config);
  return applied ? highlighted : nil;
}

void ENRMPrepareCodeHighlighting(NSString *_Nullable language)
{
  if (language.length == 0) {
    return;
  }
  // Once per grammar (`ts` and `typescript` are one): a streamed document renders its code blocks again
  // on every chunk. Unknown languages are skipped, so the set holds at most the grammars there are. With
  // highlighting compiled out (EnrichedMarkdownCore defines ENRICHED_MARKDOWN_CODE_HIGHLIGHT, not this
  // pod), prepareHighlighting does nothing.
  std::string name(language.UTF8String ?: "");
  const std::string grammarId = Markdown::canonicalGrammarId(name);
  if (grammarId.empty()) {
    return;
  }
  static NSMutableSet<NSString *> *requested;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ requested = [NSMutableSet set]; });
  NSString *key = [NSString stringWithUTF8String:grammarId.c_str()];
  @synchronized(requested) {
    if (key == nil || [requested containsObject:key]) {
      return;
    }
    [requested addObject:key];
  }
  // Concurrently: a document's languages compile side by side, each ready sooner. By the fence's name:
  // a grammar id is not always one (`c-sharp` is reached through `cs` and `csharp`).
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{ Markdown::prepareHighlighting(name); });
}
