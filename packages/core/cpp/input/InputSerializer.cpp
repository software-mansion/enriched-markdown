#include "InputInternal.hpp"
#include "InputUnicode.hpp"
#include <algorithm>
#include <array>
#include <climits>
#include <cstddef>
#include <string>

// Plain text and ranges to markdown. Ranges may overlap but delimiters must
// nest, so the writer keeps a stack of open segments and drops styles md4c
// would not read back.
namespace Markdown::Input {

namespace {

constexpr size_t kNone = static_cast<size_t>(-1);

constexpr const char16_t *kTableRowPrefix = u"| ";

constexpr int kNoQuote = -2;
constexpr int kPlainQuote = -1;

const char16_t *openingDelimiter(StyleType type) {
  switch (type) {
    case StyleType::Strong:
      return u"**";
    case StyleType::Em:
      return u"*";
    case StyleType::Underline:
      return u"_";
    case StyleType::Strikethrough:
      return u"~~";
    case StyleType::Link:
      return u"[";
    case StyleType::Spoiler:
      return u"||";
    case StyleType::Image:
      return u"![";
  }
  return u"";
}

bool hasBalancedParens(std::u16string_view url) {
  int depth = 0;
  for (char16_t c : url) {
    if (c == u'(') {
      depth++;
    } else if (c == u')' && --depth < 0) {
      return false;
    }
  }
  return depth == 0;
}

// Bare, unless the url has whitespace, unbalanced parens or a leading "<": then
// in angle brackets. "\" is doubled and an entity-starting "&" escaped in both
// forms. Line endings are percent-encoded: no form allows them, and `serialize`
// relies on the line count.
std::u16string linkDestination(std::u16string_view url) {
  std::u16string escaped;
  escaped.reserve(url.size());
  bool hasWhitespace = false;
  for (size_t i = 0; i < url.size(); i++) {
    const char16_t c = url[i];
    switch (c) {
      case u'\\':
        escaped += u"\\\\";
        break;
      case u'&':
        if (startsEntity(url, i, url.size())) {
          escaped.push_back(u'\\');
        }
        escaped.push_back(c);
        break;
      case u'\r':
        escaped += u"%0D";
        break;
      case u'\n':
        escaped += u"%0A";
        break;
      default:
        hasWhitespace = hasWhitespace || isJsWhitespace(c);
        escaped.push_back(c);
    }
  }
  if (!hasWhitespace && hasBalancedParens(escaped) && (escaped.empty() || escaped.front() != u'<')) {
    return escaped;
  }
  std::u16string wrapped = u"<";
  for (char16_t c : escaped) {
    if (c == u'<' || c == u'>') {
      wrapped.push_back(u'\\');
    }
    wrapped.push_back(c);
  }
  wrapped.push_back(u'>');
  return wrapped;
}

std::u16string imageDescription(std::u16string_view alt) {
  std::u16string escaped;
  escaped.reserve(alt.size());
  for (size_t i = 0; i < alt.size(); i++) {
    const char16_t c = alt[i];
    if (c == u'\n' || c == u'\r') {
      escaped.push_back(u' ');
      continue;
    }
    if (needsInlineEscape(alt, i, alt.size())) {
      escaped.push_back(u'\\');
    }
    escaped.push_back(c);
  }
  return escaped;
}

// For styles over the same text, lower is outer. Links and spoilers go outside
// font styles: "[**docs**](u)s" parses, "**[docs](u)**s" does not.
int nestingPriority(StyleType type) {
  switch (type) {
    case StyleType::Link:
      return 0;
    case StyleType::Spoiler:
      return 1;
    case StyleType::Em:
      return 2;
    case StyleType::Strong:
      return 3;
    case StyleType::Underline:
      return 4;
    case StyleType::Strikethrough:
      return 5;
    case StyleType::Image:
      return 6;
  }
  return 7;
}

// The part of a range on one line, trimmed of whitespace so its delimiters
// flank.
struct Segment {
  StyleType type;
  const FormattingRange *range;
  size_t start;
  size_t end;
};

// One end of a segment, with the delimiter written there.
struct Event {
  size_t position;
  bool isOpening;
  StyleType type;
  const FormattingRange *range;
  size_t segment; // index into the segment list
};

// At a shared start, the segment that closes last opens first.
bool opensOutside(const Segment &a, const Segment &b) {
  if (a.end != b.end) {
    return a.end > b.end;
  }
  return nestingPriority(a.type) < nestingPriority(b.type);
}

// Whitespace as `\s` matches it, a unit at a time.
bool isWhitespaceAt(std::u16string_view text, size_t index) {
  return index < text.size() && isJsWhitespace(text[index]);
}

// Leftmost line containing `position`.
size_t lineAt(const std::vector<size_t> &lineStarts, size_t position) {
  size_t low = 0;
  size_t high = lineStarts.size();
  while (low < high) {
    const size_t mid = low + (high - low) / 2;
    const size_t nextStart = mid + 1 < lineStarts.size() ? lineStarts[mid + 1] : kNone;
    if (nextStart < position + 1) {
      low = mid + 1;
    } else {
      high = mid;
    }
  }
  return low;
}

// Inline runs can't cross lines ("- **a\n- b**" is not one bold run), so each
// range is split into one segment per line. Sorted by start.
std::vector<Segment> lineSegments(std::u16string_view text, const std::vector<FormattingRange> &ranges,
                                  const std::vector<size_t> &lineStarts, const std::vector<char> &codeLines,
                                  const std::vector<char> &tableLines) {
  const auto lineEnd = [&](size_t line) { return lineEndOf(text, lineStarts, line); };
  std::vector<Segment> segments;
  bool sorted = true;
  // The line of the last range's start; only a range starting behind it is
  // looked up.
  size_t cursor = 0;
  for (const FormattingRange &range : ranges) {
    const size_t rangeEnd = std::min<size_t>(range.end, text.size());
    size_t start = std::min<size_t>(range.start, text.size());
    if (start >= rangeEnd) {
      continue;
    }
    if (range.type == StyleType::Image && (range.end - range.start != 1 || text[start] != kImagePlaceholder)) {
      continue;
    }
    if (start < lineStarts[cursor]) {
      cursor = lineAt(lineStarts, start);
    }
    while (lineEnd(cursor) < start) {
      cursor++;
    }
    for (size_t line = cursor; start < rangeEnd; line++) {
      const size_t end = std::min(lineEnd(line), rangeEnd);
      if (line < codeLines.size() && codeLines[line] && range.type != StyleType::Image) {
        start = end + 1;
        continue;
      }
      // A run can't cross cells either.
      const bool cells = line < tableLines.size() && tableLines[line];
      for (size_t partStart = start; partStart < end;) {
        const size_t separator =
            cells ? text.substr(0, end).find(kTableCellSeparator, partStart) : std::u16string_view::npos;
        const size_t partEnd = std::min(separator, end);
        size_t from = partStart;
        size_t to = partEnd;
        while (from < to && isWhitespaceAt(text, from)) {
          from++;
        }
        while (to > from && isWhitespaceAt(text, to - 1)) {
          to--;
        }
        if (from < to) {
          sorted = sorted && (segments.empty() || segments.back().start <= from);
          segments.push_back({range.type, &range, from, to});
        }
        partStart = partEnd + 1;
      }
      start = end + 1;
    }
  }
  if (!sorted) {
    // Only multi-line ranges break the order.
    std::stable_sort(segments.begin(), segments.end(),
                     [](const Segment &a, const Segment &b) { return a.start < b.start; });
  }
  return segments;
}

// The delimiters in output order. When a segment closes, those opened inside it
// close too and reopen after it, at the next non-whitespace character.
std::vector<Event> nestedEvents(std::u16string_view text, const std::vector<Segment> &segments) {
  std::vector<Event> events;
  events.reserve(segments.size() * 2);
  std::vector<size_t> stack;
  std::vector<size_t> opening;
  size_t next = 0;
  while (next < segments.size() || !stack.empty()) {
    size_t position = next < segments.size() ? segments[next].start : kNone;
    size_t deepest = kNone;
    for (size_t i = 0; i < stack.size(); i++) {
      const size_t end = segments[stack[i]].end;
      if (end < position) {
        position = end;
        deepest = i;
      } else if (end == position && deepest == kNone) {
        deepest = i;
      }
    }

    if (deepest != kNone) {
      while (stack.size() > deepest) {
        const size_t index = stack.back();
        stack.pop_back();
        const Segment &segment = segments[index];
        events.push_back({position, false, segment.type, segment.range, index});
        if (segment.end > position) {
          opening.push_back(index);
        }
      }
    }
    while (next < segments.size() && segments[next].start == position) {
      opening.push_back(next++);
    }
    if (opening.empty()) {
      continue;
    }

    // Only reopened segments can start on whitespace.
    size_t openAt = position;
    while (isWhitespaceAt(text, openAt)) {
      openAt++;
    }
    std::stable_sort(opening.begin(), opening.end(),
                     [&](size_t a, size_t b) { return opensOutside(segments[a], segments[b]); });
    for (size_t index : opening) {
      stack.push_back(index);
      const Segment &segment = segments[index];
      events.push_back({openAt, true, segment.type, segment.range, index});
    }
    opening.clear();
  }
  return events;
}

// Adjacent "*" and "**" are one delimiter run to md4c, flanking as a whole
// ("***a***b" is bold italic "a"). Any other delimiter counts as punctuation.
bool isStarDelimiter(StyleType type) {
  return type == StyleType::Em || type == StyleType::Strong;
}

Neighbor neighborBefore(std::u16string_view text, const std::vector<Event> &events, size_t index) {
  const size_t position = events[index].position;
  const bool star = isStarDelimiter(events[index].type);
  for (size_t i = index; i-- > 0 && events[i].position == position;) {
    if (!star || !isStarDelimiter(events[i].type)) {
      return Neighbor::Punctuation;
    }
  }
  if (position == 0 || text[position - 1] == u'\n') {
    return Neighbor::Whitespace;
  }
  // The whole code point, so an emoji is classified as one.
  const bool pairTail = isLowSurrogate(text[position - 1]) && position >= 2;
  const size_t from = pairTail ? position - 2 : position - 1;
  return classify(text.substr(from, position - from));
}

Neighbor neighborAfter(std::u16string_view text, const std::vector<Event> &events, size_t index) {
  const size_t position = events[index].position;
  const bool star = isStarDelimiter(events[index].type);
  for (size_t i = index + 1; i < events.size() && events[i].position == position; i++) {
    if (!star || !isStarDelimiter(events[i].type)) {
      return Neighbor::Punctuation;
    }
  }
  if (position >= text.size() || text[position] == u'\n') {
    return Neighbor::Whitespace;
  }
  const bool pair = isHighSurrogate(text[position]) && position + 1 < text.size() && isLowSurrogate(text[position + 1]);
  return classify(text.substr(position, pair ? 2 : 1));
}

// Whether md4c reads the delimiter as an opener (or closer), as measured
// against the parser:
// - "*", "**": CommonMark left/right flanking.
// - "_", "~~": not inside a word.
// - "||", links and images: always.
bool isFlanking(StyleType type, bool isOpening, Neighbor before, Neighbor after) {
  const Neighbor inner = isOpening ? after : before;
  const Neighbor outer = isOpening ? before : after;
  switch (type) {
    case StyleType::Em:
    case StyleType::Strong:
      return inner != Neighbor::Whitespace && (inner != Neighbor::Punctuation || outer != Neighbor::Word);
    case StyleType::Underline:
    case StyleType::Strikethrough:
      return inner != Neighbor::Whitespace && outer != Neighbor::Word;
    case StyleType::Spoiler:
    case StyleType::Link:
    case StyleType::Image:
      return true;
  }
  return true;
}

// The segments whose delimiters md4c would not read as one, by segment index.
std::vector<char> unflankedSegments(std::u16string_view text, const std::vector<Event> &events, size_t segmentCount,
                                    bool &any) {
  std::vector<char> unflanked(segmentCount, 0);
  any = false;
  for (size_t i = 0; i < events.size(); i++) {
    const Event &event = events[i];
    if (event.type != StyleType::Link && event.type != StyleType::Spoiler && event.type != StyleType::Image &&
        !isFlanking(event.type, event.isOpening, neighborBefore(text, events, i), neighborAfter(text, events, i))) {
      unflanked[event.segment] = 1;
      any = true;
    }
  }
  return unflanked;
}

// Drops segments md4c wouldn't read back ("**Note:**text") and retries: losing
// a style beats leaving literal delimiters in the text.
std::vector<Event> inlineEvents(std::u16string_view text, const std::vector<FormattingRange> &ranges,
                                const std::vector<size_t> &lineStarts, const std::vector<char> &codeLines,
                                const std::vector<char> &tableLines, std::vector<Segment> &segments) {
  segments = lineSegments(text, ranges, lineStarts, codeLines, tableLines);
  while (true) {
    std::vector<Event> events = nestedEvents(text, segments);
    bool any = false;
    const std::vector<char> unreadable = unflankedSegments(text, events, segments.size(), any);
    if (!any) {
      return events;
    }
    std::vector<Segment> kept;
    kept.reserve(segments.size());
    for (size_t i = 0; i < segments.size(); i++) {
      if (!unreadable[i]) {
        kept.push_back(segments[i]);
      }
    }
    segments = std::move(kept);
  }
}

// Escapes a "!" right before a link's "[", which would make it an image, unless
// another delimiter sits between them. Merged into the sorted `escapes`.
std::vector<uint32_t> withImageMarkerEscapes(std::vector<uint32_t> escapes, std::u16string_view text,
                                             const std::vector<Event> &events) {
  std::vector<uint32_t> markers;
  for (size_t i = 0; i < events.size(); i++) {
    const Event &event = events[i];
    if (event.isOpening && event.type == StyleType::Link && event.position >= 1 && event.position - 1 < text.size() &&
        text[event.position - 1] == u'!' && (i == 0 || events[i - 1].position != event.position)) {
      markers.push_back(static_cast<uint32_t>(event.position - 1));
    }
  }
  if (markers.empty()) {
    return escapes;
  }
  std::vector<uint32_t> merged;
  merged.reserve(escapes.size() + markers.size());
  size_t m = 0;
  for (uint32_t at : escapes) {
    for (; m < markers.size() && markers[m] < at; m++) {
      merged.push_back(markers[m]);
    }
    merged.push_back(at);
  }
  for (; m < markers.size(); m++) {
    merged.push_back(markers[m]);
  }
  return merged;
}

std::vector<uint32_t> withoutEscapesOnCodeLines(const std::vector<uint32_t> &escapes,
                                                const std::vector<size_t> &lineStarts,
                                                const std::vector<char> &codeLines) {
  std::vector<uint32_t> kept;
  kept.reserve(escapes.size());
  size_t line = 0;
  for (uint32_t at : escapes) {
    while (line + 1 < lineStarts.size() && lineStarts[line + 1] <= at) {
      line++;
    }
    if (line >= codeLines.size() || !codeLines[line]) {
      kept.push_back(at);
    }
  }
  return kept;
}

// What a table row's line needs beyond its prefix, indexed like `lineStarts`:
// whether the line is a row, and what closes it.
struct TableLines {
  std::vector<char> rows;
  std::vector<std::u16string> suffixes;
};

std::u16string withEscapedPipes(std::u16string_view text) {
  std::u16string escaped;
  escaped.reserve(text.size());
  for (char16_t c : text) {
    if (c == u'|') {
      escaped.push_back(u'\\');
    }
    escaped.push_back(c);
  }
  return escaped;
}

// `linePrefixes` and `codeLines` are indexed like `lineStarts`. A marker goes
// before its line's first character, ahead of any delimiter opening there. On a
// table row each cell separator is written as " | ", and the row's suffix goes
// after any delimiter closing at its end.
std::u16string writeMarkdown(std::u16string_view text, const std::vector<Event> &events,
                             const std::vector<size_t> &lineStarts, const std::vector<std::u16string> &linePrefixes,
                             const std::vector<char> &codeLines, const TableLines &table) {
  std::u16string markdown;
  markdown.reserve(text.size() + text.size() / 8 + 16);
  size_t written = 0;
  size_t nextLine = 0;
  std::vector<uint32_t> escapes = withImageMarkerEscapes(markdownEscapePositions(text), text, events);
  if (!codeLines.empty()) {
    escapes = withoutEscapesOnCodeLines(escapes, lineStarts, codeLines);
  }
  std::vector<size_t> cellBreaks;
  for (size_t line = 0; line < table.rows.size(); line++) {
    if (!table.rows[line]) {
      continue;
    }
    const std::u16string_view row = text.substr(0, lineEndOf(text, lineStarts, line));
    for (size_t at = row.find(kTableCellSeparator, lineStarts[line]); at != std::u16string_view::npos;
         at = row.find(kTableCellSeparator, at + 1)) {
      cellBreaks.push_back(at);
    }
  }
  size_t nextEscape = 0;
  size_t nextBreak = 0;
  const auto copyText = [&](size_t end) {
    while (true) {
      const size_t escapeAt = nextEscape < escapes.size() ? escapes[nextEscape] : kNone;
      const size_t breakAt = nextBreak < cellBreaks.size() ? cellBreaks[nextBreak] : kNone;
      const size_t at = std::min(escapeAt, breakAt);
      if (at >= end) {
        break;
      }
      markdown.append(text.substr(written, at - written));
      if (at == breakAt) {
        markdown.append(u" | ");
        written = at + 1;
        nextBreak++;
      } else {
        markdown.push_back(u'\\');
        written = at;
        nextEscape++;
      }
    }
    if (end > written) {
      markdown.append(text.substr(written, end - written));
      written = end;
    }
  };
  // The line whose suffix is still to write.
  size_t openRow = kNone;
  const auto closeRow = [&]() {
    copyText(lineEndOf(text, lineStarts, openRow));
    markdown.append(table.suffixes[openRow]);
    openRow = kNone;
  };
  const auto copyTo = [&](size_t position) {
    for (; nextLine < lineStarts.size() && lineStarts[nextLine] <= position; nextLine++) {
      if (openRow != kNone) {
        closeRow();
      }
      if (nextLine < linePrefixes.size() && !linePrefixes[nextLine].empty()) {
        copyText(lineStarts[nextLine]);
        markdown.append(linePrefixes[nextLine]);
      }
      if (nextLine < table.suffixes.size() && !table.suffixes[nextLine].empty()) {
        openRow = nextLine;
      }
    }
    copyText(position);
  };
  const auto destination = [&](std::u16string_view url) {
    std::u16string written = linkDestination(url);
    const bool inRow = nextLine > 0 && nextLine - 1 < table.rows.size() && table.rows[nextLine - 1];
    if (inRow) {
      return withEscapedPipes(written);
    }
    return written;
  };

  for (const Event &event : events) {
    copyTo(event.position);
    if (event.isOpening) {
      markdown.append(openingDelimiter(event.type));
      if (event.type == StyleType::Image) {
        markdown.append(imageDescription(event.range->alt));
        written = event.position + 1;
      }
    } else if (event.type == StyleType::Link || event.type == StyleType::Image) {
      markdown.append(u"](");
      markdown.append(destination(event.range->url));
      markdown.push_back(u')');
    } else {
      markdown.append(openingDelimiter(event.type));
    }
  }
  copyTo(text.size());
  if (openRow != kNone) {
    closeRow();
  }
  return markdown;
}

std::u16string serializeEvents(std::u16string_view text, const std::vector<FormattingRange> &ranges,
                               const std::vector<size_t> &lineStarts, const std::vector<std::u16string> &linePrefixes,
                               const std::vector<char> &codeLines, const TableLines &table) {
  std::vector<Segment> segments;
  const std::vector<Event> events =
      ranges.empty() ? std::vector<Event>() : inlineEvents(text, ranges, lineStarts, codeLines, table.rows, segments);
  return writeMarkdown(text, events, lineStarts, linePrefixes, codeLines, table);
}

size_t cellCount(std::u16string_view text, size_t lineStart, size_t lineEnd) {
  const std::u16string_view line = text.substr(lineStart, lineEnd - lineStart);
  return 1 + static_cast<size_t>(std::count(line.begin(), line.end(), kTableCellSeparator));
}

// The row under a table's header: one cell per column, with its alignment.
std::u16string tableDelimiterRow(size_t columns, std::u16string_view alignments) {
  std::u16string row = u"|";
  for (size_t column = 0; column < columns; column++) {
    switch (column < alignments.size() ? alignments[column] : u'-') {
      case u'l':
        row += u" :-- |";
        break;
      case u'c':
        row += u" :-: |";
        break;
      case u'r':
        row += u" --: |";
        break;
      default:
        row += u" --- |";
    }
  }
  return row;
}

std::u16string codeFence(std::u16string_view text, const std::vector<size_t> &lineStarts, size_t firstLine,
                         size_t lastLine) {
  size_t longest = 2;
  for (size_t line = firstLine; line <= lastLine; line++) {
    const size_t end = lineEndOf(text, lineStarts, line);
    size_t at = lineStarts[line];
    while (at < end && (text[at] == u' ' || text[at] == u'\t')) {
      at++;
    }
    size_t run = at;
    while (run < end && text[run] == u'`') {
      run++;
    }
    longest = std::max(longest, run - at);
  }
  return std::u16string(longest + 1, u'`');
}

std::u16string fenceInfo(std::u16string_view language) {
  std::u16string info;
  for (size_t i = 0; i < language.size(); i++) {
    const char16_t c = language[i];
    if (c == u'`' || isJsWhitespace(c)) {
      continue;
    }
    if (c == u'\\' || (c == u'&' && startsEntity(language, i, language.size()))) {
      info.push_back(u'\\');
    }
    info.push_back(c);
  }
  return info;
}

bool isListItem(BlockType type) {
  return type == BlockType::UnorderedListItem || type == BlockType::OrderedListItem || type == BlockType::TaskListItem;
}

int quoteKindOf(const BlockRange &block) {
  if (block.type == BlockType::Blockquote) {
    return kPlainQuote;
  }
  if (block.type != BlockType::Admonition) {
    return kNoQuote;
  }
  return block.level < kAdmonitionKindCount ? block.level : 0;
}

std::u16string admonitionLine(int kind) {
  std::u16string line = u"> [!";
  for (char16_t c : kAdmonitionWords[static_cast<size_t>(kind)]) {
    line.push_back(static_cast<char16_t>(c - u'a' + u'A'));
  }
  return line + u"]\n";
}

// Width of "- " or "1. ", the narrowest markers a list item can carry.
constexpr int kSingleDigitMarkerWidth = 3;
constexpr size_t kTaskMarkWidth = 4;

// A nested item is indented to its parent's content column ("1. " and "10. "
// differ) or it de-nests. Depth is clamped so it can't turn into a code block.
std::u16string listIndent(uint8_t level, int parentContentColumn) {
  const int depth = std::min<int>(level, kMaxListDepth);
  if (depth == 0) {
    return {};
  }
  return std::u16string(
      static_cast<size_t>(parentContentColumn >= 0 ? parentContentColumn : kSingleDigitMarkerWidth * depth), u' ');
}

} // namespace

std::u16string markdownLinePrefix(const BlockRange &block, int parentContentColumn) {
  switch (block.type) {
    case BlockType::Paragraph:
      return {};
    case BlockType::UnorderedListItem:
      return listIndent(block.level, parentContentColumn) + u"- ";
    case BlockType::OrderedListItem: {
      std::u16string prefix = listIndent(block.level, parentContentColumn);
      for (char c : std::to_string(block.ordinal)) {
        prefix.push_back(static_cast<char16_t>(c));
      }
      return prefix + u". ";
    }
    case BlockType::TaskListItem:
      return listIndent(block.level, parentContentColumn) + (block.checked ? u"- [x] " : u"- [ ] ");
    case BlockType::H1:
    case BlockType::H2:
    case BlockType::H3:
    case BlockType::H4:
    case BlockType::H5:
    case BlockType::H6:
      // The level comes from the type, not from `level`.
      return std::u16string(static_cast<size_t>(block.type) - static_cast<size_t>(BlockType::H1) + 1, u'#') + u" ";
    case BlockType::Blockquote:
    case BlockType::Admonition:
      return u"> ";
    case BlockType::CodeBlock:
      return {};
    case BlockType::TableRow:
      return kTableRowPrefix;
  }
  return {};
}

std::u16string serializeInline(std::u16string_view text, const std::vector<FormattingRange> &ranges) {
  return serializeEvents(text, ranges, ranges.empty() ? std::vector<size_t>() : lineStartsOf(text), {}, {}, {});
}

// Markers and delimiters are written in one sweep, which relies on no delimiter
// holding a line ending.
std::u16string serialize(std::u16string_view plainText, const std::vector<FormattingRange> &formattingRanges,
                         const std::vector<BlockRange> &blockRanges) {
  try {
    if (blockRanges.empty()) {
      return serializeInline(plainText, formattingRanges);
    }

    const std::u16string_view text = plainText;
    const std::vector<size_t> lineStarts = lineStartsOf(text);
    const size_t lineCount = lineStarts.size();
    const auto lineEnd = [&](size_t line) { return lineEndOf(text, lineStarts, line); };
    std::vector<std::u16string> linePrefixes(lineCount);
    // Per line: its item's depth, INT_MAX for a heading, a quote or code, -1 for
    // a paragraph.
    std::vector<int> lineDepths(lineCount, -1);
    std::vector<int> quoteKinds(lineCount, kNoQuote);
    std::vector<char> itemLines(lineCount, 0);
    std::vector<char> codeLines(lineCount, 0);
    std::vector<const std::u16string *> codeLanguages(lineCount, nullptr);
    TableLines table;
    std::vector<const std::u16string *> tableAlignments;
    // A marker-only line is an empty item unless it continues paragraph text
    // above it ("a\n-" is a setext underline).
    const auto startsEmptyItem = [&](size_t line, int depth) {
      return line == 0 || lineEnd(line - 1) == lineStarts[line - 1] || lineDepths[line - 1] >= depth;
    };

    // Content column of the last item at each depth, or -1.
    std::array<int, kMaxListDepth + 1> listContentColumns;
    listContentColumns.fill(-1);
    // First line of the last block given a marker.
    size_t cursor = 0;

    for (const BlockRange &block : blockRanges) {
      const bool item = isListItem(block.type);
      const bool task = block.type == BlockType::TaskListItem;
      const int quoteKind = quoteKindOf(block);
      const bool quote = quoteKind != kNoQuote;
      const bool code = block.type == BlockType::CodeBlock;
      const bool row = block.type == BlockType::TableRow;
      const int depth = item ? std::min<int>(block.level, kMaxListDepth) : 0;
      const std::u16string prefix = markdownLinePrefix(block, depth == 0 ? 0 : listContentColumns[depth - 1]);
      if (item) {
        listContentColumns[depth] = static_cast<int>(prefix.size() - (task ? kTaskMarkWidth : 0));
      }
      if (prefix.empty() && !code) {
        continue;
      }
      if (row && table.rows.empty()) {
        table.rows.assign(lineCount, 0);
        table.suffixes.resize(lineCount);
        tableAlignments.assign(lineCount, nullptr);
      }

      const bool isZeroLength = block.end == block.start;
      // The block's first line: walk forward, or search when it starts behind.
      if (cursor > 0 && lineEnd(cursor - 1) >= block.start) {
        size_t low = 0;
        size_t high = lineCount;
        while (low < high) {
          const size_t mid = low + (high - low) / 2;
          if (lineEnd(mid) < block.start) {
            low = mid + 1;
          } else {
            high = mid;
          }
        }
        cursor = low;
      }
      while (cursor < lineCount && lineEnd(cursor) < block.start) {
        cursor++;
      }
      for (size_t line = cursor; line < lineCount; line++) {
        const size_t lineStart = lineStarts[line];
        const bool overlaps = isZeroLength ? lineStart == block.start : lineStart < block.end;
        if (!overlaps) {
          break;
        }
        lineDepths[line] = item ? depth : INT_MAX;
        if (code) {
          codeLines[line] = 1;
          if (codeLanguages[line] == nullptr || codeLanguages[line]->empty()) {
            codeLanguages[line] = &block.language;
          }
          continue;
        }
        if (row) {
          table.rows[line] = 1;
          tableAlignments[line] = &block.alignments;
          continue;
        }
        // Leave bare an empty item md4c wouldn't read back as one.
        if (item && !task && lineEnd(line) == lineStart && !startsEmptyItem(line, depth)) {
          continue;
        }
        if (quote) {
          quoteKinds[line] = quoteKind;
        }
        itemLines[line] = itemLines[line] || item;
        const bool emptyQuoteLine = quote && lineEnd(line) == lineStart;
        linePrefixes[line] = (emptyQuoteLine ? std::u16string(u">") : prefix) + linePrefixes[line];
      }
    }

    // A line is a row of one table or nothing else.
    for (size_t line = 0; line < table.rows.size(); line++) {
      if (codeLines[line]) {
        table.rows[line] = 0;
      } else if (table.rows[line]) {
        linePrefixes[line].clear();
        quoteKinds[line] = kNoQuote;
      }
    }

    const auto quoteKindAt = [&](size_t line) { return codeLines[line] ? kNoQuote : quoteKinds[line]; };
    for (size_t line = 0; line < lineCount; line++) {
      const int kind = quoteKindAt(line);
      if (kind > kPlainQuote && (line == 0 || quoteKindAt(line - 1) != kind)) {
        linePrefixes[line] = admonitionLine(kind) + linePrefixes[line];
      }
    }

    std::u16string closingFence;
    for (size_t line = 0; line < lineCount; line++) {
      if (!codeLines[line]) {
        continue;
      }
      const size_t first = line;
      const std::u16string *language = codeLanguages[line];
      for (; line + 1 < lineCount && codeLines[line + 1]; line++) {
        if (language->empty()) {
          language = codeLanguages[line + 1];
        }
      }
      for (size_t codeLine = first; codeLine <= line; codeLine++) {
        linePrefixes[codeLine].clear();
        quoteKinds[codeLine] = kNoQuote;
        itemLines[codeLine] = 0;
      }
      const std::u16string fence = codeFence(text, lineStarts, first, line);
      linePrefixes[first] = fence + fenceInfo(*language) + u"\n";
      if (line + 1 < lineCount) {
        linePrefixes[line + 1] = fence + u"\n" + linePrefixes[line + 1];
      } else {
        closingFence = u"\n" + fence;
      }
    }

    const auto isBlankLine = [&](size_t line) {
      for (size_t i = lineStarts[line]; i < lineEnd(line); i++) {
        if (text[i] != u' ' && text[i] != u'\t') {
          return false;
        }
      }
      return true;
    };
    const auto continuesItem = [&](size_t line) {
      return itemContinuationIndentOf(text.substr(lineStarts[line]), {u'\t', u' '}) == kItemContinuationIndent;
    };

    // Adjacent rows are one table: every row gets as many cells as the widest
    // and the first is followed by the delimiter row. One more blank line goes
    // between a table and the text next to it, since md4c reads any line under
    // a table as another row and takes no table right under a paragraph. Two
    // tables have a blank line between them already.
    const auto isEmptyParagraph = [&](size_t line) { return lineDepths[line] == -1 && isBlankLine(line); };
    for (size_t line = 0; line < table.rows.size(); line++) {
      if (!table.rows[line]) {
        continue;
      }
      const size_t first = line;
      size_t columns = 0;
      const std::u16string *alignments = tableAlignments[line];
      for (;; line++) {
        columns = std::max(columns, cellCount(text, lineStarts[line], lineEnd(line)));
        if (alignments->empty()) {
          alignments = tableAlignments[line];
        }
        if (line + 1 >= lineCount || !table.rows[line + 1]) {
          break;
        }
      }
      for (size_t rowLine = first; rowLine <= line; rowLine++) {
        std::u16string &suffix = table.suffixes[rowLine];
        for (size_t cells = cellCount(text, lineStarts[rowLine], lineEnd(rowLine)); cells < columns; cells++) {
          suffix += u" | ";
        }
        suffix += u" |";
        linePrefixes[rowLine] += kTableRowPrefix;
      }
      table.suffixes[first] += u"\n" + tableDelimiterRow(columns, *alignments);
      size_t above = first;
      while (above > 0 && isEmptyParagraph(above - 1)) {
        above--;
      }
      if (above > 0 && !table.rows[above - 1]) {
        // After a fence that closes a code block above.
        linePrefixes[first].insert(linePrefixes[first].size() - std::char_traits<char16_t>::length(kTableRowPrefix),
                                   u"\n");
      }
      size_t below = line + 1;
      while (below < lineCount && isEmptyParagraph(below)) {
        below++;
      }
      if (below < lineCount && !table.rows[below]) {
        linePrefixes[line + 1] = u"\n" + linePrefixes[line + 1];
      }
    }

    for (size_t line = 1; line < lineCount; line++) {
      const int above = quoteKinds[line - 1];
      if (above == kNoQuote && !itemLines[line - 1]) {
        continue;
      }
      const auto startsOtherQuote = [&](size_t at) {
        return above != kNoQuote && quoteKinds[at] != kNoQuote && quoteKinds[at] != above;
      };
      if (quoteKinds[line] != kNoQuote || itemLines[line]) {
        if (startsOtherQuote(line)) {
          linePrefixes[line] = u"\n" + linePrefixes[line];
        }
        continue;
      }
      size_t next = line;
      while (next < lineCount && linePrefixes[next].empty() && isBlankLine(next)) {
        next++;
      }
      if (next == lineCount) {
        continue;
      }
      if (linePrefixes[next].empty() ? above != kNoQuote || !continuesItem(next) : startsOtherQuote(next)) {
        linePrefixes[line] = u"\n";
      }
    }

    return serializeEvents(text, formattingRanges, lineStarts, linePrefixes, codeLines, table) + closingFence;
  } catch (...) {
    return std::u16string(plainText);
  }
}

} // namespace Markdown::Input
