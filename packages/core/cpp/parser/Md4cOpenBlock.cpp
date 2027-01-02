// The block that is still being written. In a long list, table or piece of code all but the end can no longer
// change, so that is kept and only the end is parsed on every update.
#include "Md4cDocumentParser.hpp"
#include "TextScan.hpp"
#include <algorithm>

namespace Markdown {

namespace {

constexpr size_t npos = std::string::npos;

bool isList(const MarkdownASTNode &node) {
  return node.type == NodeType::UnorderedList || node.type == NodeType::OrderedList;
}

// Whether a list is loose: a blank line anywhere between its items or in one makes all of them, also earlier
// ones. The parser says it in the paragraphs of the items. Nothing when none has one, or when one holds something
// that a loose list not only marks otherwise: text outside a paragraph, a formula, a task without text.
std::optional<bool> isLoose(const MarkdownASTNode &list) {
  std::optional<bool> loose;
  auto isFormula = [](const auto &node) { return node->type == NodeType::LatexMathDisplay; };
  for (const auto &item : list.children) {
    const auto &children = item->children;
    bool startsWithText =
        !children.empty() && children[0]->type == NodeType::Paragraph && !children[0]->children.empty();
    if (!startsWithText && item->attributes.count("isTask") != 0)
      return std::nullopt;
    for (const auto &child : children) {
      switch (child->type) {
        case NodeType::Paragraph:
          if (std::any_of(child->children.begin(), child->children.end(), isFormula))
            return std::nullopt;
          loose = child->attributes.count("tight") == 0;
          break;
        case NodeType::Heading:
        case NodeType::Blockquote:
        case NodeType::Admonition:
        case NodeType::UnorderedList:
        case NodeType::OrderedList:
        case NodeType::CodeBlock:
        case NodeType::ThematicBreak:
        case NodeType::BlankLine:
        case NodeType::Table:
          break;
        default:
          return std::nullopt;
      }
    }
  }
  return loose;
}

// Marks the items anew, as copies: hosts hold the nodes.
void setLoose(std::vector<std::shared_ptr<MarkdownASTNode>> &items, bool loose) {
  for (auto &item : items) {
    auto copy = std::make_shared<MarkdownASTNode>(*item);
    for (auto &child : copy->children) {
      if (child->type != NodeType::Paragraph || (child->attributes.count("tight") == 0) == loose)
        continue;
      auto paragraph = std::make_shared<MarkdownASTNode>(*child);
      if (loose)
        paragraph->attributes.erase("tight");
      else
        paragraph->setAttribute("tight", "true");
      child = std::move(paragraph);
    }
    item = std::move(copy);
  }
}

// Whether a line is nothing but markers of items and quotes. What follows decides what such an item is, and a
// blank line in front of it does not make the list loose.
bool hasBareMarker(std::string_view text) {
  while (!text.empty()) {
    size_t end = std::min(text.find('\n'), text.size());
    std::string_view line = text.substr(0, end);
    text.remove_prefix(std::min(end + 1, text.size()));
    bool hasMarker = false;
    while (!isBlank(line)) {
      line.remove_prefix(line.find_first_not_of(" \t\r\f\v"));
      size_t digits = std::min(line.find_first_not_of("0123456789"), line.size());
      std::string_view marker = digits == 0 ? "-+*>" : ".)";
      if (digits == line.size() || marker.find(line[digits]) == npos ||
          (line[digits] != '>' && digits + 1 < line.size() && !isWhitespace(line[digits + 1])))
        break;
      hasMarker = true;
      line.remove_prefix(digits + 1);
    }
    if (hasMarker && isBlank(line))
      return true;
  }
  return false;
}

// Whether `text` has what its nodes do not tell: a line that begins with HTML, since in the items of a tight list
// the text around it runs together, or a zero byte, which the parser leaves out.
bool hasUnseen(std::string_view text) {
  if (text.find('\0') != npos)
    return true;
  while (!text.empty()) {
    size_t start = text.find_first_not_of(" \t>-+*.)0123456789");
    if (start < text.size() && text[start] == '<')
      return true;
    text.remove_prefix(std::min(text.find('\n'), text.size() - 1) + 1);
  }
  return false;
}

// Whether a quote is the last thing in `node`. md4c takes the box of a task right behind one for text.
bool endsWithQuote(const MarkdownASTNode &node) {
  if (node.type == NodeType::Blockquote || node.type == NodeType::Admonition)
    return true;
  return !node.children.empty() && endsWithQuote(*node.children.back());
}

MarkdownASTNode *bodyOf(const MarkdownASTNode &table) {
  for (const auto &section : table.children)
    if (section->type == NodeType::TableBody)
      return section.get();
  return nullptr;
}

MarkdownASTNode *textOf(const MarkdownASTNode &code) {
  bool hasText = code.type == NodeType::CodeBlock && code.children.size() == 1;
  return hasText && code.children[0]->type == NodeType::Text ? code.children[0].get() : nullptr;
}

size_t endOfLine(const std::string &text, size_t from) {
  size_t end = text.find('\n', from);
  return end == npos ? text.size() : end + 1;
}

} // namespace

// The text that is parsed on every update, up to `end`.
std::string Md4cDocumentParser::openText(size_t end) const {
  return prefix_ + source_.substr(place_.openStart, end == npos ? npos : end - place_.openStart);
}

// Keeps what of the open block can no longer change, and was not kept before.
void Md4cDocumentParser::keepParts() {
  if (!place_.keepsMore || place_.blockStart == source_.size())
    return;
  char first = source_[place_.blockStart];
  if (!itemStarts_.empty())
    keepItems();
  else if (first == '`' || first == '~')
    keepCode();
  else
    keepRows();
}

// Hosts get a list whose last two items are open: the last one grows, and a blank line may still come between
// the two.
void Md4cDocumentParser::keepItems() {
  auto next = std::upper_bound(itemStarts_.begin(), itemStarts_.end(), place_.openStart);
  for (; itemStarts_.end() - next > 1 && place_.keepsMore; ++next) {
    size_t last = *(next + 1);
    bool isPlain = !hasBareMarker(std::string_view(source_).substr(place_.openStart, last - place_.openStart));
    place_.keepsMore = isPlain && keepItem(*next);
    if (place_.keepsMore)
      savePlace(endOfLine(source_, last));
  }
}

// Keeps the first open item, when `next` begins another one of the same list. The parser has the last word on
// that: it gets the item, and the next one with the probe for its text.
bool Md4cDocumentParser::keepItem(size_t next) {
  std::string item = source_.substr(place_.openStart, next - place_.openStart);
  if (hasUnseen(item))
    return false;
  size_t marker = source_.find_first_not_of(' ', next);
  size_t markerEnd = source_.find_first_of(" \t\r\n", marker);
  const std::string probe = probeFor(item);
  Nodes nodes = parse(item + source_.substr(next, markerEnd - next) + " " + probe + "\n", place_.openStart,
                      place_.isAfterBlank, definitions_);
  if (nodes.size() != 1 || !isList(*nodes[0]) || nodes[0]->children.size() < 2)
    return false;
  MarkdownASTNode &list = *nodes[0];
  const MarkdownASTNode *last = list.children.back().get();
  while (last->children.size() == 1)
    last = last->children[0].get();
  if (last->type != NodeType::Text || last->content != probe)
    return false;
  std::optional<bool> isListLoose = isLoose(list);
  if (!isListLoose)
    return false;
  const bool loose = *isListLoose;
  list.children.pop_back();
  size_t text = source_.find_first_not_of(" \t", markerEnd);
  if (source_[text] == '[' && endsWithQuote(*list.children.back()))
    return false;

  if (keptItems_.empty()) {
    listAttributes_ = list.attributes;
    keptShowsLoose_ = loose;
  } else if (loose != keptShowsLoose_) {
    setLoose(list.children, keptShowsLoose_);
  }
  keptItems_.insert(keptItems_.end(), list.children.begin(), list.children.end());
  place_.keptItems = keptItems_.size();
  place_.keptIsLoose = place_.keptIsLoose || loose;
  place_.openStart = next;
  return true;
}

// Rows are a line each. All but the last two complete ones are kept, and the head of the table stays in front
// of the others.
void Md4cDocumentParser::keepRows() {
  if (!options_.blocks.tables)
    return;
  size_t head = place_.blockStart, body = endOfLine(source_, endOfLine(source_, head));
  size_t delimiter = endOfLine(source_, head);
  std::string_view second = std::string_view(source_).substr(delimiter, body - delimiter);
  // With more columns than that md4c also looks how full they are, in all rows together.
  constexpr std::ptrdiff_t mostColumns = 32;
  if (std::count(second.begin(), second.end(), '|') >= mostColumns)
    return;
  if (second.find('-') == npos || second.find_first_not_of("|-: \t\r\n") != npos || source_[head] == '<')
    return;
  std::vector<size_t> ends;
  for (size_t at = std::max(place_.openStart, body);;) {
    at = source_.find('\n', at);
    if (at == npos)
      break;
    ends.push_back(++at);
  }
  if (ends.size() < 3)
    return;
  std::string prefix = source_.substr(head, body - head);
  size_t from = std::max(place_.openStart, body);
  Nodes nodes = parse(prefix + source_.substr(from, ends.back() - from), head, place_.isAfterBlank, definitions_);
  const MarkdownASTNode *rows = nodes.empty() || nodes[0]->type != NodeType::Table ? nullptr : bodyOf(*nodes[0]);
  size_t complete = rows != nullptr && rows->children.size() <= ends.size() ? rows->children.size() : 0;
  for (size_t i = 0; i + 2 < complete; i++) {
    prefix_ = prefix;
    keptItems_.push_back(rows->children[i]);
    place_.keptItems = keptItems_.size();
    place_.openStart = ends[i];
    savePlace(ends[i + 2]);
  }
  // With fewer rows than lines the table is over.
  place_.keepsMore = complete == ends.size();
}

// Code between fences, whose lines are kept in steps, with the opening fence in front of the others. Not the
// last complete line: hosts get code that ends with a line that is written.
void Md4cDocumentParser::keepCode() {
  constexpr size_t step = 512; // bytes: each costs a parse, and no update parses more than this and a line again
  const size_t code = endOfLine(source_, place_.blockStart);
  for (size_t line = std::max(place_.openStart, code);;) {
    size_t end = endOfLine(source_, line), next = endOfLine(source_, end);
    if (next == end || source_[next - 1] != '\n')
      return;
    line = end;
    size_t from = std::max(place_.openStart, code);
    if (end - from < step)
      continue;
    // With one more line behind them they have to be code, line for line: then the fence is open.
    const std::string fence = source_.substr(place_.blockStart, code - place_.blockStart);
    const std::string lines = source_.substr(from, end - from) + "x\n";
    Nodes nodes = parse(fence + lines, 0, false, {});
    const MarkdownASTNode *text = nodes.empty() ? nullptr : textOf(*nodes[0]);
    if (text == nullptr ||
        std::count(text->content.begin(), text->content.end(), '\n') != std::count(lines.begin(), lines.end(), '\n')) {
      place_.keepsMore = false;
      return;
    }
    keptCode_.append(text->content, 0, text->content.size() - 2);
    prefix_ = fence;
    place_.keptCode = keptCode_.size();
    place_.openStart = end;
    savePlace(next);
  }
}

// The blocks of `markdown`, which is the open text as it is shown, with what is kept of the first one. `holdsBack`:
// some of the text is missing in it.
Md4cDocumentParser::Nodes Md4cDocumentParser::openBlocks(std::string markdown, bool holdsBack) {
  Nodes nodes = parse(markdown, place_.openStart - prefix_.size(), place_.isAfterBlank, definitions_);
  if (joinKept(nodes))
    return nodes;
  // A table that is held back as a whole stays so, with the rows that are kept.
  if (!prefix_.empty() && markdown.find_first_not_of(" \t\r\n") == npos)
    return {};
  // What is kept is parsed again with the rest, and must not change for what only looks like a definition until the
  // text that is held back shows.
  if (holdsBack) {
    size_t paragraph = markdown.rfind("\n\n");
    size_t label = markdown.find("]:", paragraph == npos ? 0 : paragraph);
    if (label != npos)
      markdown.resize(markdown.rfind('\n', label) + 1);
  }
  const std::string kept = source_.substr(place_.blockStart, place_.openStart - place_.blockStart);
  // When the line is held back that the open items begin with, the rest of them stands behind the list.
  if (prefix_.empty() && !nodes.empty() && !isList(*nodes[0]) && nodes[0]->type != NodeType::Video) {
    Nodes list = parse(kept, place_.blockStart, place_.isAfterBlank, definitions_);
    nodes.insert(nodes.begin(), list.begin(), list.end());
    return nodes;
  }
  if (startsWith(markdown, prefix_))
    markdown.erase(0, prefix_.size());
  return parse(kept + markdown, place_.blockStart, place_.isAfterBlank, definitions_);
}

// Puts what is kept back in front. The nodes were made by this parse, so they can still be changed. False when
// they do not fit: nothing of the block shows, an item that is only a video became a block of its own, or the
// items do not tell whether the list is loose.
bool Md4cDocumentParser::joinKept(Nodes &nodes) {
  if (keptItems_.empty() && keptCode_.empty())
    return true;
  if (nodes.empty())
    return false;
  MarkdownASTNode &first = *nodes[0];
  if (!keptCode_.empty()) {
    MarkdownASTNode *text = textOf(first);
    if (text != nullptr)
      text->content.insert(0, keptCode_);
    return text != nullptr;
  }
  if (!prefix_.empty()) {
    MarkdownASTNode *body = first.type == NodeType::Table ? bodyOf(first) : nullptr;
    if (body == nullptr)
      return false;
    body->children.insert(body->children.begin(), keptItems_.begin(), keptItems_.end());
    first.setAttribute("bodyRowCount", std::to_string(body->children.size()));
    return true;
  }
  if (!isList(first) || (nodes.size() > 1 && nodes[1]->type == NodeType::Video))
    return false;
  std::optional<bool> isRestLoose = isLoose(first);
  if (!isRestLoose)
    return false;
  const bool loose = place_.keptIsLoose || *isRestLoose;
  if (loose != *isRestLoose && hasUnseen(std::string_view(source_).substr(place_.openStart)))
    return false;
  first.attributes = listAttributes_;
  if (loose != keptShowsLoose_) {
    setLoose(keptItems_, loose);
    keptShowsLoose_ = loose;
  }
  if (loose != *isRestLoose)
    setLoose(first.children, loose);
  first.children.insert(first.children.begin(), keptItems_.begin(), keptItems_.end());
  return true;
}

// Back to the start of the open block.
void Md4cDocumentParser::dropKept() {
  while (!places_.empty() && places_.back().openStart != places_.back().blockStart)
    places_.pop_back();
  place_.openStart = place_.blockStart;
  place_.keptItems = place_.keptCode = 0;
  place_.keptIsLoose = false;
  keptItems_.clear();
  keptCode_.clear();
  prefix_.clear();
  listAttributes_.clear();
  keptShowsLoose_ = false;
}

// `seen`: the bytes that decided it, as far as they are there.
void Md4cDocumentParser::savePlace(size_t seen) {
  place_.seen = std::min(seen, source_.size());
  places_.push_back(place_);
  // The lines of the block are read again from there.
  places_.back().refused = 0;
}

} // namespace Markdown
