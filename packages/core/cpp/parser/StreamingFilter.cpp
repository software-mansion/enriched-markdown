#include "StreamingFilter.hpp"
#include "BlockKinds.hpp"
#include "TextScan.hpp"
#include <algorithm>
#include <cctype>
#include <string_view>
#include <vector>

namespace Markdown {

namespace {

constexpr size_t npos = std::string_view::npos;

// One line of the document, a view into it, split once per call.
struct Line {
  std::string_view text;
  size_t offset; // of its first character in the document
  bool code;     // inside a fenced code block, fence lines included
  bool opensFence = false;
};
using Lines = std::vector<Line>;

// The part of the document still shown, and its lines. Every rule below cuts
// the document at a line start or inside the last paragraph, so the lines are
// truncated instead of split again.
struct Document {
  std::string_view text;
  Lines lines;
  // Shown after `text`: a table's delimiter row while its own is still arriving.
  std::string appended;
  size_t headerBytes = 0;

  void cutAtLine(size_t index) {
    size_t offset = lines[index].offset;
    text = text.substr(0, offset);
    lines.resize(index);
    // The text now ends with the newline before the cut line, or is empty.
    lines.push_back({std::string_view(), offset, false});
  }

  void cutInLine(size_t index, size_t column) {
    text = text.substr(0, lines[index].offset + column);
    lines.resize(index + 1);
    lines[index].text = lines[index].text.substr(0, column);
  }
};

Lines splitLines(std::string_view text) {
  Lines lines;
  size_t start = 0;
  while (true) {
    size_t end = text.find('\n', start);
    if (end == npos) {
      lines.push_back({text.substr(start), start, false});
      return lines;
    }
    lines.push_back({text.substr(start, end - start), start, false});
    start = end + 1;
  }
}

std::string_view trim(std::string_view text) {
  size_t start = 0;
  while (start < text.size() && isWhitespace(text[start]))
    start++;
  size_t end = text.size();
  while (end > start && isWhitespace(text[end - 1]))
    end--;
  return text.substr(start, end - start);
}

size_t leadingSpaces(std::string_view text) {
  size_t i = 0;
  while (i < text.size() && text[i] == ' ')
    i++;
  return i;
}

// ---- containers

// A line without its blockquote markers.
struct Quoted {
  std::string_view body;
  size_t depth;
};

Quoted stripQuotes(std::string_view line) {
  size_t depth = 0;
  size_t i = 0;
  while (true) {
    size_t j = i;
    while (j < line.size() && line[j] == ' ' && j - i < 3)
      j++;
    if (j >= line.size() || line[j] != '>')
      break;
    depth++;
    j++;
    if (j < line.size() && (line[j] == ' ' || line[j] == '\t'))
      j++;
    i = j;
  }
  return {line.substr(i), depth};
}

// A line that holds only quote markers ends a paragraph like an empty line.
bool lineIsBlank(const Line &line) {
  return isBlank(stripQuotes(line.text).body);
}

// The width of a list item marker at the start of `body` with the spaces after
// it (the column the item's content starts at), or 0.
size_t listMarkerWidth(std::string_view body) {
  size_t i = leadingSpaces(body);
  if (i > 3 || i >= body.size())
    return 0;
  size_t m = i;
  if (body[m] == '-' || body[m] == '*' || body[m] == '+') {
    m++;
  } else {
    size_t digits = m;
    while (digits < body.size() && digits - m < 9 && std::isdigit(static_cast<unsigned char>(body[digits])))
      digits++;
    if (digits == m || digits >= body.size() || (body[digits] != '.' && body[digits] != ')'))
      return 0;
    m = digits + 1;
  }
  if (m == body.size())
    return m;
  if (body[m] != ' ' && body[m] != '\t')
    return 0;
  size_t content = m;
  while (content < body.size() && body[content] == ' ' && content - m < 4)
    content++;
  return content;
}

size_t indentColumns(std::string_view text) {
  size_t columns = 0;
  for (char ch : text) {
    if (ch == ' ')
      columns++;
    else if (ch == '\t')
      columns += 4 - columns % 4;
    else
      break;
  }
  return columns;
}

std::string_view afterIndent(std::string_view text, size_t columns) {
  size_t column = 0;
  size_t i = 0;
  while (i < text.size() && column < columns && (text[i] == ' ' || text[i] == '\t')) {
    column += text[i] == '\t' ? 4 - column % 4 : 1;
    i++;
  }
  return text.substr(i);
}

// ---- fenced code, in one forward scan

struct FenceMarker {
  char ch = 0;
  size_t length = 0;
  std::string_view info;
};

bool parseFenceMarker(std::string_view line, FenceMarker &out) {
  size_t i = 0;
  while (i < line.size() && line[i] == ' ' && i < 3)
    i++;
  if (i >= line.size())
    return false;
  char ch = line[i];
  if (ch != '`' && ch != '~')
    return false;
  size_t run = 0;
  while (i < line.size() && line[i] == ch) {
    i++;
    run++;
  }
  if (run < 3)
    return false;
  std::string_view info = line.substr(i);
  if (ch == '`' && info.find('`') != npos)
    return false;
  out = {ch, run, info};
  return true;
}

// Marks the fenced code lines and returns the opening line of a fence still
// open at the end, or npos. Fences inside blockquotes and list items count: a
// quoted fence closes with its quote, a listed one when a line leaves the
// item's indent.
size_t scanFences(Lines &lines) {
  size_t openFence = npos;
  struct {
    char ch = 0;
    size_t length = 0;
    size_t depth = 0;
    size_t indent = 0;
  } fence;
  bool inFence = false;
  size_t listIndent = 0; // content column of the list item being continued
  for (size_t i = 0; i < lines.size(); i++) {
    Quoted quoted = stripQuotes(lines[i].text);
    std::string_view body = quoted.body;
    bool blank = isBlank(body);
    size_t lead = indentColumns(body);
    if (inFence) {
      // A blank last line has not streamed its quote markers in yet, so it cannot
      // end a quoted fence.
      bool undecided = i + 1 == lines.size() && isBlank(lines[i].text);
      bool containerEnded = !undecided && (quoted.depth < fence.depth || (!blank && lead < fence.indent));
      if (!containerEnded) {
        lines[i].code = true;
        FenceMarker marker;
        if (!blank && parseFenceMarker(afterIndent(body, fence.indent), marker) && marker.ch == fence.ch &&
            marker.length >= fence.length && isBlank(marker.info))
          inFence = false;
        continue;
      }
      inFence = false;
    }
    if (blank)
      continue;
    std::string_view content = body;
    size_t indent = 0;
    if (size_t marker = listMarkerWidth(body)) {
      listIndent = marker;
      indent = marker;
      content = body.substr(marker);
    } else if (listIndent != 0 && lead >= listIndent) {
      indent = listIndent;
      content = afterIndent(body, listIndent);
    } else {
      listIndent = 0;
    }
    FenceMarker marker;
    if (parseFenceMarker(content, marker)) {
      inFence = true;
      fence = {marker.ch, marker.length, quoted.depth, indent};
      lines[i].code = true;
      lines[i].opensFence = true;
      openFence = i;
    }
  }
  return inFence ? openFence : npos;
}

// ---- the trailing block

// The last line that is not blank, or npos.
size_t lastNonBlankLine(const Lines &lines) {
  for (size_t i = lines.size(); i-- > 0;) {
    if (!lineIsBlank(lines[i]))
      return i;
  }
  return npos;
}

// A trailing block is still arriving unless a blank line follows it, i.e. the
// document ends more than one newline after its last non-blank line.
bool trailingBlockIsOpen(const Lines &lines, size_t last) {
  return last != npos && last + 2 >= lines.size();
}

size_t blockStart(const Lines &lines, size_t last) {
  size_t start = last;
  while (start > 0 && !lineIsBlank(lines[start - 1]) && !lines[start - 1].code)
    start--;
  return start;
}

// ---- block math

void cutPendingMath(Document &doc) {
  size_t unclosed = npos;
  for (size_t i = 0; i < doc.lines.size(); i++) {
    if (!doc.lines[i].code && trim(stripQuotes(doc.lines[i].text).body) == "$$")
      unclosed = unclosed == npos ? i : npos;
  }
  if (unclosed != npos)
    doc.cutAtLine(unclosed);
}

// ---- tables

std::string_view tableRow(const Line &line) {
  return trim(stripQuotes(line.text).body);
}

bool endsWithCellBoundary(std::string_view row) {
  std::vector<size_t> boundaries = InlineSyntax::tableCellBoundaries(row);
  return !boundaries.empty() && boundaries.back() + 1 == row.size();
}

// The cells of a row, without the optional outer pipes.
std::vector<std::string_view> tableCells(std::string_view row) {
  std::vector<size_t> boundaries = InlineSyntax::tableCellBoundaries(row);
  std::vector<size_t> starts;
  if (boundaries.empty() || boundaries.front() > 0)
    starts.push_back(0);
  for (size_t boundary : boundaries)
    starts.push_back(boundary + 1);
  if (boundaries.empty() || boundaries.back() + 1 < row.size())
    starts.push_back(row.size() + 1);
  std::vector<std::string_view> cells;
  for (size_t i = 0; i + 1 < starts.size(); i++)
    cells.push_back(trim(row.substr(starts[i], starts[i + 1] - 1 - starts[i])));
  return cells;
}

// What a delimiter row may hold before its last cell arrives.
bool isPartialDelimiterRow(std::string_view row, size_t headerCells) {
  return row.find_first_not_of("|-: \t") == npos && tableCells(row).size() <= headerCells;
}

bool lastCellMayBeOpen(std::string_view row) {
  std::vector<size_t> boundaries = InlineSyntax::tableCellBoundaries(row);
  if (boundaries.empty() || boundaries.back() + 1 != row.size())
    return false;
  size_t from = boundaries.size() > 1 ? boundaries[boundaries.size() - 2] + 1 : 0;
  std::string_view cell = trim(row.substr(from, boundaries.back() - from));
  const InlineSyntax::CodeSpans spans(cell);
  InlineSyntax::CodeSpans::Cursor code(spans);
  bool openSpoiler = false;
  for (size_t i = 0; i < cell.size(); i++) {
    size_t codeEnd = code.spanEndAt(i);
    if (codeEnd != npos) {
      i = codeEnd - 1;
    } else if (cell[i] == '\\') {
      i++;
    } else if (cell[i] == '`') {
      return true;
    } else if (startsWith(cell.substr(i), "||")) {
      openSpoiler = !openSpoiler;
      i++;
    }
  }
  return cell.empty() || openSpoiler;
}

std::string_view leadingSpoilerCell(std::string_view row) {
  if (!startsWith(row, "||"))
    return {};
  std::vector<size_t> boundaries = InlineSyntax::tableCellBoundaries(row);
  if (boundaries.empty())
    return {};
  std::string_view cell = trim(row.substr(0, boundaries.front()));
  return cell.size() > 4 && cell.find("||", 2) == cell.size() - 2 ? cell : std::string_view();
}

bool startsListItem(const Line &line, bool arriving) {
  std::string_view body = stripQuotes(line.text).body;
  size_t marker = listMarkerWidth(body);
  return marker != 0 && !(arriving && marker == body.size() && !isWhitespace(body.back()));
}

void cutPendingTable(Document &doc, const StreamingFilterOptions &options, bool terminated) {
  if (!options.tables)
    return;
  StreamingBlockMode mode = options.tableMode;
  const Lines &lines = doc.lines;
  size_t last = lastNonBlankLine(lines);
  if (!trailingBlockIsOpen(lines, last))
    return;
  size_t start = blockStart(lines, last);
  if (lines[start].code)
    return;
  bool lastLineArriving = last + 1 == lines.size() && !terminated;
  for (size_t i = last; i > start; i--) {
    if (startsListItem(lines[i], i == last && lastLineArriving))
      start = i;
  }
  std::string_view header = tableRow(lines[start]);
  if (mode == StreamingBlockMode::Hidden && !terminated)
    header.remove_prefix(listMarkerWidth(header));
  size_t lineCount = last - start + 1;
  if (lineCount >= 2 && stripQuotes(lines[start + 1].text).depth != stripQuotes(lines[start].text).depth)
    return;
  bool delimiterArriving = lineCount == 2 && lastLineArriving;
  size_t columns = lineCount >= 2 ? InlineSyntax::tableDelimiterColumns(stripQuotes(lines[start + 1].text).body) : 0;
  if (delimiterArriving && columns > 0 && columns != tableCells(header).size())
    columns = 0;
  bool hasDelimiter = columns > 0;
  bool partialDelimiter = delimiterArriving && tableRow(lines[last]).find_first_not_of("|-: \t") == npos &&
                          !InlineSyntax::startsWithListBullet(stripQuotes(lines[last].text).body);
  bool mayBecomeTable = hasDelimiter || partialDelimiter || (lineCount == 1 && !terminated);
  std::string_view spoilerCell = mayBecomeTable ? leadingSpoilerCell(header) : std::string_view();
  bool piped = !spoilerCell.empty() || InlineSyntax::startsWithTableCellBoundary(header);
  for (size_t i = start + 1; i <= last; i++) {
    if (!(partialDelimiter && i == last) && !InlineSyntax::startsWithTableCellBoundary(tableRow(lines[i])))
      piped = false;
  }
  // A row of pipes may become a table; without outer pipes only the delimiter
  // row tells a table from prose that holds a `|`.
  if (!piped && (!hasDelimiter || header.find('|') == npos))
    return;
  size_t headerCells = tableCells(header).size();

  // A finished row of pipes shows as a table header while its delimiter row arrives: while the
  // delimiter row is still arriving too, not once it has ended without being one. Not in indented
  // code, or for a row of spoilers (`||text||`).
  std::string_view headerLine = lines[start].text;
  std::string_view indent = headerLine.substr(0, headerLine.find('|'));
  size_t lastQuote = indent.rfind('>');
  std::string_view lineIndent = indent.substr(lastQuote == npos ? 0 : lastQuote + 1);
  bool indentedCode = lineIndent.size() >= 4 || lineIndent.find('\t') != npos;
  bool headerEnded = lineCount == 1 ? last + 1 < lines.size()
                                    : lineCount == 2 && last + 1 == lines.size() &&
                                          isPartialDelimiterRow(tableRow(lines[last]), headerCells);
  // Pipes inside code spans or spoilers (`||text||`) make the cell count uncertain until the
  // delimiter row says it.
  bool uncertainCells = header.find('`') != npos || header.find("||", spoilerCell.size()) != npos;
  size_t keptColumn =
      spoilerCell.empty() ? 0 : static_cast<size_t>(header.data() - headerLine.data()) + spoilerCell.size();
  if (mode == StreamingBlockMode::Progressive && !hasDelimiter && piped && !terminated && headerEnded &&
      !indentedCode && !uncertainCells && header.size() > 1 && header.back() == '|' &&
      !InlineSyntax::isEscaped(header, header.size() - 1)) {
    doc.cutAtLine(start + 1);
    doc.headerBytes = doc.text.size() - lines[start].offset - keptColumn;
    doc.appended.assign(headerLine.substr(0, headerLine.find('|'))).append("|");
    for (size_t i = 0; i < headerCells; i++)
      doc.appended.append(" --- |");
    return;
  }
  if (mode == StreamingBlockMode::Hidden || !hasDelimiter) {
    if (spoilerCell.empty())
      doc.cutAtLine(start);
    else
      doc.cutInLine(start, keptColumn);
    return;
  }
  if (lineCount > 2) {
    std::string_view lastRow = tableRow(lines[last]);
    bool outerPipe = InlineSyntax::startsWithTableCellBoundary(lastRow);
    bool lastPipeWaits = lastLineArriving && lastCellMayBeOpen(lastRow);
    if (lastPipeWaits)
      lastRow.remove_suffix(1);
    if ((outerPipe && (lastPipeWaits || !endsWithCellBoundary(lastRow))) || tableCells(lastRow).size() < columns)
      doc.cutAtLine(last);
    else if (lastPipeWaits)
      doc.cutInLine(last, static_cast<size_t>(lastRow.data() - lines[last].text.data()) + lastRow.size());
  }
}

// ---- media and inline syntax

bool equalsIgnoringCase(char a, char b) {
  return std::tolower(static_cast<unsigned char>(a)) == std::tolower(static_cast<unsigned char>(b));
}

// HTML blocks that may hold blank lines, so the filter leaves them whole. Tag names compare as md4c
// does, ignoring case and ending at a space, `>` or the line's end.
bool startsRawHtmlBlock(std::string_view body) {
  if (startsWith(body, "<!--"))
    return true;
  static const std::string_view kTags[] = {"pre",   "script", "style",   "div", "details", "summary",
                                           "table", "figure", "section", "p",   "center"};
  if (body.empty() || body[0] != '<')
    return false;
  for (std::string_view tag : kTags) {
    size_t after = tag.size() + 1;
    if (body.size() >= after && std::equal(tag.begin(), tag.end(), body.begin() + 1, equalsIgnoringCase) &&
        (after == body.size() || body[after] == ' ' || body[after] == '\t' || body[after] == '>'))
      return true;
  }
  return false;
}

bool containsIgnoringCase(std::string_view text, std::string_view needle) {
  return std::search(text.begin(), text.end(), needle.begin(), needle.end(), equalsIgnoringCase) != text.end();
}

// HTML blocks that may hold blank lines (CommonMark types 1-5) end at a closing text, not at a blank
// line: the text that closes the one `body` opens, empty when it opens none.
std::string_view htmlBlockCloser(std::string_view body) {
  std::string_view text = body.substr(std::min(leadingSpaces(body), body.size()));
  if (startsWith(text, "<!--"))
    return "-->";
  if (startsWith(text, "<![CDATA["))
    return "]]>";
  if (startsWith(text, "<?"))
    return "?>";
  if (text.size() > 2 && startsWith(text, "<!") && std::isalpha(static_cast<unsigned char>(text[2])))
    return ">";
  static const std::string_view kRawTags[][2] = {
      {"pre", "</pre>"}, {"script", "</script>"}, {"style", "</style>"}, {"textarea", "</textarea>"}};
  for (const auto &tag : kRawTags) {
    std::string_view name = tag[0];
    if (text.size() <= name.size() || text[0] != '<' ||
        !std::equal(name.begin(), name.end(), text.begin() + 1, equalsIgnoringCase))
      continue;
    size_t after = name.size() + 1;
    if (after == text.size() || text[after] == ' ' || text[after] == '\t' || text[after] == '>')
      return tag[1];
  }
  return {};
}

} // namespace

bool startsTopLevelBlock(std::string_view line) {
  if (line.empty())
    return false;
  char ch = line[0];
  return !(isWhitespace(ch) || ch == '-' || ch == '*' || ch == '+' || ch == '[' || ch == '<' ||
           std::isdigit(static_cast<unsigned char>(ch)));
}

namespace {

size_t countRun(std::string_view line, size_t from, char ch) {
  size_t end = from;
  while (end < line.size() && line[end] == ch)
    end++;
  return end - from;
}

} // namespace

bool mayDefineLinkReference(std::string_view markdown) {
  // CommonMark's limit for a label, with room for its brackets and escapes.
  constexpr size_t kMaxLinkLabel = 2048;
  // The lines of a fence that starts a line, outside any container, are code and skipped. A fence
  // line this scan can't follow (indented, inside a quote or list item), raw HTML, display math, or a
  // fence right after a table row turns the tracking off: every later line is checked, only slower.
  char fence = 0;
  size_t fenceLength = 0;
  bool fencesOpen = true;
  bool afterTableRow = false;
  size_t lineStart = 0;
  while (lineStart < markdown.size()) {
    size_t lineEnd = markdown.find('\n', lineStart);
    if (lineEnd == npos)
      lineEnd = markdown.size();
    std::string_view line = markdown.substr(lineStart, lineEnd - lineStart);
    if (fence != 0) {
      size_t indent = 0;
      while (indent < 3 && indent < line.size() && line[indent] == ' ')
        indent++;
      size_t run = countRun(line, indent, fence);
      if (run >= fenceLength && isBlankFrom(line, indent + run))
        fence = 0;
      lineStart = lineEnd + 1;
      continue;
    }
    if (fencesOpen && !line.empty() && (line[0] == '`' || line[0] == '~')) {
      size_t run = countRun(line, 0, line[0]);
      if (run >= 3 && afterTableRow) {
        fencesOpen = false;
      } else if (run >= 3 && (line[0] == '~' || line.find('`', run) == npos)) {
        fence = line[0];
        fenceLength = run;
        lineStart = lineEnd + 1;
        continue;
      }
    }
    if (fencesOpen) {
      size_t indent = 0;
      while (indent < 3 && indent < line.size() && line[indent] == ' ')
        indent++;
      std::string_view rest = line.substr(indent);
      if (startsWith(rest, "<") || startsWith(rest, "$$"))
        fencesOpen = false;
      afterTableRow = line.find('|') != npos;
    }
    // Past any indent, quote markers and list markers, a definition starts with its label.
    size_t i = lineStart;
    while (i < lineEnd && (isWhitespace(markdown[i]) || markdown[i] == '>' || markdown[i] == '-' ||
                           markdown[i] == '+' || markdown[i] == '*' || markdown[i] == '.' || markdown[i] == ')' ||
                           std::isdigit(static_cast<unsigned char>(markdown[i]))))
      i++;
    if (fencesOpen && i > lineStart && i < lineEnd && (markdown[i] == '`' || markdown[i] == '~') &&
        countRun(line, i - lineStart, markdown[i]) >= 3)
      fencesOpen = false;
    if (i < lineEnd && markdown[i] == '[') {
      // The label runs to the first `]` not escaped, on this line or a later one.
      size_t labelEnd = std::min(markdown.size(), i + kMaxLinkLabel);
      for (size_t j = i + 1; j < labelEnd; j++) {
        if (markdown[j] == '\\') {
          j++;
        } else if (markdown[j] == ']') {
          if (j + 1 < markdown.size() && markdown[j + 1] == ':')
            return true;
          break;
        }
      }
    }
    lineStart = lineEnd + 1;
  }
  return false;
}

namespace {

// Whether the line is a block a slot can replace (one of kBlockKinds) and
// whether its syntax has closed.
BlockLineState classifyMediaLine(std::string_view body) {
  for (const auto &kind : kBlockKinds) {
    BlockLineState state = kind.lineState(body);
    if (state != BlockLineState::None)
      return state;
  }
  return BlockLineState::None;
}

// `terminated` says another block (an open code fence) follows the text, which
// closes a trailing paragraph the way a blank line does.
void cutPendingMedia(Document &doc, StreamingBlockMode mode, bool terminated) {
  const Lines &lines = doc.lines;
  size_t last = lastNonBlankLine(lines);
  if (!trailingBlockIsOpen(lines, last) || lines[last].code)
    return;
  size_t start = blockStart(lines, last);
  std::string_view firstBody = stripQuotes(lines[start].text).body;
  size_t firstIndent = leadingSpaces(firstBody);
  std::string_view firstContent = firstBody.substr(firstIndent);
  if (firstIndent >= 4 || startsRawHtmlBlock(firstContent))
    return; // indented code or raw HTML

  std::string_view body = stripQuotes(lines[last].text).body;
  size_t indent = leadingSpaces(body);
  BlockLineState state = indent < 4 ? classifyMediaLine(body.substr(indent)) : BlockLineState::None;
  size_t cutOffset = lines[last].offset;
  // A `<video` tag may wrap over several lines: it is open until its `>`.
  if (state == BlockLineState::None && start != last && startsWith(firstContent, "<video")) {
    size_t tagStart = static_cast<size_t>(firstContent.data() - doc.text.data());
    state = doc.text.find('>', tagStart) == npos ? BlockLineState::Open : BlockLineState::Complete;
    cutOffset = lines[start].offset;
  }

  if (state == BlockLineState::None)
    return; // prose; repair handles inline syntax still being typed
  if (state == BlockLineState::Complete && (mode == StreamingBlockMode::Progressive || terminated))
    return;
  doc.text = doc.text.substr(0, cutOffset);
}

StreamingFilterResult removePendingBlocks(Document doc, const StreamingFilterOptions &options, bool terminated,
                                          bool latexMath) {
  if (latexMath)
    cutPendingMath(doc);
  cutPendingTable(doc, options, terminated);
  cutPendingMedia(doc, options.mediaMode, terminated);
  return {std::string(doc.text).append(doc.appended), false, doc.appended.size(), doc.headerBytes};
}

} // namespace

StreamingFilterResult renderableMarkdownForStreaming(const std::string &markdown, const StreamingFilterOptions &options,
                                                     bool latexMath) {
  std::string_view text(markdown);
  Lines lines = splitLines(text);
  size_t openFence = scanFences(lines);
  if (openFence == npos)
    return removePendingBlocks({text, std::move(lines)}, options, false, latexMath);

  // The fence terminates whatever paragraph precedes it, shown or not. Until its
  // opening line ends the info string may still grow, so the fence waits for it
  // and its language never changes while it shows.
  bool openerEnded = openFence + 1 < lines.size();
  Document head{text, std::move(lines)};
  size_t fenceOffset = head.lines[openFence].offset;
  StreamingFilterOptions headOptions = options;
  headOptions.tables = options.tables && !startsListItem(head.lines[openFence], false);
  head.cutAtLine(openFence);
  // Before a fence the table is terminated, so nothing was added.
  std::string kept = removePendingBlocks(std::move(head), headOptions, true, latexMath).markdown;
  if (options.codeBlockMode == StreamingBlockMode::Hidden || !openerEnded)
    return {std::move(kept), false, 0};
  std::string result;
  result.reserve(kept.size() + text.size() - fenceOffset);
  result.append(kept);
  if (!kept.empty() && kept.back() != '\n')
    result += '\n';
  result.append(text.substr(fenceOffset));
  return {std::move(result), true, 0};
}

size_t finishedBlocksEnd(std::string_view markdown, bool latexMath) {
  Lines lines = splitLines(markdown);
  scanFences(lines);
  size_t end = 0;
  bool openMath = false;
  // While an HTML block that may hold blank lines is open, what closes it.
  std::string_view htmlCloser;
  for (size_t i = 0; i < lines.size(); i++) {
    const Line &line = lines[i];
    if (line.code)
      continue;
    std::string_view body = stripQuotes(line.text).body;
    if (!htmlCloser.empty()) {
      if (containsIgnoringCase(body, htmlCloser))
        htmlCloser = {};
      continue;
    }
    if (std::string_view closer = htmlBlockCloser(body); !closer.empty()) {
      if (!containsIgnoringCase(body.substr(body.find('<') + 2), closer))
        htmlCloser = closer;
      continue;
    }
    bool startsBlock =
        i > 0 && !openMath && isBlank(lines[i - 1].text) && !lines[i - 1].code && startsTopLevelBlock(line.text);
    // A line still arriving can start the tail once its first character rules
    // out a fence and `$$`, the kinds a later character could still make.
    char first = startsBlock ? line.text[0] : 0;
    if (startsBlock && (i + 1 < lines.size() || (first != '`' && first != '~' && (first != '$' || !latexMath))))
      end = line.offset;
    if (latexMath && trim(body) == "$$")
      openMath = !openMath;
  }
  return end;
}

namespace {

bool isThematicBreak(std::string_view body) {
  char mark = 0;
  size_t count = 0;
  for (char ch : body) {
    if (isWhitespace(ch))
      continue;
    if (mark == 0 && ch != '-' && ch != '*' && ch != '_')
      return false;
    if (mark != 0 && ch != mark)
      return false;
    mark = ch;
    count++;
  }
  return count >= 3;
}

bool isAtxHeading(std::string_view content) {
  size_t level = 0;
  while (level < content.size() && content[level] == '#')
    level++;
  return level >= 1 && level <= 6 && (level == content.size() || isWhitespace(content[level]));
}

size_t topLevelItemMarkerEnd(std::string_view body) {
  if (body.empty() || isWhitespace(body[0]) || listMarkerWidth(body) == 0 || isThematicBreak(body))
    return 0;
  size_t end = 0;
  while (std::isdigit(static_cast<unsigned char>(body[end])))
    end++;
  return end + 1;
}

size_t itemContentColumn(std::string_view body, size_t markerEnd) {
  size_t columns = indentColumns(std::string(markerEnd, ' ').append(body.substr(markerEnd))) - markerEnd;
  return markerEnd + std::min<size_t>(std::max<size_t>(columns, 1), 4);
}

bool staysListItem(std::string_view body, size_t markerEnd) {
  char kind = body[markerEnd - 1];
  for (size_t i = markerEnd; i < body.size(); i++) {
    if (!isWhitespace(body[i]) && body[i] != kind)
      return true;
  }
  return false;
}

} // namespace

FinishedListItems finishedListItems(std::string_view markdown, bool latexMath) {
  Lines lines = splitLines(markdown);
  scanFences(lines);
  FinishedListItems items;
  size_t itemStart = 0;
  char listKind = 0;
  size_t contentColumn = 0;
  bool itemIsEmpty = false;
  bool afterBlock = true;
  bool fenceInItem = false;
  bool openMath = false;
  bool htmlUntilBlank = false;
  std::string_view htmlCloser;
  for (size_t i = 0; i < lines.size(); i++) {
    const Line &line = lines[i];
    std::string_view body = line.text;
    if (line.code && !line.opensFence) {
      afterBlock = !fenceInItem;
      continue;
    }
    if (!htmlCloser.empty()) {
      if (containsIgnoringCase(body, htmlCloser))
        htmlCloser = {};
      continue;
    }
    if (isBlank(body)) {
      if (itemIsEmpty)
        listKind = 0;
      itemIsEmpty = false;
      htmlUntilBlank = false;
      afterBlock = true;
      continue;
    }
    bool wasAfterBlock = afterBlock;
    afterBlock = false;
    if (latexMath && trim(stripQuotes(body).body) == "$$") {
      openMath = !openMath;
      listKind = 0;
      continue;
    }
    if (openMath)
      continue;
    if (listKind != 0 && indentColumns(body) >= contentColumn) {
      itemIsEmpty = false;
      if (line.opensFence)
        fenceInItem = true;
      continue;
    }
    size_t markerEnd = htmlUntilBlank ? 0 : topLevelItemMarkerEnd(body);
    if (line.opensFence)
      fenceInItem = markerEnd != 0;
    if (markerEnd != 0) {
      char kind = body[markerEnd - 1];
      if (kind != listKind)
        listKind = wasAfterBlock ? kind : 0;
      else if (i + 1 < lines.size() || staysListItem(body, markerEnd))
        items = {line.offset, itemStart};
      itemStart = line.offset;
      contentColumn = itemContentColumn(body, markerEnd);
      itemIsEmpty = isBlankFrom(body, markerEnd);
      continue;
    }
    listKind = 0;
    if (htmlUntilBlank || line.opensFence)
      continue;
    if (std::string_view closer = htmlBlockCloser(body); !closer.empty()) {
      if (!containsIgnoringCase(body.substr(body.find('<') + 2), closer))
        htmlCloser = closer;
      continue;
    }
    std::string_view content = body.substr(std::min(body.find_first_not_of(" \t"), body.size()));
    if (startsWith(content, "<"))
      htmlUntilBlank = true;
    else if (indentColumns(body) < 4 && (isThematicBreak(body) || isAtxHeading(content)))
      afterBlock = true;
  }
  return items;
}

StreamingBlockMode streamingBlockModeFromName(const std::string &name) {
  return name == "hidden" ? StreamingBlockMode::Hidden : StreamingBlockMode::Progressive;
}

} // namespace Markdown
