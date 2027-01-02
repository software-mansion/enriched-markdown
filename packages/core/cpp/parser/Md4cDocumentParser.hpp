#pragma once

#include "DocumentParser.hpp"
#include "LinkDefinitions.hpp"
#include "StreamingFilter.hpp"
#include <optional>
#include <unordered_map>

namespace Markdown {

// A DocumentParser on md4c, which can only parse a whole text. So the text is taken apart: what later text
// cannot change is parsed once, and every update parses what is still open again.
//
// How far the text is settled follows from the text alone: it is gone through in order, and each step is
// decided by the text up to there. What is shown, with its repair of unfinished syntax, never has a say.
// So a text that came letter by letter and the same text in one go are settled at the same place and look
// the same.
class Md4cDocumentParser final : public DocumentParser {
public:
  explicit Md4cDocumentParser(DocumentOptions options)
      : options_(std::move(options)), blockScan_(options_.flags.latexMath) {}

  void append(std::string_view text) override;
  ParsedBlocks update() override;
  ParsedBlocks finish() override;
  ParsedBlocks replace(size_t keepBytes, std::string_view text, bool ended) override;
  void reset() override;
  const std::string &text() const override {
    return source_;
  }
  size_t parsedBytes() const override {
    return parsedBytes_;
  }

private:
  using Nodes = std::vector<std::shared_ptr<MarkdownASTNode>>;

  // How far the text is settled. Offsets are bytes of the source.
  struct Place {
    size_t blocks = 0;         // final ones
    size_t blockStart = 0;     // where the first block that is not final starts
    bool isAfterBlank = false; // the block before it is a blank line, as with preserveBlankLines
    // Where the text starts that is parsed on every update: `blockStart`, or past the items, rows or lines of
    // that block that are kept.
    size_t openStart = 0;
    size_t keptItems = 0;
    size_t keptCode = 0;
    bool keptIsLoose = false;
    bool keepsMore = true;  // false when something in the block cannot be taken apart
    size_t refused = 0;     // the last start of a block that the parser did not agree to
    size_t definitions = 0; // bytes of `found_` from the blocks before
    size_t seen = 0;        // the text all this was decided by
  };

  // Md4cDocumentParser.cpp: the text, its final blocks and its link definitions.
  std::optional<size_t> settle(Nodes &final);
  bool readLines(Nodes &final);
  void endBlocks(size_t end, bool isList, Nodes &final);
  std::optional<Nodes> blocksUpTo(size_t end);
  static std::string probeFor(std::string_view text);
  void startBlock();
  void parseWhole();
  ParsedBlocks blocksOfWhole(bool ended);
  Nodes parse(const std::string &markdown, size_t start, bool isAfterBlank, const std::string &definitions);

  // Md4cOpenBlock.cpp: the block that is still open, and what of it is kept.
  void keepParts();
  Nodes openBlocks(std::string markdown, bool holdsBack);
  void keepItems();
  bool keepItem(size_t next);
  void keepRows();
  void keepCode();
  bool joinKept(Nodes &nodes);
  void dropKept();
  void savePlace(size_t seen);
  std::string openText(size_t end) const;

  DocumentOptions options_;
  std::string source_;
  Place place_;
  // Earlier places, for text that is edited: settling goes on from the last one that was decided by text that
  // is still there.
  std::vector<Place> places_;
  // The text has something that is only right when all of it is parsed at once.
  bool isWhole_ = false;
  bool isTorn_ = false;                             // the open block has a carriage return that ends a line
  size_t unfinishedDefinition_ = std::string::npos; // the last line is one
  bool isUndecided_ = false;                        // or may become one that is not plain

  // The lines before `scanned_` were read by these. They start anew with every block.
  size_t scanned_ = 0;
  BlockScan blockScan_;
  LinkDefinitionScan definitionScan_;
  std::vector<size_t> itemStarts_; // where the items of the open block start, if it is a list

  // One line for each definition, in the order of the text, since the first of two with one label counts:
  // those found, and those the blocks were parsed with.
  std::string found_;
  std::string definitions_;
  // How many `]` are in the first `linkEndsSeen_` bytes: no more links than that.
  size_t linkEnds_ = 0;
  size_t linkEndsSeen_ = 0;
  bool isStale_ = false; // the last result was a parse of the whole text, so all final blocks have to come again

  // Of the open block.
  Nodes keptItems_; // or rows
  std::string keptCode_;
  std::string prefix_; // what has to stand in front of its open lines: the code's fence, or the table's head
  std::unordered_map<std::string, std::string> listAttributes_; // the number of the first item
  bool keptShowsLoose_ = false;                                 // how the paragraphs of `keptItems_` are marked now

  size_t parsedBytes_ = 0;
};

} // namespace Markdown
