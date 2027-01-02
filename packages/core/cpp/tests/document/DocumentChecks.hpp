#pragma once

// What a BlockDocument promises, checked against the full trees after every step. Nothing here knows which
// parser runs: it is made by a function, and a document that gets the whole text at once is what the others are
// compared with.

#include "BlockDocument.hpp"
#include <algorithm>
#include <functional>
#include <map>
#include <random>
#include <set>
#include <string>
#include <vector>

namespace documents {

using Markdown::BlockDocument;
using Markdown::DocumentBlock;
using Markdown::DocumentOptions;
using Markdown::DocumentUpdate;
using Markdown::MarkdownASTNode;
using Markdown::NodeType;

using MakeParser = std::function<std::unique_ptr<Markdown::DocumentParser>(const DocumentOptions &)>;
// Breaks an update on purpose, for the tests of these checks.
using Spoil = std::function<void(DocumentUpdate &, const std::vector<DocumentBlock> &)>;

// A tree as text. Without `tight`, lists are written without the mark of a tight one: it can still change for
// items that are final.
inline void write(const MarkdownASTNode &node, std::string &out, bool tight = true) {
  out += '(' + std::to_string(static_cast<int>(node.type)) + ' ' + node.content;
  for (const auto &[key, value] : std::map<std::string, std::string>(node.attributes.begin(), node.attributes.end()))
    if (tight || key != "tight")
      out += " {" + key + '=' + value + '}';
  for (const auto &child : node.children)
    write(*child, out, tight);
  out += ')';
}

inline std::string written(const MarkdownASTNode &node, bool tight = true) {
  std::string out;
  write(node, out, tight);
  return out;
}

inline const std::vector<std::shared_ptr<MarkdownASTNode>> &partsOf(const MarkdownASTNode &block) {
  static const std::vector<std::shared_ptr<MarkdownASTNode>> none;
  if (block.type == NodeType::UnorderedList || block.type == NodeType::OrderedList)
    return block.children;
  if (block.type == NodeType::Table)
    for (const auto &section : block.children)
      if (section->type == NodeType::TableBody)
        return section->children;
  return none;
}

// A block as it reads: its structure, and text with its marks joined where nothing but the nodes divides it.
class Reading {
public:
  explicit Reading(const MarkdownASTNode &block) {
    read(block, {});
  }
  // What Grown says of the block before, done to it.
  void grow(const std::vector<Markdown::TextRun> &added, bool isCode) {
    size_t end = parts_.size();
    while (end > 0 && parts_[end - 1].first == "end")
      end--;
    std::vector<std::pair<std::string, std::string>> closing(parts_.begin() + static_cast<std::ptrdiff_t>(end),
                                                             parts_.end());
    parts_.resize(end);
    if (isCode && end > 0)
      parts_.back().second.resize(parts_.back().second.find_last_not_of('\n') + 1);
    for (const auto &run : added)
      add(marksOf(run.marks, run.url), run.text);
    parts_.insert(parts_.end(), closing.begin(), closing.end());
  }
  bool operator==(const Reading &other) const {
    return parts_ == other.parts_;
  }

private:
  static std::string marksOf(const std::vector<NodeType> &marks, const std::string &url) {
    std::string out = "text";
    for (NodeType mark : marks)
      out += ' ' + std::to_string(static_cast<int>(mark));
    return out + ' ' + url;
  }
  void add(const std::string &marks, const std::string &text) {
    if (!parts_.empty() && parts_.back().first == marks)
      parts_.back().second += text;
    else
      parts_.emplace_back(marks, text);
  }
  void read(const MarkdownASTNode &node, Markdown::TextRun look) {
    static const std::set<NodeType> marks = {NodeType::Strong,    NodeType::Emphasis,  NodeType::Strikethrough,
                                             NodeType::Underline, NodeType::Highlight, NodeType::Superscript,
                                             NodeType::Subscript, NodeType::Code,      NodeType::Link};
    if (node.type == NodeType::Text || node.type == NodeType::SoftBreak) {
      add(marksOf(look.marks, look.url), node.type == NodeType::Text ? node.content : " ");
      return;
    }
    if (marks.count(node.type) != 0) {
      look.marks.push_back(node.type);
      if (node.type == NodeType::Link && node.attributes.count("url") != 0)
        look.url = node.attributes.at("url");
      for (const auto &child : node.children)
        read(*child, look);
      return;
    }
    std::string head = std::to_string(static_cast<int>(node.type));
    for (const auto &[key, value] : std::map<std::string, std::string>(node.attributes.begin(), node.attributes.end()))
      head += " {" + key + '=' + value + '}';
    parts_.emplace_back(head, "");
    for (const auto &child : node.children)
      read(*child, {});
    parts_.emplace_back("end", "");
  }

