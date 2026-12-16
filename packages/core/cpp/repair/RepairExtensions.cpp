// Closers for md4c extensions the reference does not know about: spoilers
// (`||text||`, always on in our parser), highlight (`==text==`), superscript
// (`^text^`) and subscript (`~text~`). Without these an open span streams as
// literal text and flips to styled when its closer arrives.
//
// Delimiter rules follow md4c: a run of exactly the marker's width outside
// code is a delimiter; except for `||`, an opener cannot be followed by
// whitespace and a closer cannot follow whitespace.
#include "RepairInternal.hpp"

namespace Markdown::RepairHandlers {

using namespace RepairInternal;

namespace {

bool isWhitespaceByte(char c) {
  return c == ' ' || c == '\t' || c == '\n' || c == '\r';
}

// Walks runs of `c` outside fenced and inline code, pairing openers with
// closers like md4c does, and returns the index of the unmatched opener that
// is still open at the end, or npos. `width` is the exact run length that
// counts as a delimiter (1 for ^ and ~, 2 for || and ==); other run lengths
// are literal. `flanking` applies the whitespace rules.
size_t openSpanIndex(std::string_view text, const CodeLookup &code, const MathLookup &math, char c, size_t width,
                     bool flanking, size_t start) {
  std::vector<size_t> openers;
  bool mathCancelled = math.inside(start);
  size_t i = start;
  while (i < text.size()) {
    mathCancelled = mathCancelled && math.inside(i);
    if (text[i] == '\\') {
      i += 2;
      continue;
    }
    if (text[i] != c) {
      ++i;
      continue;
    }
    size_t run = 1;
    while (i + run < text.size() && text[i + run] == c) {
      ++run;
    }
    if (run == width && !code.inside(i)) {
      const bool beforeWs = i + run >= text.size() || isWhitespaceByte(text[i + run]);
      const bool afterWs = i == 0 || isWhitespaceByte(text[i - 1]);
      const bool canOpen = (!math.inside(i) || mathCancelled) && (!flanking || !beforeWs);
      const bool canClose = !flanking || !afterWs;
      if (canClose && !openers.empty()) {
        openers.pop_back();
        mathCancelled = math.inside(i);
      } else if (canOpen) {
        openers.push_back(i);
      }
    }
    i += run;
  }
  return openers.empty() ? npos : openers.back();
}

bool endsWithHalfCloser(std::string_view text, const CodeLookup &code, char c, bool flanking) {
  const size_t last = text.size() - 1;
  return text[last] == c && (text[last - 1] != c || isEscaped(text, last - 1)) && !isEscaped(text, last) &&
         !code.inside(last) && !(flanking && isWhitespaceByte(text[last - 1]));
}

void closeSpan(RepairContext &ctx, char c, size_t width, bool flanking) {
  // Text before the closer tail: these run last and must not read another
  // handler's closer as their own delimiter.
  const std::string_view text = ctx.maskedText().substr(0, ctx.closersPosition());
  const std::string_view arrivedText = ctx.text().substr(0, text.size());
  const size_t scanStart =
      ctx.tables() && endsInTableRow(arrivedText, ctx.lastBlockStart()) ? tableCellStart(arrivedText) : 0;
  const size_t opener = openSpanIndex(text, ctx.code(), ctx.parsedMath(), c, width, flanking, scanStart);
  if (opener == npos) {
    return;
  }
  const size_t contentStart = opener + width;
  const size_t arrived =
      width > 1 && text.size() > contentStart + 1 && endsWithHalfCloser(text, ctx.code(), c, flanking) ? 1 : 0;
  const std::string_view content = text.substr(contentStart, text.size() - contentStart - arrived);
  if (content.empty() || isWhitespaceOrMarkersOnly(content)) {
    return;
  }
  const size_t position = ctx.closerPosition(opener);
  if (arrived == 0 && ctx.text()[position - 1] == c && !isEscaped(ctx.text(), position - 1)) {
    return;
  }
  ctx.closeAt(opener, std::string(width, c), arrived);
}

} // namespace

void spoilers(RepairContext &ctx) {
  closeSpan(ctx, '|', 2, false);
}

void highlight(RepairContext &ctx) {
  closeSpan(ctx, '=', 2, true);
}

void superscript(RepairContext &ctx) {
  closeSpan(ctx, '^', 1, true);
}

void subscript(RepairContext &ctx) {
  closeSpan(ctx, '~', 1, true);
}

} // namespace Markdown::RepairHandlers
