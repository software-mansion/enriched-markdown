#pragma once

#include "MarkdownASTNode.hpp"
#include "StreamingSession.hpp"
#include <cstddef>
#include <memory>
#include <string>
#include <string_view>
#include <vector>

namespace Markdown {

// What a document is read with: the parser's options and how blocks show that are still being written.
// Fixed when the document is made.
using DocumentOptions = StreamingOptions;

// The blocks of a text after an update, from the first one that may be another than before.
struct ParsedBlocks {
  // The blocks before this one are those of the update before.
  size_t first = 0;
  std::vector<std::shared_ptr<MarkdownASTNode>> nodes;
  // How many blocks of the whole text, from the start, later text cannot change. A line that is or may be a
  // link definition is the exception: it may change any block, and then `first` goes back to 0. When it takes a
  // parse of the whole text to tell, no block is final any more.
  size_t finalCount = 0;
  // How many items (list) or body rows (table) of the first block that is not final are. Their text is:
  // whether the list is tight is still open, and marked in each of its paragraphs.
  size_t finalItems = 0;
  // The text ends in code whose closing fence has not arrived.
  bool endsInOpenCode = false;
  // There is text that does not show yet.
  bool holdsBack = false;
};

// A parser as a session: it is given a text piece by piece and says what the blocks are. BlockDocument is
// built on it and knows no other way to parse, so a parser that does more of the work itself can take the
// place of this one. One thread at a time; the nodes it gives away are never changed again.
class DocumentParser {
public:
  virtual ~DocumentParser() = default;

  // Adds text without reading it. Always whole characters of UTF-8: BlockDocument sees to that.
  virtual void append(std::string_view text) = 0;

  // The blocks of the text so far, with unfinished syntax shown as the options say. They depend on the text
  // alone, never on the pieces it came in.
  virtual ParsedBlocks update() = 0;

  // The blocks when nothing follows: those of a parse of the whole text, all final. More text may still be
  // appended, and then they are open again.
  virtual ParsedBlocks finish() = 0;

  // The text is its first `keepBytes` bytes and then `text`: update(), or finish() when it `ended`.
  virtual ParsedBlocks replace(size_t keepBytes, std::string_view text, bool ended) = 0;

  // No text, as new.
  virtual void reset() = 0;

  virtual const std::string &text() const = 0;

  // How many bytes were parsed since the parser was made, each as often as it was: for tests.
  virtual size_t parsedBytes() const = 0;
};

} // namespace Markdown