  std::vector<std::pair<std::string, std::string>> parts_;
};

// A document together with what it said before. Every step returns what is wrong, or nothing.
class CheckedDocument {
public:
  CheckedDocument(const MakeParser &make, const DocumentOptions &options, Spoil spoil = nullptr)
      : make_(make), options_(options), spoil_(std::move(spoil)), document_(make(options)) {}

  const BlockDocument &document() const {
    return document_;
  }
  const DocumentUpdate &update() const {
    return update_;
  }

  std::string append(const std::string &bytes) {
    given_ += bytes;
    document_.append(bytes);
    return take(document_.update(), Step::Append);
  }
  std::string finish() {
    DocumentUpdate update = document_.finish();
    given_ = document_.text();
    return take(std::move(update), Step::Finish);
  }
  std::string replace(size_t keepBytes, const std::string &bytes, bool ended) {
    // At the very end it is the same as to append.
    bool isEdit = keepBytes < document_.text().size();
    given_ = document_.text().substr(0, keepBytes) + bytes;
    DocumentUpdate update = document_.replace(keepBytes, bytes, ended);
    if (ended)
      given_ = document_.text();
    if (!isEdit)
      return take(std::move(update), ended ? Step::Finish : Step::Append);
    return take(std::move(update), ended ? Step::ReplaceAll : Step::Replace);
  }

  // Nodes handed out earlier are as they were.
  std::string checkHeld() const {
    for (const auto &[node, text] : held_)
      if (written(*node) != text)
        return "a node that was handed out was changed: " + text + " is now " + written(*node);
    return {};
  }

  // How often the hints were there, so that a test can see that it tested them.
  size_t grownCount = 0, finalItemsCount = 0, sameItemsCount = 0, finalSum = 0, movedCount = 0;

private:
  enum class Step { Append, Finish, Replace, ReplaceAll };

  std::string take(DocumentUpdate update, Step step) {
    std::vector<DocumentBlock> before = std::move(blocks_);
    blocks_ = document_.blocks();
    if (spoil_)
      spoil_(update, blocks_);
    std::string wrong = checkUpdate(before, update, step);
    if (wrong.empty())
      wrong = checkFresh(update, step);
    if (wrong.empty() && step != Step::Finish && step != Step::ReplaceAll)
      wrong = checkFinal(update);
    if (wrong.empty() && !blocks_.empty() && held_.size() < 40) {
      const DocumentBlock &block = blocks_[update.number % blocks_.size()];
      held_.emplace_back(block.node, written(*block.node));
      held_.emplace_back(blocks_.back().node, written(*blocks_.back().node));
    }
    update_ = std::move(update);
    return wrong;
  }

  // A document that is given the same text in one go shows the same.
  std::string checkFresh(const DocumentUpdate &update, Step step) {
    BlockDocument fresh(make_(options_));
    fresh.append(given_);
    bool ended = step == Step::Finish || step == Step::ReplaceAll;
    DocumentUpdate whole = ended ? fresh.finish() : fresh.update();
    if (fresh.text() != document_.text())
      return "the text is another: " + document_.text();
    for (size_t i = 0; i < blocks_.size() && i < fresh.blocks().size(); i++)
      if (!Markdown::isSameNode(*blocks_[i].node, *fresh.blocks()[i].node))
        return "block " + std::to_string(i) + " is\n" + written(*blocks_[i].node) + "\nin one go it is\n" +
               written(*fresh.blocks()[i].node);
    if (blocks_.size() != fresh.blocks().size())
      return std::to_string(blocks_.size()) + " blocks, in one go " + std::to_string(fresh.blocks().size());
    if (update.finalCount != whole.finalCount)
      return std::to_string(update.finalCount) + " final blocks, in one go " + std::to_string(whole.finalCount);
    if (update.finalItems.count != whole.finalItems.count)
      return std::to_string(update.finalItems.count) + " final items, in one go " +
             std::to_string(whole.finalItems.count);
    if (update.endsInOpenCode != whole.endsInOpenCode || update.holdsBack != whole.holdsBack)
      return "endsInOpenCode or holdsBack differ from one go";
    return {};
  }

