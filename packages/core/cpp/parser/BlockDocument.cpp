#include "BlockDocument.hpp"
#include "Md4cDocumentParser.hpp"
#include <algorithm>
#include <unordered_map>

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

// The same for nodes that are the same, and as good as never for others.
uint64_t hashOf(const MarkdownASTNode &node) {
  const std::hash<std::string> hash;
  auto mix = [](uint64_t value) {
    value = (value ^ (value >> 32)) * 0x9E3779B97F4A7C15u;
    return value ^ (value >> 29);
  };
  uint64_t attributes = 0; // in any order
  for (const auto &[key, value] : node.attributes)
    attributes += mix(mix(hash(key)) + hash(value));
  uint64_t result = mix(mix(mix(static_cast<uint64_t>(node.type)) + hash(node.content)) + attributes);
  for (const auto &child : node.children)
    result = mix(result + hashOf(*child));
  return result;
}

// A stretch of blocks by what is in them.
class Contents {
public:
  // `nodeAt`: the node at an index.
  template <typename NodeAt> Contents(size_t start, size_t end, NodeAt nodeAt) : start_(start) {
    for (size_t i = start; i < end; i++) {
      hashes_.push_back(hashOf(nodeAt(i)));
      places_[hashes_.back()].push_back(i);
    }
  }
  uint64_t at(size_t index) const {
    return hashes_[index - start_];
  }
  // The place of a content that is there once; npos for others.
  size_t onlyPlaceOf(uint64_t content) const {
    auto found = places_.find(content);
    return found == places_.end() || found->second.size() != 1 ? npos : found->second[0];
  }
  // How far it is from `from` to the next place of a content before `end`; npos when there is none.
  size_t distanceTo(uint64_t content, size_t from, size_t end) const {
    auto found = places_.find(content);
    if (found == places_.end())
      return npos;
    auto next = std::lower_bound(found->second.begin(), found->second.end(), from);
    return next == found->second.end() || *next >= end ? npos : *next - from;
  }

private:
  size_t start_;
  std::vector<uint64_t> hashes_;
  std::unordered_map<uint64_t, std::vector<size_t>> places_;
};

struct Pair {
  size_t old, now;
};

// Of pairs in the order of `now`, as many as also are in the order of `old`.
std::vector<Pair> inOrder(const std::vector<Pair> &pairs) {
  // For each length the pair with the smallest `old` that such a row can end with, and the one in front of each.
  std::vector<size_t> ends, previous(pairs.size(), npos);
  for (size_t i = 0; i < pairs.size(); i++) {
    auto end = std::lower_bound(ends.begin(), ends.end(), pairs[i].old,
                                [&](size_t pair, size_t old) { return pairs[pair].old < old; });
    if (end != ends.begin())
      previous[i] = *(end - 1);
    if (end == ends.end())
      ends.push_back(i);
    else
      *end = i;
  }
  std::vector<Pair> row;
  for (size_t i = ends.empty() ? npos : ends.back(); i != npos; i = previous[i])
    row.push_back(pairs[i]);
  std::reverse(row.begin(), row.end());
  return row;
}

// For each of `nodes` the block of `before` that it is now, after an edit: the same one, also when others came or
// went in front of it, or the one that stood at its place. npos for a new one.
std::vector<size_t> findOrigins(const std::vector<DocumentBlock> &before, const Nodes &nodes) {
  std::vector<size_t> origins(nodes.size(), npos);
  size_t oldEnd = before.size(), newEnd = nodes.size(), head = 0;
  for (; head < oldEnd && head < newEnd && isSameNode(*before[head].node, *nodes[head]); head++)
    origins[head] = head;
  while (oldEnd > head && newEnd > head && isSameNode(*before[oldEnd - 1].node, *nodes[newEnd - 1]))
    origins[--newEnd] = --oldEnd;
  if (oldEnd == head || newEnd == head)
    return origins;
  if (oldEnd == head + 1 && newEnd == head + 1) {
    origins[head] = head;
    return origins;
  }

  // Between the two, first what is there once before and now.
  const Contents was(head, oldEnd, [&](size_t i) -> const MarkdownASTNode & { return *before[i].node; });
  const Contents is(head, newEnd, [&](size_t i) -> const MarkdownASTNode & { return *nodes[i]; });
  std::vector<Pair> pairs;
  for (size_t now = head; now < newEnd; now++)
    if (is.onlyPlaceOf(is.at(now)) != npos && was.onlyPlaceOf(is.at(now)) != npos)
      pairs.push_back({was.onlyPlaceOf(is.at(now)), now});
  pairs = inOrder(pairs);
  pairs.push_back({oldEnd, newEnd});

  // And between these, in turn, what is the same next.
  size_t old = head, now = head;
  for (const Pair &next : pairs) {
    auto isSame = [&](size_t a, size_t b) { return a < next.old && b < next.now && was.at(a) == is.at(b); };
    auto countSame = [&](size_t a, size_t b) {
      size_t count = 0;
      while (isSame(a + count, b + count))
        count++;
      return count;
    };
    for (; old < next.old && now < next.now; old++, now++) {
      if (!isSame(old, now)) {
        // Moved only when more blocks in a row are the same then. What is counted is not looked at again.
        const size_t added = is.distanceTo(was.at(old), now, next.now);
        const size_t removed = was.distanceTo(is.at(now), old, next.old);
        const size_t stay = countSame(old + 1, now + 1);
        if (added != npos && added <= removed)
          now += countSame(old, now + added) > stay ? added : 0;
        else if (removed != npos)
          old += countSame(old + removed, now) > stay ? removed : 0;
      }
      origins[now] = old;
    }
    if (next.now != newEnd)
      origins[next.now] = next.old;
    old = next.old + 1;
    now = next.now + 1;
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
