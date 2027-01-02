#include "doctest/doctest.h"

// The checks themselves: each has to notice when what it looks at is broken on purpose.

#include "DocumentRuns.hpp"
#include "TestedParser.hpp"

using documents::DocumentBlock;
using documents::DocumentOptions;
using documents::DocumentUpdate;
using documents::makeParser;
using documents::MarkdownASTNode;
using documents::Spoil;

namespace {

using Blocks = std::vector<DocumentBlock>;
using Run = std::string (*)(const documents::MakeParser &, unsigned, const std::vector<std::string> &,
                            documents::Totals &, const Spoil &);

std::string runStream(const documents::MakeParser &make, unsigned seed, const std::vector<std::string> &files,
                      documents::Totals &totals, const Spoil &spoil) {
  return documents::runStream(make, seed, files, totals, spoil);
}
std::string runEdits(const documents::MakeParser &make, unsigned seed, const std::vector<std::string> &files,
                     documents::Totals &totals, const Spoil &spoil) {
  return documents::runEdits(make, seed, files, totals, spoil);
}

// The first thing that is found wrong in a few random documents.
std::string found(Run run, const documents::MakeParser &make, const Spoil &spoil = nullptr) {
  documents::Totals totals;
  for (unsigned seed = 1; seed <= 20; seed++)
    if (std::string wrong = run(make, seed, {}, totals, spoil); !wrong.empty())
      return wrong;
  return {};
}

bool startsWith(const std::string &text, const std::string &start) {
  return text.compare(0, start.size(), start) == 0;
}

// A parser with a fault, on top of the one that is tested.
class Faulty : public Markdown::DocumentParser {
public:
  using Fault = std::function<void(Markdown::ParsedBlocks &, size_t pieces)>;
  Faulty(const DocumentOptions &options, Fault fault) : parser_(makeParser(options)), fault_(std::move(fault)) {}

  void append(std::string_view text) override {
    pieces_++;
    parser_->append(text);
  }
  Markdown::ParsedBlocks update() override {
    return broken(parser_->update());
  }
  Markdown::ParsedBlocks finish() override {
    return broken(parser_->finish());
  }
  Markdown::ParsedBlocks replace(size_t keepBytes, std::string_view text, bool ended) override {
    return broken(parser_->replace(keepBytes, text, ended));
  }
  void reset() override {
    parser_->reset();
  }
  const std::string &text() const override {
    return parser_->text();
  }
  size_t parsedBytes() const override {
    return parser_->parsedBytes();
  }

private:
  Markdown::ParsedBlocks broken(Markdown::ParsedBlocks blocks) {
    fault_(blocks, pieces_);
    return blocks;
  }
  std::unique_ptr<Markdown::DocumentParser> parser_;
  Fault fault_;
  size_t pieces_ = 0;
};

documents::MakeParser faulty(Faulty::Fault fault) {
  return [fault](const DocumentOptions &options) { return std::make_unique<Faulty>(options, fault); };
}

} // namespace