  // What is final is what a parse of the lines so far gives.
  std::string checkFinal(const DocumentUpdate &update) {
    finalSum += update.finalCount;
    const std::string &text = document_.text();
    BlockDocument complete(make_(options_));
    complete.append(text.substr(0, text.rfind('\n') + 1));
    complete.finish();
    const auto &whole = complete.blocks();
    for (size_t i = 0; i < update.finalCount; i++)
      if (i >= whole.size() || !Markdown::isSameNode(*blocks_[i].node, *whole[i].node))
        return "final block " + std::to_string(i) + " is\n" + written(*blocks_[i].node) + "\nin a whole parse\n" +
               (i < whole.size() ? written(*whole[i].node) : "missing");
    if (update.finalItems.id == 0)
      return update.finalItems.count == 0 ? "" : "final items without a block";
    finalItemsCount++;
    size_t at = update.finalCount;
    if (at >= blocks_.size() || blocks_[at].id != update.finalItems.id)
      return "final items of a block that is not the first open one";
    const auto &parts = partsOf(*blocks_[at].node);
    if (at >= whole.size() || parts.size() < update.finalItems.count ||
        partsOf(*whole[at].node).size() < update.finalItems.count)
      return "more final items than items";
    for (size_t i = 0; i < update.finalItems.count; i++)
      if (written(*parts[i], false) != written(*partsOf(*whole[at].node)[i], false))
        return "final item " + std::to_string(i) + " is\n" + written(*parts[i]) + "\nin a whole parse\n" +
               written(*partsOf(*whole[at].node)[i]);
    return {};
  }

  // The update says what happened to the blocks.
  std::string checkUpdate(const std::vector<DocumentBlock> &before, const DocumentUpdate &update, Step step) {
    bool isEdit = step == Step::Replace || step == Step::ReplaceAll;
    if (update.number != update_.number + 1)
      return "the number of the update is off";
    std::map<uint64_t, const DocumentBlock *> byId;
    for (const auto &block : before)
      byId[block.id] = &block;

    size_t firstChanged = blocks_.size();
    std::vector<uint64_t> changed;
    std::set<uint64_t> ids;
    for (size_t i = 0; i < blocks_.size(); i++) {
      const DocumentBlock &block = blocks_[i];
      if (block.id == 0 || !ids.insert(block.id).second)
        return "id " + std::to_string(block.id) + " twice";
      if (block.isFinal != (i < update.finalCount))
        return "isFinal of block " + std::to_string(i) + " is wrong";
      auto was = byId.find(block.id);
      bool isNew = was == byId.end();
      if (isNew && used_.count(block.id) != 0)
        return "id " + std::to_string(block.id) + " was used before";
      if (!isNew && block.version < was->second->version)
        return "a version went back";
      bool isSame = !isNew && block.version == was->second->version;
      if (isSame && block.node != was->second->node)
        return "the same version has another node";
      if (!isNew && !isSame && Markdown::isSameNode(*block.node, *was->second->node))
        return "a new version of block " + std::to_string(i) + " without a change";
      if (!isNew && block.node->type != was->second->node->type)
        return "a block of another kind has the id of before";
      if (!isSame)
        changed.push_back(block.id);
      if (firstChanged == blocks_.size() && (!isSame || i >= before.size() || before[i].id != block.id))
        firstChanged = i;
      if (!isEdit && i < before.size() && (before[i].id == block.id) != (before[i].node->type == block.node->type))
        return "block " + std::to_string(i) + " has the wrong id for its place and kind";
      if (!isEdit && !isNew && (i >= before.size() || before[i].id != block.id))
        return "a block moved without an edit";
    }
    used_.insert(ids.begin(), ids.end());
    if (update.changed != changed)
      return "`changed` is wrong";
    if (update.firstChanged != firstChanged)
      return "`firstChanged` is " + std::to_string(update.firstChanged) + ", not " + std::to_string(firstChanged);
    // Only what may be a definition changes what was final.
    size_t final = 0;
    while (final < before.size() && before[final].isFinal)
      final++;
    if (step == Step::Append && !wasEnded_ && (firstChanged < final || update.finalCount < final) &&
        given_.find("]:") == std::string::npos)
      return "a final block changed";
    wasEnded_ = step == Step::Finish || step == Step::ReplaceAll;

    if (isEdit)
      if (std::string wrong = checkEdit(before); !wrong.empty())
        return wrong;
    if (update.sameItems.id != 0) {
      sameItemsCount++;
      const DocumentBlock *now = nullptr;
      for (const auto &block : blocks_)
        if (block.id == update.sameItems.id)
          now = &block;
      auto was = byId.find(update.sameItems.id);
      if (!isEdit || now == nullptr || was == byId.end())
        return "sameItems of a block that is not there";
      const auto &old = partsOf(*was->second->node), &parts = partsOf(*now->node);
      for (size_t i = 0; i < update.sameItems.count; i++)
        if (i >= old.size() || i >= parts.size() || !Markdown::isSameNode(*old[i], *parts[i]))
          return "item " + std::to_string(i) + " is not the same";
    }
    if (update.grown.id != 0) {
      grownCount++;
      auto was = byId.find(update.grown.id);
      if (blocks_.empty() || blocks_.back().id != update.grown.id || was == byId.end() ||
          was->second->version != update.grown.fromVersion)
        return "what grew is not the last block";
      Reading reading(*was->second->node);
      reading.grow(update.grown.added, update.grown.paragraph->type == NodeType::CodeBlock);
      if (!(reading == Reading(*blocks_.back().node)))
        return "with what grew the block is not what it is now:\n" + written(*was->second->node) + "\n" +
               written(*blocks_.back().node);
      const MarkdownASTNode *last = blocks_.back().node.get();
      while (last != update.grown.paragraph.get() && !last->children.empty())
        last = last->children.back().get();
      if (last != update.grown.paragraph.get())
        return "what grew is not at the end of the block";
    }
    return {};
  }

