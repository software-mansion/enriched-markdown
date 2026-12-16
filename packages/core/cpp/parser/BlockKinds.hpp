#pragma once

#include "MarkdownASTNode.hpp"
#include <cstddef>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace Markdown {

struct BlockSlot;

enum class BlockSlotKind { Image, Video, Link, Code };

// How far a block's syntax has streamed in on one line: not this kind, still
// open, or complete.
enum class BlockLineState { None, Open, Complete };

// Everything the core knows about one replaceable block kind. Adding a kind is
// one entry in kBlockKinds (BlockKinds.cpp) and its fields in BlockSlotFields
// (BlockSlots.hpp); the collector, the annotator, the streaming filter and the
// name lookups all iterate the table. The hosts keep a matching per-kind entry
// for the margins the placeholder takes.
struct BlockKind {
  BlockSlotKind kind;
  // The `blockSlotKind` attribute value and the id prefix.
  const char *name;
  // The node the slot's fields come from when `node` is a block of this kind,
  // else nullptr: the image or link of a paragraph, or the block itself.
  const MarkdownASTNode *(*media)(const MarkdownASTNode &node);
  // Sets the slot's fields from the media node and returns what its id hashes.
  std::string (*fill)(const MarkdownASTNode &media, BlockSlot &slot);
  // Whether the walk continues into the block's children (for occurrences inside it).
  bool walkChildren;
  // Classifies a streamed line whose quote markers are already stripped.
  BlockLineState (*lineState)(std::string_view body);
};

constexpr size_t kBlockKindCount = 4;
extern const BlockKind kBlockKinds[kBlockKindCount];

const BlockKind &blockKindFor(BlockSlotKind kind);
const BlockKind *blockKindNamed(const std::string &name);

// The attribute's value, or empty when the node has none.
std::string nodeAttribute(const MarkdownASTNode &node, const std::string &key);
// The node's text with line breaks as spaces, trimmed: an image's alt text or a
// link's label.
std::string inlineText(const MarkdownASTNode &node);

// Inline syntax helpers for the line classifiers. Repair reads a destination
// still being typed with its own scan (destinationIsOpen in RepairHandlers.cpp);
// the two must agree on what closes one.
namespace InlineSyntax {
// Whether the character at `index` is escaped by an odd run of backslashes.
bool isEscaped(std::string_view text, size_t index);
// The code spans of `text` (backtick runs of equal length), paired in order
// as a scan reaches them.
struct CodeSpans {
  explicit CodeSpans(std::string_view text);

  // Walks the spans alongside a left-to-right scan: the end of the span that
  // holds `index`, or npos when it holds none. Indices must not decrease, and
  // the runs before a skipTo() index open no span.
  class Cursor {
  public:
    explicit Cursor(const CodeSpans &spans) : spans_(spans) {}
    size_t spanEndAt(size_t index);
    void skipTo(size_t index);

  private:
    const CodeSpans &spans_;
    size_t run_ = 0;
  };

private:
  struct Run {
    size_t start;
    size_t length;
    bool escaped;
  };
  std::vector<Run> runs_;
  std::vector<size_t> next_;
};
// The `]` closing the label that opens at `bracket`, with nested brackets
// balanced the way CommonMark reads them (`[![thumb](u)]`), skipping escapes
// and code spans; npos when it has not arrived.
size_t labelEnd(std::string_view text, size_t bracket, const CodeSpans &spans);
// The `)` closing a `(destination "title")` that opens at `openParen` (the `(`
// after `]`): the destination may be `<pointy>` or hold balanced parentheses,
// the optional title is quoted or parenthesised, and escapes are honoured
// throughout; npos when it has not arrived, kInvalid when what follows can no
// longer close it (`[a](u then prose`).
constexpr size_t kInvalid = std::string_view::npos - 1;
size_t destinationEnd(std::string_view text, size_t openParen);
// How far a `[label](destination)` or `![alt](destination)` that starts at
// `bracket` (the `[`) has streamed in: Open while its syntax can still close,
// Complete when it closed and only whitespace follows, None when it is prose
// (`[INFO] done`, or text continuing after a closed link).
BlockLineState state(std::string_view text, size_t bracket);
bool startsWithTableCellBoundary(std::string_view row);
std::vector<size_t> tableCellBoundaries(std::string_view row);
bool startsWithListBullet(std::string_view row);
size_t tableDelimiterColumns(std::string_view row);
} // namespace InlineSyntax

} // namespace Markdown
