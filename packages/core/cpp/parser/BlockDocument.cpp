#include "BlockDocument.hpp"
#include "Md4cDocumentParser.hpp"
#include <algorithm>

namespace Markdown {

namespace {

// The items of a list, the body rows of a table, nothing of other blocks.
const std::vector<std::shared_ptr<MarkdownASTNode>> &partsOf(const MarkdownASTNode &block) {
  static const std::vector<std::shared_ptr<MarkdownASTNode>> none;
  if (block.type == NodeType::UnorderedList || block.type == NodeType::OrderedList)
    return block.children;
  if (block.type == NodeType::Table)
    for (const auto &section : block.children)
      if (section->type == NodeType::TableBody)
        return section->children;
  return none;
}

size_t countSameParts(const MarkdownASTNode &was, const MarkdownASTNode &now) {
  const auto &before = partsOf(was);
  const auto &after = partsOf(now);
  size_t count = 0;
  while (count < before.size() && count < after.size() && isSameNode(*before[count], *after[count]))
    count++;
  return count;
}

using Nodes = std::vector<std::shared_ptr<MarkdownASTNode>>;
constexpr size_t npos = static_cast<size_t>(-1);

// For each of `nodes` the block of `before` that it is now, after an edit: the same one, also when others came or
// went in front of it, or the one that stood at its place. npos for a new one.
std::vector<size_t> findOrigins(const std::vector<DocumentBlock> &before, const Nodes &nodes) {
  std::vector<size_t> origins(nodes.size(), npos);
  size_t oldEnd = before.size(), newEnd = nodes.size();
  auto isSame = [&](size_t old, size_t now) {
    return old < oldEnd && now < newEnd && isSameNode(*before[old].node, *nodes[now]);
  };
  size_t head = 0;
  for (; isSame(head, head); head++)
    origins[head] = head;
  while (oldEnd > head && newEnd > head && isSame(oldEnd - 1, newEnd - 1))
    origins[--newEnd] = --oldEnd;

  // How far away a block is looked for between the two: more than one edit puts in as a rule, and few enough for
  // a text in which all blocks are others.
  constexpr size_t reach = 64;
  for (size_t old = head, now = head; now < newEnd && old < oldEnd; old++, now++) {
    if (!isSame(old, now) && !isSame(old + 1, now + 1)) {
      for (size_t n = 1; n <= reach; n++) {
        if (isSame(old, now + n)) {
          now += n;
          break;
        }
        if (isSame(old + n, now)) {
          old += n;
          break;
        }
      }
    }
    origins[now] = old;
  }
  return origins;
}

} // namespace

BlockDocument::BlockDocument(const DocumentOptions &options)
    : BlockDocument(std::make_unique<Md4cDocumentParser>(options)) {}

void BlockDocument::append(std::string_view utf8) {
  std::string text;
  utf8_.add(utf8, text);
  parser_->append(text);
}

DocumentUpdate BlockDocument::update() {
  return take(parser_->update(), false);
}

DocumentUpdate BlockDocument::finish() {
  std::string text;
  utf8_.end(text);
  parser_->append(text);
  return take(parser_->finish(), false);
}

DocumentUpdate BlockDocument::replace(size_t keepBytes, std::string_view utf8, bool ended) {
  if (keepBytes >= text().size()) {
    utf8_.clear();
    append(utf8);
    return ended ? finish() : update();
  }
  // Inside a character its first bytes are kept, for what follows to complete them.
  size_t start = keepBytes;
  while (start > 0 && (static_cast<unsigned char>(text()[start]) & 0xC0) == 0x80)
    start--;
  std::string added;
  utf8_.clear();
  utf8_.add(std::string_view(text()).substr(start, keepBytes - start), added);
  utf8_.add(utf8, added);
  if (ended)
    utf8_.end(added);
  return take(parser_->replace(start, added, ended), true);
}

void BlockDocument::reset() {
  parser_->reset();
  utf8_.clear();
  blocks_.clear();
}

// The blocks are the first ones of before and then those of `parsed`, which get their ids here.
DocumentUpdate BlockDocument::take(ParsedBlocks parsed, bool isEdit) {
  const auto first = blocks_.begin() + static_cast<std::ptrdiff_t>(parsed.first);
  const std::vector<DocumentBlock> before(std::make_move_iterator(first), std::make_move_iterator(blocks_.end()));
  blocks_.erase(first, blocks_.end());

  DocumentUpdate update;
  update.number = ++updates_;
  update.firstChanged = parsed.first + parsed.nodes.size();
  const std::vector<size_t> origins = isEdit ? findOrigins(before, parsed.nodes) : std::vector<size_t>();
  for (size_t i = 0; i < parsed.nodes.size(); i++) {
    const std::shared_ptr<MarkdownASTNode> &node = parsed.nodes[i];
    const size_t origin = isEdit ? origins[i] : i < before.size() ? i : npos;
    const DocumentBlock *was = origin == npos ? nullptr : &before[origin];
    const bool isUnchanged = was != nullptr && isSameNode(*was->node, *node);
    DocumentBlock block;
    if (isUnchanged) {
      block = *was;
    } else if (was != nullptr && was->node->type == node->type) {
      block = {was->id, was->version + 1, false, node};
      if (size_t count = isEdit && update.sameItems.id == 0 ? countSameParts(*was->node, *node) : 0; count > 0)
        update.sameItems = {block.id, count};
    } else {
      block = {++lastId_, 0, false, node};
    }
    block.isFinal = blocks_.size() < parsed.finalCount;
    if (!isUnchanged)
      update.changed.push_back(block.id);
    if (!isUnchanged || origin != i)
      update.firstChanged = std::min(update.firstChanged, blocks_.size());
    blocks_.push_back(std::move(block));
  }

  update.finalCount = parsed.finalCount;
  if (parsed.finalItems > 0)
    update.finalItems = {blocks_[parsed.finalCount].id, parsed.finalItems};
  update.endsInOpenCode = parsed.endsInOpenCode;
  update.holdsBack = parsed.holdsBack || utf8_.holdsBack();
  if (!isEdit && !before.empty() && !update.changed.empty() && update.changed.back() == before.back().id) {
    Growth growth = growthOf(*before.back().node, blocks_.back().node);
    if (growth.paragraph)
      update.grown = {std::move(growth), before.back().id, before.back().version};
  }
  return update;
}

} // namespace Markdown
