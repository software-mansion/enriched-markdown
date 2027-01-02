#pragma once

#include <string>
#include <string_view>

namespace Markdown {

enum class StreamingBlockMode { Hidden, Progressive };

struct StreamingFilterOptions {
  StreamingBlockMode tableMode = StreamingBlockMode::Progressive;
  StreamingBlockMode codeBlockMode = StreamingBlockMode::Progressive;
  StreamingBlockMode mediaMode = StreamingBlockMode::Progressive;
  // Whether the parser reads tables (GFM): only then may a header row show before its delimiter
  // row arrives.
  bool tables = true;

  bool operator==(const StreamingFilterOptions &other) const {
    return tableMode == other.tableMode && codeBlockMode == other.codeBlockMode && mediaMode == other.mediaMode &&
           tables == other.tables;
  }
};

struct StreamingFilterResult {
  std::string markdown;
  // The result ends inside a fenced code block whose closing fence has not
  // arrived (the trailing block whose highlighting and copy chrome the
  // renderer defers). Only possible with codeBlockMode Progressive.
  bool endsInsideOpenCodeFence = false;
  // How many bytes at the end of `markdown` the filter added: the delimiter row of a table whose own
  // is still arriving. Inline repair leaves them out.
  size_t addedBytes = 0;
};

// The pre-parse filter the streaming session runs on the unfinished tail
// (StreamingSession.hpp), which every host, measurement and the JS block
// collector share. It hides what has not finished arriving:
//
//   * block math, with `latexMath`: an unterminated `$$` block is cut at its
//     opening delimiter;
//   * tables: Hidden withholds a trailing table until a blank line follows it,
//     Progressive trims an incomplete trailing row;
//   * fenced code: Hidden cuts an open fence, Progressive keeps it once its
//     opening line has ended and filters only the text before it;
//   * media (a trailing image paragraph, link-only paragraph or `<video>`
//     block, the blocks a renderer can replace): Hidden withholds it
//     until a blank line or another block follows, Progressive withholds it only
//     while its syntax is still open.
//
// It owns blocks only; inline syntax still being typed is repair's
// (StreamingSession.hpp).
StreamingFilterResult renderableMarkdownForStreaming(const std::string &markdown, const StreamingFilterOptions &options,
                                                     bool latexMath = true);

// Where the bytes that later text can no longer change end: the start of the
// last line that begins a top-level block after a blank line, outside fenced
// code, `$$` math and HTML blocks that may hold blank lines; 0 when there is
// none. A line still arriving counts once it can no longer become one of
// those, except a quote line, which can still turn into a code fence inside
// the quote and move the end back. The filter and repair act only on what
// follows it; a later `[r]: url` can still change how the bytes before parse.
size_t finishedBlocksEnd(std::string_view markdown, bool latexMath = true);

// `end` is the start of the last line that begins an item of a top-level list after other items
// of that list, 0 when there is none; `lastItem` is the start of the item before it.
struct FinishedListItems {
  size_t end = 0;
  size_t lastItem = 0;
};
FinishedListItems finishedListItems(std::string_view markdown, bool latexMath = true);

// Whether a line that follows a blank line at the top level starts a block of its own, whatever came
// before it: not indented, and no list marker, reference definition, footnote or HTML that could
// belong to the block above. finishedBlocksEnd() ends at such a line.
bool startsTopLevelBlock(std::string_view line);

// Whether a line of `markdown` could start a link reference definition (`[label]: url`), the one
// syntax that changes how blocks before and after it parse. Errs on the side of true: only the code of
// a fence at the start of a line is skipped; other code that looks like one counts.
bool mayDefineLinkReference(std::string_view markdown);

// Reads a document line by line and finds the lines that begin a block, as far as lines can tell: fences,
// lists and everything else that stands behind a blank line at the top level. finishedBlocksEnd() knows
// fewer of them. Only the parser knows for sure, so callers ask it before they rely on one.
class BlockScan {
public:
  enum class Line {
    Other,
    Block, // begins a block that is no list
    List,  // begins a list after something that is none, or is a rule made of list markers
    Item,  // begins another item of that list
  };

  // `latexMath`: a block between `$$` lines may hold blank lines.
  explicit BlockScan(bool latexMath) : latexMath_(latexMath) {}

  // `line` without its line break; `ended` when it had one, and only then more may be read. What begins a
  // block stays so, whatever the line goes on with.
  Line read(std::string_view line, bool ended);

private:
  bool latexMath_;
  bool isAfterBlank_ = true; // or at the start of the document
  bool isInMath_ = false;
  std::string_view htmlCloser_; // while an HTML block that may hold blank lines is open
  size_t itemColumn_ = 0;       // where the content of the item starts that the lines belong to, 0 outside a list
  struct {
    char ch = 0; // 0 when none is open
    size_t length = 0;
    size_t quotes = 0;
    size_t indent = 0;
  } fence_;
};

StreamingBlockMode streamingBlockModeFromName(const std::string &name); // "hidden" | anything else

} // namespace Markdown
