#pragma once

#include "BlockGrowth.hpp"
#include "DocumentParser.hpp"
#include "Utf8Pieces.hpp"
#include <cstdint>

namespace Markdown {

// A top-level block of a document: a paragraph, a list with everything in it, a table.
struct DocumentBlock {
  // Counted from 1 in every document and never used twice in one. Later ids may stand before earlier ones.
  uint64_t id = 0;
  // Goes up when anything a host can see of the block changed: the same version is the same node. Numbers that
  // run through the whole document, such as the index of a task box, are not in it.
  uint32_t version = 0;
  // Later text does not change it, with one exception: a line that is a link definition, or may be one
  // (`[label]:`), wherever it stands. See DocumentUpdate::finalCount.
  bool isFinal = false;
  // Read only, and never changed: a new version has a new one.
  std::shared_ptr<const MarkdownASTNode> node;
};

// What one update did, counted from the update before it. All but `changed` and `firstChanged` are hints that
// let a host do less; one that ignores them is right too.
struct DocumentUpdate {
  uint64_t number = 0; // one more with every update

  // The first block whose content, id or place changed; the number of blocks when none did.
  size_t firstChanged = 0;
  // The ids that are new or have a new version, in the order of the document. The other blocks from
  // `firstChanged` on only moved.
  std::vector<uint64_t> changed;
  // How many blocks are final, from the start of the document. It goes down only
  // - when a line may be a link definition, or one has effects, that only a parse of the whole text gets right: no
  //   block is final then, as a rule until finish();
  // - when text is appended after finish(), which had made all of them final;
  // - after replace().
  // A definition that is plain makes final blocks that use it change, and they stay final.
  size_t finalCount = 0;

  // The last block when it only got text at its very end. Id 0 when that is not so, or not sure.
  struct Grown : Growth {
    uint64_t id = 0;
    uint32_t fromVersion = 0; // the one the text was added to
  } grown;

  struct Parts {
    uint64_t id = 0;
    size_t count = 0;
  };
  // How many items (list) or body rows (table) of a block are final: the first block that is not. What a host
  // made of one may only be used again when it was final then. Whether the list is tight is not final.
  Parts finalItems;
  // After replace(): how many items or rows of a block, from its first, are the ones it had before.
  Parts sameItems;

  bool endsInOpenCode = false; // at any depth: the fence of the code the text ends in has not arrived
  bool holdsBack = false;      // there is text that does not show yet, as it is not clear what it will be
};

// A text, streamed or complete, as a list of blocks with ids that last. One thread at a time; the blocks,
// copies of the list and updates can be read on any thread and for as long as they are held.
class BlockDocument {
public:
  explicit BlockDocument(const DocumentOptions &options);
  explicit BlockDocument(std::unique_ptr<DocumentParser> parser) : parser_(std::move(parser)) {}

  // Adds UTF-8, which may end inside a character. Nothing is parsed before the next update.
  void append(std::string_view utf8);

  // The blocks are those of the text so far, with unfinished syntax shown as the options say. A block that is
  // not final keeps its id while it keeps its place and its kind.
  DocumentUpdate update();

  // The text is complete.
  DocumentUpdate finish();

  // The text is the first `keepBytes` bytes of text() and then `utf8`, and complete when it `ended`. Also
  // after finish(). Blocks that come out the same keep id and version, also when others came or went in front
  // of them. Of equal blocks, and of blocks that changed their order, some may get new ones.
  DocumentUpdate replace(size_t keepBytes, std::string_view utf8, bool ended);

  // A new document without text. Ids go on.
  void reset();

  // Without the start of a character that is not complete.
  const std::string &text() const {
    return parser_->text();
  }
  const std::vector<DocumentBlock> &blocks() const {
    return blocks_;
  }

  // See DocumentParser.
  size_t parsedBytes() const {
    return parser_->parsedBytes();
  }

private:
  DocumentUpdate take(ParsedBlocks parsed, bool isEdit);

  std::unique_ptr<DocumentParser> parser_;
  Utf8Pieces utf8_;
  std::vector<DocumentBlock> blocks_;
  uint64_t lastId_ = 0;
  uint64_t updates_ = 0;
};

} // namespace Markdown
