#include <algorithm>
#include <vector>

#include "RepairInternal.hpp"

namespace Markdown::RepairHandlers {

using namespace RepairInternal;

namespace {

constexpr std::string_view kOpenerChars = "*_~`";

bool isSpaceOrTab(char c) {
  return c == ' ' || c == '\t';
}

std::string_view trimSpaces(std::string_view s) {
  while (!s.empty() && isSpaceOrTab(s.front())) {
    s.remove_prefix(1);
  }
  while (!s.empty() && (isSpaceOrTab(s.back()) || s.back() == '\r')) {
    s.remove_suffix(1);
  }
  return s;
}

std::string_view body(const RepairContext &ctx) {
  return jsTrimEnd(ctx.text());
}

size_t lastLineStart(std::string_view text) {
  const size_t newline = text.rfind('\n');
  return newline == npos ? 0 : newline + 1;
}

std::string_view lastLine(std::string_view text, size_t &depth) {
  return stripBlockquotes(text.substr(lastLineStart(text)), depth);
}

void eraseFrom(RepairContext &ctx, std::string_view text, size_t position) {
  while (position > 0) {
    const uint32_t before = codePointBefore(text, position);
    if (before == '\n' || before == '\r' || !isJsWhitespace(before)) {
      break;
    }
    position = codePointStartBefore(text, position);
  }
  ctx.erase(position);
}

void withholdPartialFence(RepairContext &ctx, const Fence &fence) {
  const std::string_view text = body(ctx);
  size_t depth = 0;
  const std::string_view line = trimSpaces(lastLine(text, depth));
  if (line.empty() || line.size() >= fence.length || line.find_first_not_of(fence.c) != npos) {
    return;
  }
  ctx.erase(lastLineStart(text));
}

bool isMarkerOnlyLine(std::string_view line) {
  size_t depth = 0;
  const std::string_view rest = trimSpaces(stripBlockquotes(line, depth));
  if (rest.empty()) {
    return depth > 0;
  }
  if (rest.find_first_not_of("| ") == npos) {
    return true;
  }
  const char first = rest[0];
  if ((first == '#' || first == '=' || first == '-' || first == '`' || first == '~') &&
      rest.find_first_not_of(first) == npos) {
    return rest.size() <= static_cast<size_t>(first == '#' ? 6 : 2);
  }
  if (depth > 0 && startsWith(rest, "[!") && rest.find(']') == npos) {
    return true;
  }
  const size_t marker = skipListMarker(rest);
  if (marker == npos) {
    return false;
  }
  const std::string_view item = rest.substr(marker);
  if (item.empty()) {
    return true;
  }
  if (!isSpaceOrTab(item[0])) {
    return false;
  }
  const std::string_view checkbox = jsTrimStart(item);
  return checkbox == "[" || checkbox == "[x" || checkbox == "[X";
}

void withholdMarkerLine(RepairContext &ctx) {
  const std::string_view text = body(ctx);
  const size_t lineStart = lastLineStart(text);
  if (!text.empty() && isMarkerOnlyLine(text.substr(lineStart))) {
    ctx.erase(lineStart);
  }
}

bool isFenceLine(std::string_view text, size_t start) {
  if (text.size() - start < 3 || (text[start] != '`' && text[start] != '~') ||
      text.find_first_not_of(text[start], start) != npos) {
    return false;
  }
  return lineBefore(text, start).find_first_not_of(" \t>") == npos;
}

bool isFinishedRule(const RepairContext &ctx, std::string_view text) {
  size_t depth = 0;
  const std::string_view line = lastLine(text, depth);
  return (isHorizontalRuleLine(line, '*') || isHorizontalRuleLine(line, '_')) &&
         ctx.text().find('\n', text.size()) != npos;
}

bool endsWithHalfOpener(std::string_view text, const RepairOptions &options, size_t blockStart) {
  const size_t last = text.size() - 1;
  const char c = text[last];
  if ((last > 0 && text[last - 1] == c) || isEscaped(text, last)) {
    return false;
  }
  return (c == '|' && options.spoilers && !(options.tables && endsInTableRow(text, blockStart))) ||
         (c == '=' && options.highlight);
}

size_t openerRunStart(std::string_view text, const CodeLookup &code, const RepairOptions &options, bool lastByteArrived,
                      size_t blockStart) {
  size_t start = text.size();
  if (lastByteArrived && start > 0 && !code.inside(start - 1) && endsWithHalfOpener(text, options, blockStart)) {
    --start;
  }
  while (start > 0 && !code.inside(start - 1)) {
    const char c = text[start - 1];
    if (kOpenerChars.find(c) != npos) {
      --start;
    } else if ((c == '|' || c == '=') && start > 1 && text[start - 2] == c) {
      start -= 2;
    } else {
      break;
    }
  }
  return start;
}

void withholdEmptyOpener(RepairContext &ctx, const RepairOptions &options, bool lastByteArrived) {
  const std::string_view text = body(ctx);
  const size_t start = openerRunStart(text, ctx.code(), options, lastByteArrived, ctx.lastBlockStart());
  if (start == text.size() || (start > 0 && !isJsWhitespace(codePointBefore(text, start)))) {
    return;
  }
  if (isFenceLine(text, start) || isFinishedRule(ctx, text)) {
    return;
  }
  eraseFrom(ctx, text, start);
}

void withholdImageLabel(RepairContext &ctx) {
  const std::string_view text = body(ctx);
  if (text.empty() || text.back() != ']') {
    return;
  }
  const size_t close = text.size() - 1;
  if (isEscaped(text, close) || ctx.code().inside(close)) {
    return;
  }
  const size_t open = findMatchingOpeningBracket(text, close);
  if (open == npos || !isImageBang(text, open) || ctx.code().inside(open) || !ctx.openerCanStillClose(open)) {
    return;
  }
  eraseFrom(ctx, text, open - 1);
}

// `[label]` as the very last characters: the `(` of a link may come next, so
// the brackets wait and the label shows as text. Left alone inside a bracket
// that is still open, which the link handler repairs.
void withholdLinkLabel(RepairContext &ctx) {
  const std::string_view text = ctx.text();
  if (text.empty() || text.back() != ']') {
    return;
  }
  const size_t close = text.size() - 1;
  if (isEscaped(text, close) || ctx.code().inside(close)) {
    return;
  }
  const size_t open = findMatchingOpeningBracket(text, close);
  if (open == npos || open + 1 == close || isImageBang(text, open) || ctx.code().inside(open) ||
      isBracketNotALink(text, open, ctx.markers()) || !ctx.openerCanStillClose(open)) {
    return;
  }
  const size_t windowStart = openLabelWindowStart(text);
  if (open < windowStart) {
    return;
  }
  for (size_t i = std::max(ctx.lastBlockStart(), windowStart); i < open; ++i) {
    if (text[i] == '[' && !isEscaped(text, i) && !ctx.code().inside(i) && findMatchingClosingBracket(text, i) == npos) {
      return;
    }
  }
  ctx.erase(close, 1);
  ctx.erase(open, 1);
}

size_t mathScopeStart(RepairContext &ctx, std::string_view text) {
  const size_t blockStart = ctx.lastBlockStart();
  return ctx.tables() && endsInTableRow(text, blockStart) ? tableCellStart(text, ctx.code()) : blockStart;
}

struct MathOpener {
  size_t index;
  size_t length;
};

// The math openers still unclosed where the scan reaches `end`.
std::vector<MathOpener> unclosedMath(RepairContext &ctx, std::string_view text, size_t end, bool inlineDollar,
                                     bool displayDollar) {
  std::vector<MathOpener> openers;
  const std::string_view masked = ctx.maskedText();
  size_t i = mathScopeStart(ctx, text);
  while (i < end) {
    if (masked[i] != '$' || isEscaped(text, i) || ctx.code().inside(i)) {
      ++i;
      continue;
    }
    const DollarRun run = dollarRunAt(text, i);
    if ((run.length == 1 && inlineDollar) || (run.length == 2 && displayDollar)) {
      if (run.canClose && !openers.empty() && openers.back().length == run.length) {
        openers.clear();
      } else if (run.canOpen && !run.currency) {
        openers.push_back({i, run.length});
      }
    }
    i += run.length;
  }
  return openers;
}

// Whether the `$` run that ends the text closes math opened before it. A space
// before the run, other than a line's indent, leaves it free to open math.
bool closesMath(RepairContext &ctx, std::string_view text, size_t start, bool inlineDollar, bool displayDollar) {
  const size_t length = text.size() - start;
  if (start == 0 || (length == 1 && !inlineDollar) || (length == 2 && !displayDollar) ||
      (isSpaceOrTab(text[start - 1]) && lineBefore(text, start).find_first_not_of(" \t>") != npos)) {
    return false;
  }
  const std::vector<MathOpener> openers = unclosedMath(ctx, text, start, inlineDollar, displayDollar);
  return !openers.empty() && openers.back().length == length;
}

// A `$` run that ends the text may still open math or grow into `$$`: it
// waits for the next character, unless it closes math or, like `5$`, follows
// a character after which no math opens.
void withholdTrailingDollars(RepairContext &ctx, bool inlineDollar, bool displayDollar) {
  const std::string_view text = ctx.text();
  size_t start = text.size();
  while (start > 0 && text.size() - start < 2 && text[start - 1] == '$') {
    --start;
  }
  if (start == text.size() || (start > 0 && text[start - 1] == '$') || isEscaped(text, start) ||
      ctx.code().inside(start)) {
    return;
  }
  const uint32_t before = codePointBefore(text, start);
  const bool mayOpen = before == kNoCodePoint || isJsWhitespace(before) || isUnicodePunctuation(before);
  if (!mayOpen || closesMath(ctx, text, start, inlineDollar, displayDollar)) {
    return;
  }
  eraseFrom(ctx, text, start);
}

void withholdUnclosedMath(RepairContext &ctx, bool inlineDollar, bool displayDollar) {
  withholdTrailingDollars(ctx, inlineDollar, displayDollar);
  const std::string_view text = body(ctx);
  if (text.find('$') == npos) {
    return;
  }
  const std::vector<MathOpener> openers = unclosedMath(ctx, text, text.size(), inlineDollar, displayDollar);
  if (!openers.empty()) {
    eraseFrom(ctx, text, openers.back().index);
  }
}

} // namespace

void withhold(RepairContext &ctx, const RepairOptions &options, bool endsInText) {
  const size_t arrivedSize = ctx.text().size();
  const Fence fence = unclosedFence(ctx.text());
  if (fence.c != 0) {
    if (options.withholdIncomplete) {
      withholdPartialFence(ctx, fence);
    }
    return;
  }
  if (options.withholdMath && (options.inlineMath || options.displayMath)) {
    withholdUnclosedMath(ctx, options.inlineMath, options.displayMath);
  }
  if (!options.withholdIncomplete) {
    return;
  }
  size_t size = 0;
  do {
    size = ctx.text().size();
    withholdImageLabel(ctx);
    if (endsInText) {
      withholdLinkLabel(ctx);
    }
    withholdEmptyOpener(ctx, options, endsInText && ctx.text().size() == arrivedSize);
    withholdMarkerLine(ctx);
  } while (ctx.text().size() != size);
}

} // namespace Markdown::RepairHandlers