  // Blocks an edit did not touch keep id and version, from the start of the document and from its end.
  std::string checkEdit(const std::vector<DocumentBlock> &before) {
    size_t head = 0;
    while (head < before.size() && head < blocks_.size() &&
           Markdown::isSameNode(*before[head].node, *blocks_[head].node)) {
      if (before[head].id != blocks_[head].id || before[head].version != blocks_[head].version)
        return "block " + std::to_string(head) + " is the same and has another id";
      head++;
    }
    for (size_t tail = 1; head + tail <= before.size() && head + tail <= blocks_.size(); tail++) {
      const DocumentBlock &was = before[before.size() - tail], &now = blocks_[blocks_.size() - tail];
      if (!Markdown::isSameNode(*was.node, *now.node))
        break;
      if (was.id != now.id || was.version != now.version)
        return "block " + std::to_string(tail) + " from the end is the same and has another id";
      movedCount += before.size() != blocks_.size();
    }
    // Between the two, what is there once before and now: as many keep them as there are, when all of these still
    // stand in the same order.
    std::map<std::string, std::vector<const DocumentBlock *>> was, now;
    for (const DocumentBlock &block : before)
      was[written(*block.node)].push_back(&block);
    for (const DocumentBlock &block : blocks_)
      now[written(*block.node)].push_back(&block);
    size_t kept = 0, stayed = 0;
    const DocumentBlock *last = nullptr;
    for (const DocumentBlock &block : blocks_) {
      const std::string text = written(*block.node);
      const auto &old = was[text];
      kept += std::any_of(old.begin(), old.end(), [&](const DocumentBlock *one) {
        return one->id == block.id && one->version == block.version;
      });
      if (old.size() != 1 || now[text].size() != 1)
        continue;
      if (last != nullptr && old[0] < last)
        return {};
      last = old[0];
      stayed++;
    }
    if (kept < stayed)
      return std::to_string(stayed) + " blocks are the same, and only " + std::to_string(kept) + " keep their id";
    return {};
  }

  MakeParser make_;
  DocumentOptions options_;
  Spoil spoil_;
  BlockDocument document_;
  std::string given_; // all bytes, also those of a character that is not complete
  bool wasEnded_ = false;
  std::vector<DocumentBlock> blocks_;
  std::set<uint64_t> used_;
  DocumentUpdate update_;
  std::vector<std::pair<std::shared_ptr<const MarkdownASTNode>, std::string>> held_;
};

} // namespace documents