TEST_CASE("the checks find an update that is not true") {
  CHECK(found(runStream, makeParser) == "");
  CHECK(found(runEdits, makeParser) == "");

  CHECK(startsWith(found(runStream, makeParser, [](DocumentUpdate &update, const Blocks &) { update.number++; }),
                   "the number of the update"));
  CHECK(startsWith(found(runStream, makeParser, [](DocumentUpdate &update, const Blocks &) { update.firstChanged++; }),
                   "`firstChanged`"));
  CHECK(
      startsWith(found(runStream, makeParser,
                       [](DocumentUpdate &update, const Blocks &) { update.firstChanged -= update.firstChanged > 0; }),
                 "`firstChanged`"));
  CHECK(startsWith(found(runStream, makeParser,
                         [](DocumentUpdate &update, const Blocks &) {
                           if (update.changed.size() > 1)
                             update.changed.pop_back();
                         }),
                   "`changed`"));
  CHECK(startsWith(found(runStream, makeParser,
                         [](DocumentUpdate &update, const Blocks &blocks) {
                           if (update.changed.empty() && !blocks.empty())
                             update.changed.push_back(blocks[0].id);
                         }),
                   "`changed`"));
  CHECK(startsWith(found(runStream, makeParser,
                         [](DocumentUpdate &update, const Blocks &blocks) {
                           if (update.finalCount < blocks.size())
                             update.finalCount++;
                         }),
                   "isFinal"));
  CHECK(found(runStream, makeParser, [](DocumentUpdate &update, const Blocks &) {
          if (update.finalItems.id != 0)
            update.finalItems.count++;
        }) != "");
  CHECK(startsWith(found(runStream, makeParser,
                         [](DocumentUpdate &update, const Blocks &) {
                           if (update.grown.id != 0)
                             update.grown.added.push_back({"!", {}, ""});
                         }),
                   "with what grew"));
  CHECK(startsWith(found(runStream, makeParser,
                         [](DocumentUpdate &update, const Blocks &) {
                           if (update.grown.id != 0)
                             update.grown.fromVersion++;
                         }),
                   "what grew is not"));
  CHECK(startsWith(found(runEdits, makeParser,
                         [](DocumentUpdate &update, const Blocks &) {
                           if (update.sameItems.id != 0)
                             update.sameItems.count++;
                         }),
                   "item "));
  CHECK(startsWith(found(runStream, makeParser,
                         [](DocumentUpdate &update, const Blocks &) { update.holdsBack = !update.holdsBack; }),
                   "endsInOpenCode or holdsBack"));
}

TEST_CASE("the checks find a parser that is not right") {
  // Shows something that depends on the pieces.
  CHECK(startsWith(found(runStream, faulty([](Markdown::ParsedBlocks &blocks, size_t pieces) {
                           if (pieces > 3 && !blocks.nodes.empty())
                             blocks.nodes.back()->setAttribute("pieces", "many");
                         })),
                   "block "));
  // Says that one more block is final.
  CHECK(found(runStream, faulty([](Markdown::ParsedBlocks &blocks, size_t) {
                blocks.finalCount += blocks.finalCount < blocks.first + blocks.nodes.size();
                blocks.finalItems = 0;
              })) != "");
  // Says that one more item is final, always the same way: only the whole tree shows it.
  CHECK(found(runStream, faulty([](Markdown::ParsedBlocks &blocks, size_t) {
                if (blocks.finalItems > 0)
                  blocks.finalItems += 2;
              })) != "");
}

TEST_CASE("the checks find a block that lost its id") {
  auto blocks = [](const std::vector<std::pair<std::string, uint64_t>> &contents) {
    Blocks blocks;
    for (const auto &[content, id] : contents) {
      auto node = std::make_shared<MarkdownASTNode>(documents::NodeType::Paragraph);
      node->content = content;
      blocks.push_back({id, 0, false, node});
    }
    return blocks;
  };
  const Blocks before = blocks({{"Start", 1}, {"X", 2}, {"X", 3}, {"A", 4}, {"End", 5}});
  CHECK(documents::checkIds(before, blocks({{"New", 1}, {"X", 2}, {"X", 3}, {"A", 4}, {"New end", 5}})) == "");
  // The blocks that are there twice do not make up for it.
  CHECK(documents::checkIds(before, blocks({{"New", 1}, {"X", 2}, {"X", 3}, {"A", 6}, {"New end", 5}})) != "");
  CHECK(documents::checkIds(before, blocks({{"Start", 6}, {"A", 4}, {"End", 5}})) != "");
  CHECK(documents::checkIds(before, blocks({{"New", 1}, {"A", 4}, {"End", 6}})) != "");
  // A new version is no better than a new id.
  Blocks after = blocks({{"New", 1}, {"A", 4}, {"New end", 5}});
  after[1].version = 1;
  CHECK(documents::checkIds(before, after) != "");
}

TEST_CASE("the checks find a node that was changed after it was handed out") {
  documents::CheckedDocument checked(makeParser, {});
  CHECK(checked.append("One\n\nTwo") == "");
  CHECK(checked.checkHeld() == "");
  const_cast<MarkdownASTNode &>(*checked.document().blocks()[1].node).content = "changed";
  CHECK(startsWith(checked.checkHeld(), "a node that was handed out"));
}
