#include "InputInternal.hpp"
#include "MD4CParser.hpp"
#include "Utf16.hpp"
#include <algorithm>
#include <array>
#include <bitset>
#include <charconv>
#include <iterator>
#include <memory>
#include <optional>
#include <string>

// Markdown to plain text and ranges by walking md4c's AST, building the UTF-16
// text directly.
namespace Markdown::Input {

namespace {

using Markdown::MarkdownASTNode;
using Markdown::NodeType;

// Past this depth the walk gives up rather than overflow the stack.
constexpr int kMaxWalkDepth = 512;

// Every code line holds a copy of its block's language, so a longer info word is dropped.
constexpr size_t kMaxLanguageBytes = 256;

constexpr int kPlainQuote = -1;

// Where the whitespace stand-ins come from: spaces md4c never reads as an indent
// but lets a style open after. None has a named entity.
constexpr std::array<char16_t, 6> kStandInSpaces = {0x1680, 0x2000, 0x2001, 0x2006, 0x202F, 0x3000};

std::optional<StyleType> styleTypeOf(NodeType type) {
  switch (type) {
    case NodeType::Strong:
      return StyleType::Strong;
    case NodeType::Emphasis:
      return StyleType::Em;
    case NodeType::Underline:
      return StyleType::Underline;
    case NodeType::Strikethrough:
      return StyleType::Strikethrough;
    case NodeType::Link:
      return StyleType::Link;
    case NodeType::Spoiler:
      return StyleType::Spoiler;
    default:
      return std::nullopt;
  }
}

// Blocks that start a new line after a sibling.
bool isBlockNodeType(NodeType type) {
  switch (type) {
    case NodeType::Paragraph:
    case NodeType::Heading:
    case NodeType::Blockquote:
    case NodeType::Admonition:
    case NodeType::UnorderedList:
    case NodeType::OrderedList:
    case NodeType::ListItem:
    case NodeType::CodeBlock:
    case NodeType::ThematicBreak:
    case NodeType::Table:
    case NodeType::LatexMathDisplay:
      return true;
    default:
      return false;
  }
}

bool isListNode(const MarkdownASTNode &node) {
  return node.type == NodeType::UnorderedList || node.type == NodeType::OrderedList;
}

const std::string *attributeOf(const MarkdownASTNode &node, const char *name) {
  const auto it = node.attributes.find(name);
  return it == node.attributes.end() ? nullptr : &it->second;
}

bool isTrue(const MarkdownASTNode &node, const char *name) {
  const std::string *value = attributeOf(node, name);
  return value != nullptr && *value == "true";
}

std::optional<int> intAttribute(const MarkdownASTNode &node, const char *name) {
  const std::string *value = attributeOf(node, name);
  int parsed = 0;
  if (value == nullptr || std::from_chars(value->data(), value->data() + value->size(), parsed).ec != std::errc()) {
    return std::nullopt;
  }
  return parsed;
}

// Where a list item's first line ends, set when the walk appends that newline.
struct ItemLine {
  int64_t lineEnd = -1;
};

struct ActiveStyle {
  StyleType type;
  size_t startPosition;
  std::u16string url;
};

struct WalkState {
  std::u16string text;
  std::vector<FormattingRange> formattingRanges;
  std::vector<BlockRange> blockRanges;
  std::vector<ActiveStyle> activeStyles;
  // Blank source lines since the last block, written when the next block
  // starts, so trailing ones are dropped.
  size_t pendingBlankLines = 0;
  // Open list items whose first line has not ended yet.
  std::vector<ItemLine *> pendingItemLines;
  int quoteDepth = 0;
  bool afterQuote = false;
  int lastQuoteKind = kPlainQuote;
  bool wroteBlock = false;
  size_t lastCodeEnd = std::u16string::npos;
  size_t lastItemLineEnd = std::u16string::npos;
  size_t lastTableEnd = std::u16string::npos;
  bool tooDeep = false;
  bool images = false;
  WhitespaceStandIns standIns;
  size_t itemContinuationStart = std::u16string::npos;
};

void append(WalkState &state, std::u16string_view chunk) {
  // Scan the incoming chunk, not the accumulated text.
  const size_t newline = chunk.find(u'\n');
  if (newline != std::u16string_view::npos && !state.pendingItemLines.empty()) {
    const int64_t lineEnd = static_cast<int64_t>(state.text.size() + newline);
    for (ItemLine *item : state.pendingItemLines) {
      item->lineEnd = lineEnd;
    }
    state.pendingItemLines.clear();
  }
  if (state.standIns.guard == 0 || chunk.find(state.standIns.guard) == std::u16string_view::npos) {
    state.text.append(chunk);
    return;
  }
  std::remove_copy(chunk.begin(), chunk.end(), std::back_inserter(state.text), state.standIns.guard);
}

void indentItemContinuation(WalkState &state, std::u16string_view chunk) {
  const size_t lineStart = state.text.size();
  if (state.itemContinuationStart != lineStart || chunk.empty()) {
    return;
  }
  const size_t missing = kItemContinuationIndent - itemContinuationIndentOf(chunk, state.standIns);
  state.text.append(missing, u' ');
  for (ActiveStyle &style : state.activeStyles) {
    if (style.startPosition == lineStart) {
      style.startPosition += missing;
    }
  }
}

void appendInline(WalkState &state, std::u16string_view chunk) {
  indentItemContinuation(state, chunk);
  append(state, chunk);
}

size_t blankLineCount(const MarkdownASTNode &node) {
  const std::optional<int> count = intAttribute(node, "count");
  return count.has_value() ? static_cast<size_t>(std::max(0, *count)) : 1;
}

bool endsOnItemLine(const WalkState &state) {
  const size_t end = state.text.size();
  return state.lastCodeEnd != end && (!state.pendingItemLines.empty() || state.lastItemLineEnd == end);
}

bool isQuoteNode(const MarkdownASTNode &node) {
  return node.type == NodeType::Blockquote || node.type == NodeType::Admonition;
}

int quoteKindOf(const MarkdownASTNode &node) {
  const std::string *type = node.type == NodeType::Admonition ? attributeOf(node, "admonitionType") : nullptr;
  if (type == nullptr) {
    return kPlainQuote;
  }
  const auto word = std::find(kAdmonitionWords.begin(), kAdmonitionWords.end(), Markdown::toUtf16(*type));
  return word == kAdmonitionWords.end() ? kPlainQuote : static_cast<int>(word - kAdmonitionWords.begin());
}

const MarkdownASTNode *firstBlockIn(const MarkdownASTNode &node) {
  const auto first = std::find_if(node.children.begin(), node.children.end(),
                                  [](const auto &child) { return child->type != NodeType::BlankLine; });
  return first == node.children.end() ? nullptr : first->get();
}

bool keepsFirstLine(const MarkdownASTNode &quote) {
  const MarkdownASTNode *current = &quote;
  while (current != nullptr && isQuoteNode(*current)) {
    current = firstBlockIn(*current);
  }
  return current == nullptr || (current->type != NodeType::Heading && !isListNode(*current) &&
                                current->type != NodeType::CodeBlock && current->type != NodeType::Table);
}

// Whether the first block in `node`, through quotes and lists, is a `type`.
bool startsWithBlock(const MarkdownASTNode &node, NodeType type) {
  const MarkdownASTNode *current = &node;
  while (current->type != type) {
    if (!isQuoteNode(*current) && !isListNode(*current) && current->type != NodeType::ListItem) {
      return false;
    }
    current = firstBlockIn(*current);
    if (current == nullptr) {
      return false;
    }
  }
  return true;
}

void addLineBlocks(WalkState &state, size_t from, const BlockRange &block) {
  for (size_t lineStart = from;;) {
    const size_t newline = state.text.find(u'\n', lineStart);
    BlockRange line = block;
    line.start = static_cast<uint32_t>(lineStart);
    line.end = static_cast<uint32_t>(newline == std::u16string::npos ? state.text.size() : newline);
    state.blockRanges.push_back(line);
    if (newline == std::u16string::npos) {
      return;
    }
    lineStart = newline + 1;
  }
}

void appendAltText(const MarkdownASTNode &node, std::string &alt, WalkState &state, int depth) {
  if (depth > kMaxWalkDepth) {
    state.tooDeep = true;
  }
  if (state.tooDeep) {
    return;
  }
  for (const auto &child : node.children) {
    if (child->type == NodeType::Text) {
      alt += child->content;
    } else if (child->type == NodeType::LineBreak || child->type == NodeType::SoftBreak) {
      alt.push_back(' ');
    }
    appendAltText(*child, alt, state, depth + 1);
  }
}

void walkNode(const MarkdownASTNode &node, WalkState &state, int listDepth, bool orderedContainer, int depth);

bool startsWithItemContinuationIndent(const MarkdownASTNode &paragraph, const WalkState &state, int depth) {
  WalkState walked;
  walked.images = state.images;
  walked.standIns = state.standIns;
  walkNode(paragraph, walked, 0, false, depth);
  return itemContinuationIndentOf(walked.text, state.standIns) == kItemContinuationIndent;
}

char16_t alignmentOf(const MarkdownASTNode &cell) {
  const std::string *align = attributeOf(cell, "align");
  if (align == nullptr) {
    return u'-';
  }
  if (*align == "left") {
    return u'l';
  }
  if (*align == "center") {
    return u'c';
  }
  return *align == "right" ? u'r' : u'-';
}

// What md4c drops around a cell, and what stands in for it.
bool isCellEdgeBlank(char16_t c, const WalkState &state) {
  return c == u' ' || c == u'\t' || c == u'\v' || c == u'\f' || c == state.standIns.tab || c == state.standIns.space;
}

// md4c keeps the whitespace at a cell's edge when a span holds it, and the next
// parse would drop it, so it goes now. `firstRange` is the cell's first range.
void trimCell(WalkState &state, size_t cellStart, size_t firstRange) {
  std::u16string &text = state.text;
  while (text.size() > cellStart && isCellEdgeBlank(text.back(), state)) {
    text.pop_back();
  }
  size_t leading = 0;
  while (cellStart + leading < text.size() && isCellEdgeBlank(text[cellStart + leading], state)) {
    leading++;
  }
  text.erase(cellStart, leading);
  const auto moved = [&](uint32_t position) {
    const size_t shifted = position >= cellStart + leading ? position - leading : cellStart;
    return static_cast<uint32_t>(std::min(shifted, text.size()));
  };
  for (size_t i = firstRange; i < state.formattingRanges.size(); i++) {
    FormattingRange &range = state.formattingRanges[i];
    range.start = moved(range.start);
    range.end = moved(range.end);
  }
}

// One line per row, its cells divided by the separator. A cell is one line of
// text, so a line ending or separator inside it becomes a space.
void walkTable(const MarkdownASTNode &table, WalkState &state, int depth) {
  std::u16string alignments;
  bool firstRow = true;
  for (const auto &section : table.children) {
    for (const auto &row : section->children) {
      if (row->type != NodeType::TableRow) {
        continue;
      }
      if (!firstRow) {
        append(state, u"\n");
      }
      const size_t rowStart = state.text.size();
      for (size_t column = 0; column < row->children.size(); column++) {
        const MarkdownASTNode &cell = *row->children[column];
        if (column > 0) {
          state.text.push_back(kTableCellSeparator);
        }
        if (firstRow) {
          alignments.push_back(alignmentOf(cell));
        }
        const size_t cellStart = state.text.size();
        const size_t firstRange = state.formattingRanges.size();
        for (const auto &child : cell.children) {
          walkNode(*child, state, 0, false, depth + 3);
          if (state.tooDeep) {
            return;
          }
        }
        for (size_t i = cellStart; i < state.text.size(); i++) {
          if (state.text[i] == u'\n' || state.text[i] == kTableCellSeparator || state.text[i] == u'\u2028' ||
              state.text[i] == u'\u2029') {
            state.text[i] = u' ';
          }
        }
        trimCell(state, cellStart, firstRange);
      }
      BlockRange block;
      block.type = BlockType::TableRow;
      block.start = static_cast<uint32_t>(rowStart);
      block.end = static_cast<uint32_t>(state.text.size());
      block.alignments = alignments;
      state.blockRanges.push_back(std::move(block));
      firstRow = false;
    }
  }
  state.lastTableEnd = state.text.size();
  state.wroteBlock = true;
}

void walkNode(const MarkdownASTNode &node, WalkState &state, int listDepth, bool orderedContainer, int depth) {
  if (depth > kMaxWalkDepth) {
    state.tooDeep = true;
  }
  if (state.tooDeep) {
    return;
  }
  if (state.images && node.type == NodeType::Image) {
    appendInline(state, std::u16string_view(&kImagePlaceholder, 1));
    FormattingRange image;
    image.type = StyleType::Image;
    image.end = static_cast<uint32_t>(state.text.size());
    image.start = image.end - 1;
    if (const std::string *url = attributeOf(node, "url")) {
      image.url = Markdown::toUtf16(*url);
    }
    std::string alt;
    appendAltText(node, alt, state, depth + 1);
    image.alt = Markdown::toUtf16(alt);
    state.formattingRanges.push_back(std::move(image));
    return;
  }
  const std::optional<StyleType> styleType = styleTypeOf(node.type);

  if (styleType.has_value()) {
    ActiveStyle style{*styleType, state.text.size(), {}};
    if (*styleType == StyleType::Link) {
      if (const std::string *url = attributeOf(node, "url")) {
        style.url = Markdown::toUtf16(*url);
      }
    }
    state.activeStyles.push_back(std::move(style));
  }

  // Depth comes from AST nesting, never from counting leading spaces.
  const bool isListContainer = isListNode(node);
  const int childListDepth = isListContainer ? listDepth + 1 : listDepth;
  const bool childOrdered = isListContainer ? node.type == NodeType::OrderedList : orderedContainer;

  const bool isItem = node.type == NodeType::ListItem;
  const bool isTaskItem = isItem && isTrue(node, "isTask");
  const size_t itemStart = state.text.size();
  ItemLine itemLine;
  if (isItem) {
    state.pendingItemLines.push_back(&itemLine);
  }

  const int blockLevel = intAttribute(node, "level").value_or(0);
  // An out-of-range heading level falls back to a paragraph.
  const bool isHeadingBlock = node.type == NodeType::Heading && blockLevel >= 1 && blockLevel <= 6;
  const bool isCode = node.type == NodeType::CodeBlock;
  const size_t blockStartPosition = state.text.size();

  const bool isQuote = isQuoteNode(node);
  const size_t firstBlock = state.blockRanges.size();
  if (isQuote) {
    state.quoteDepth++;
  } else if (state.quoteDepth == 0 && isBlockNodeType(node.type)) {
    state.afterQuote = false;
  }

  if (node.type == NodeType::Table) {
    walkTable(node, state, depth);
    return;
  }

  if (node.type == NodeType::Text) {
    appendInline(state, Markdown::toUtf16(node.content));
  } else if (node.type == NodeType::LineBreak || node.type == NodeType::SoftBreak) {
    const bool endsItemLine = state.quoteDepth == 0 && !state.pendingItemLines.empty();
    append(state, u"\n");
    if (endsItemLine) {
      state.itemContinuationStart = state.text.size();
    }
  }

  // A code block's text ends in a newline; the walk writes block boundaries
  // itself, so drop it.
  const auto &children = node.children;
  const bool dropClosingNewline = node.type == NodeType::CodeBlock && !children.empty() &&
                                  children.back()->type == NodeType::Text && !children.back()->content.empty() &&
                                  children.back()->content.back() == '\n';
  bool wroteChild = false;
  for (size_t index = 0; index < children.size(); index++) {
    const MarkdownASTNode &child = *children[index];
    if (child.type == NodeType::BlankLine) {
      // An empty item reports its own line as its first blank line, unless a
      // task mark fills it.
      const size_t ownLine = isItem && !isTaskItem && index == 0 ? 1 : 0;
      const size_t count = blankLineCount(child);
      state.pendingBlankLines += count > ownLine ? count - ownLine : 0;
      continue;
    }
    // md4c emits no separators: a block after a sibling starts a new line,
    // after one empty line per blank source line. An empty item's sublist also
    // starts below the item's line.
    const bool startsLine = index > 0 || (isItem && isListNode(child));
    if (startsLine && isBlockNodeType(child.type)) {
      // An empty line above a nested item would de-nest it, so drop it.
      const bool startsNestedItem =
          (child.type == NodeType::ListItem && childListDepth > 1) || (isItem && isListNode(child));
      if (startsNestedItem) {
        state.pendingBlankLines = 0;
      }
      // The serializer writes one blank line more between a table and the text
      // next to it. Two tables with nothing between them stay two.
      const bool afterTable = state.lastTableEnd == state.text.size();
      const bool beforeTable = startsWithBlock(child, NodeType::Table);
      if (afterTable != beforeTable && state.pendingBlankLines > 0) {
        state.pendingBlankLines--;
      }
      if (afterTable && beforeTable && state.pendingBlankLines == 0) {
        state.pendingBlankLines = 1;
      }
      if (state.lastCodeEnd == state.text.size() && state.pendingBlankLines == 0 &&
          startsWithBlock(child, NodeType::CodeBlock)) {
        state.pendingBlankLines = 1;
      }
      if (isQuote && !wroteChild) {
        append(state, std::u16string(state.pendingBlankLines, u'\n'));
      } else if (childListDepth > 0 || !state.text.empty() || state.wroteBlock) {
        if (child.type == NodeType::Paragraph && state.quoteDepth == 0 && state.pendingBlankLines > 0 &&
            (state.afterQuote ||
             (endsOnItemLine(state) && !startsWithItemContinuationIndent(child, state, depth + 1)))) {
          state.pendingBlankLines--;
        } else if (isQuoteNode(child) && state.quoteDepth == 0 && state.afterQuote && state.pendingBlankLines > 0 &&
                   quoteKindOf(child) != state.lastQuoteKind && keepsFirstLine(child)) {
          state.pendingBlankLines--;
        }
        append(state, std::u16string(1 + state.pendingBlankLines, u'\n'));
      }
      state.pendingBlankLines = 0;
    }
    if (dropClosingNewline && index + 1 == children.size()) {
      MarkdownASTNode trimmed(NodeType::Text);
      trimmed.content.assign(child.content, 0, child.content.size() - 1);
      walkNode(trimmed, state, childListDepth, childOrdered, depth + 1);
    } else {
      walkNode(child, state, childListDepth, childOrdered, depth + 1);
    }
    if (state.tooDeep) {
      return;
    }
    wroteChild = true;
  }

  if (isQuote) {
    const size_t blankLines = state.pendingBlankLines;
    append(state, std::u16string(wroteChild ? blankLines : std::max<size_t>(blankLines, 1) - 1, u'\n'));
    state.pendingBlankLines = 0;
    state.wroteBlock = true;
    if (--state.quoteDepth == 0) {
      const size_t lastNewline = state.text.rfind(u'\n');
      const size_t lastLine = lastNewline == std::u16string::npos || lastNewline < blockStartPosition
                                  ? blockStartPosition
                                  : lastNewline + 1;
      bool lastLineTaken = !state.pendingItemLines.empty();
      for (size_t i = firstBlock; i < state.blockRanges.size() && !lastLineTaken; i++) {
        const BlockRange &block = state.blockRanges[i];
        lastLineTaken = block.start == lastLine || (block.start < lastLine && block.end > lastLine);
      }
      const int kind = quoteKindOf(node);
      BlockRange quote;
      quote.type = kind == kPlainQuote ? BlockType::Blockquote : BlockType::Admonition;
      quote.level = static_cast<uint8_t>(std::max(kind, 0));
      addLineBlocks(state, blockStartPosition, quote);
      state.afterQuote = !lastLineTaken;
      state.lastQuoteKind = kind;
    }
  }

  if (isCode) {
    BlockRange code;
    code.type = BlockType::CodeBlock;
    if (const std::string *language = attributeOf(node, "language");
        language != nullptr && language->size() <= kMaxLanguageBytes) {
      code.language = Markdown::toUtf16(*language);
    }
    addLineBlocks(state, blockStartPosition, code);
    state.lastCodeEnd = state.text.size();
    state.wroteBlock = true;
  }

  // An item's range is its first line; sublists are on later lines. An empty
  // item keeps a zero-length range.
  if (isItem) {
    int64_t lineEnd = itemLine.lineEnd;
    if (lineEnd < 0) {
      // No newline yet, so this item is the last pending one.
      state.pendingItemLines.pop_back();
      lineEnd = static_cast<int64_t>(state.text.size());
    }
    // The enclosing list has already incremented listDepth.
    const int itemDepth = std::clamp(listDepth - 1, 0, static_cast<int>(kMaxListDepth));
    BlockRange item;
    if (isTaskItem) {
      item.type = BlockType::TaskListItem;
      item.checked = isTrue(node, "taskChecked");
    } else {
      item.type = orderedContainer ? BlockType::OrderedListItem : BlockType::UnorderedListItem;
    }
    item.start = static_cast<uint32_t>(itemStart);
    item.end = static_cast<uint32_t>(lineEnd);
    item.level = static_cast<uint8_t>(itemDepth);
    state.blockRanges.push_back(item);
    state.wroteBlock = true;
    if (static_cast<size_t>(lineEnd) == state.text.size()) {
      state.lastItemLineEnd = state.text.size();
    }
  }

  if (styleType.has_value()) {
    ActiveStyle style = std::move(state.activeStyles.back());
    state.activeStyles.pop_back();
    const size_t end = state.text.size();
    if (end > style.startPosition) {
      FormattingRange range;
      range.type = style.type;
      range.start = static_cast<uint32_t>(style.startPosition);
      range.end = static_cast<uint32_t>(end);
      range.url = std::move(style.url);
      state.formattingRanges.push_back(std::move(range));
    }
  }

  // Paragraph is the implicit default; list items were emitted above.
  if (isHeadingBlock) {
    const size_t end = state.text.size();
    if (end > blockStartPosition) {
      BlockRange heading;
      heading.type = static_cast<BlockType>(static_cast<int>(BlockType::H1) + blockLevel - 1);
      heading.start = static_cast<uint32_t>(blockStartPosition);
      heading.end = static_cast<uint32_t>(end);
      heading.level = static_cast<uint8_t>(blockLevel);
      state.blockRanges.push_back(heading);
    }
  }
}

bool isBlank(char16_t c) {
  return c == u' ' || c == u'\t';
}

bool isDigit(char16_t c) {
  return c >= u'0' && c <= u'9';
}

void swapForStandIns(std::u16string &text, size_t from, size_t to, WhitespaceStandIns standIns) {
  for (size_t i = from; i < to; i++) {
    text[i] = text[i] == u'\t' ? standIns.tab : standIns.space;
  }
}

bool isHexDigit(char16_t c) {
  return isDigit(c) || (c >= u'a' && c <= u'f') || (c >= u'A' && c <= u'F');
}

// The code point of a numeric reference ("&#57344;", "&#xE000;") at `at`.
std::optional<uint32_t> numericReferenceAt(std::u16string_view text, size_t at) {
  size_t i = at + 1;
  if (i >= text.size() || text[i] != u'#') {
    return std::nullopt;
  }
  i++;
  const bool hex = i < text.size() && (text[i] == u'x' || text[i] == u'X');
  if (hex) {
    i++;
  }
  const size_t digitsStart = i;
  const size_t maxDigits = hex ? 6 : 7;
  uint32_t value = 0;
  while (i < text.size() && i - digitsStart < maxDigits && (hex ? isHexDigit(text[i]) : isDigit(text[i]))) {
    const char16_t c = text[i];
    const uint32_t digit = isDigit(c) ? c - u'0' : (c | 0x20) - u'a' + 10;
    value = value * (hex ? 16 : 10) + digit;
    i++;
  }
  if (i == digitsStart || i >= text.size() || text[i] != u';') {
    return std::nullopt;
  }
  return value;
}

// The end of a list or heading marker at `at`, with the one blank after it,
// or npos.
size_t markerEnd(const std::u16string &text, size_t at, size_t lineEnd) {
  size_t end = at;
  const char16_t c = text[at];
  if (c == u'-' || c == u'+' || c == u'*') {
    end = at + 1;
  } else if (isDigit(c)) {
    while (end < lineEnd && end - at < 9 && isDigit(text[end])) {
      end++;
    }
    if (end >= lineEnd || (text[end] != u'.' && text[end] != u')')) {
      return std::u16string::npos;
    }
    end++;
  } else if (c == u'#') {
    while (end < lineEnd && end - at < 6 && text[end] == u'#') {
      end++;
    }
  } else {
    return std::u16string::npos;
  }
  if (end == lineEnd) {
    return end;
  }
  return isBlank(text[end]) ? end + 1 : std::u16string::npos;
}

size_t taskMarkEnd(const std::u16string &text, size_t at, size_t lineEnd) {
  if (lineEnd - at < 3 || text[at] != u'[' || text[at + 2] != u']' ||
      (text[at + 1] != u' ' && text[at + 1] != u'x' && text[at + 1] != u'X')) {
    return at;
  }
  if (at + 3 == lineEnd) {
    return lineEnd;
  }
  return isBlank(text[at + 3]) ? at + 4 : at;
}

struct OpenFence {
  char16_t marker = 0;
  size_t length = 0;
  size_t quoteDepth = 0;
  size_t itemIndent = 0;
  size_t strippedIndent = 0;
};

size_t fenceRunLength(const std::u16string &text, size_t at, size_t lineEnd) {
  if (at >= lineEnd || (text[at] != u'`' && text[at] != u'~')) {
    return 0;
  }
  size_t end = at;
  while (end < lineEnd && text[end] == text[at]) {
    end++;
  }
  return end - at >= 3 ? end - at : 0;
}

bool isIndentOfUpToThreeSpaces(const std::u16string &text, size_t from, size_t to) {
  return to - from <= 3 && std::u16string_view(text).substr(from, to - from).find(u'\t') == std::u16string_view::npos;
}

size_t openingFenceLength(const std::u16string &text, size_t contentStart, size_t textStart, size_t lineEnd) {
  const size_t length = fenceRunLength(text, textStart, lineEnd);
  if (length == 0 || !isIndentOfUpToThreeSpaces(text, contentStart, textStart)) {
    return 0;
  }
  const std::u16string_view info = std::u16string_view(text).substr(textStart + length, lineEnd - textStart - length);
  const bool backtickInInfo = text[textStart] == u'`' && info.find(u'`') != std::u16string_view::npos;
  return backtickInInfo ? 0 : length;
}

bool skipQuoteMarker(const std::u16string &text, size_t &i, size_t lineEnd) {
  while (i < lineEnd && isBlank(text[i])) {
    i++;
  }
  if (i >= lineEnd || text[i] != u'>') {
    return false;
  }
  i++;
  if (i < lineEnd && isBlank(text[i])) {
    i++;
  }
  return true;
}

// A line's content behind its quote marks and its list or heading marker.
struct LineStructure {
  size_t lineStart = 0;
  size_t quoteDepth = 0;
  size_t quoteEnd = 0;
  size_t indentEnd = 0;
  size_t itemStart = 0;
  size_t contentStart = 0;
  size_t textStart = 0;
  char16_t marker = 0;
  bool task = false;

  size_t indent() const {
    return textStart - contentStart;
  }
  bool isListItem() const {
    return marker != 0 && marker != u'#';
  }
};

LineStructure lineStructureOf(const std::u16string &text, size_t lineStart, size_t lineEnd) {
  LineStructure line;
  line.lineStart = lineStart;
  line.quoteEnd = lineStart;
  for (size_t i = lineStart; skipQuoteMarker(text, i, lineEnd);) {
    line.quoteEnd = i;
    line.quoteDepth++;
  }
  line.contentStart = line.quoteEnd;
  size_t at = line.quoteEnd;
  while (at < lineEnd && isBlank(text[at])) {
    at++;
  }
  line.indentEnd = at;
  if (at < lineEnd) {
    const size_t end = markerEnd(text, at, lineEnd);
    if (end != std::u16string::npos) {
      line.contentStart = end;
      line.marker = text[at];
    }
  }
  line.itemStart = line.contentStart;
  if (line.isListItem()) {
    const size_t taskEnd = taskMarkEnd(text, line.contentStart, lineEnd);
    line.task = taskEnd != line.contentStart;
    line.contentStart = taskEnd;
  }
  line.textStart = line.contentStart;
  while (line.textStart < lineEnd && isBlank(text[line.textStart])) {
    line.textStart++;
  }
  return line;
}

// A thematic break or the underline of a setext heading.
bool isRuleLine(const std::u16string &text, size_t from, size_t lineEnd) {
  const char16_t c = from < lineEnd ? text[from] : 0;
  return (c == u'-' || c == u'=' || c == u'*' || c == u'_') &&
         std::all_of(text.begin() + static_cast<std::ptrdiff_t>(from),
                     text.begin() + static_cast<std::ptrdiff_t>(lineEnd),
                     [c](char16_t other) { return other == c || isBlank(other) || other == u'\r'; });
}

// The cells of the row under a table's header; 0 when the line is no such row.
size_t delimiterCellCount(const std::u16string &text, size_t from, size_t lineEnd) {
  size_t i = from;
  const auto skip = [&](char16_t c) {
    const bool found = i < lineEnd && text[i] == c;
    i += found ? 1 : 0;
    return found;
  };
  const auto skipBlanks = [&] {
    while (i < lineEnd && (isBlank(text[i]) || text[i] == u'\v' || text[i] == u'\f' || text[i] == u'\r')) {
      i++;
    }
  };
  bool anyPipe = skip(u'|');
  if (anyPipe) {
    skipBlanks();
  }
  for (size_t cells = 1;; cells++) {
    skip(u':');
    if (!skip(u'-')) {
      return 0;
    }
    while (skip(u'-')) {}
    skip(u':');
    skipBlanks();
    const bool pipe = skip(u'|');
    if (pipe) {
      skipBlanks();
    }
    anyPipe = anyPipe || pipe;
    if (i == lineEnd) {
      return anyPipe ? cells : 0;
    }
    if (!pipe) {
      return 0;
    }
  }
}

Markdown::Md4cFlags parserFlags() {
  // Bare URLs stay plain text (hosts autolink them); blank lines come back as
  // BlankLine nodes.
  Markdown::Md4cFlags flags;
  flags.underline = true;
  flags.latexMath = false;
  flags.superscript = false;
  flags.subscript = false;
  flags.highlight = false;
  flags.hardSoftBreaks = false;
  flags.preserveBlankLines = true;
  flags.admonitions = true;
  flags.permissiveAutolinks = false;
  return flags;
}

void appendText(const MarkdownASTNode &node, std::string &text) {
  text += node.content;
  for (const auto &child : node.children) {
    appendText(*child, text);
  }
}

const MarkdownASTNode *findNode(const MarkdownASTNode &node, NodeType type) {
  if (node.type == type) {
    return &node;
  }
  for (const auto &child : node.children) {
    if (const MarkdownASTNode *found = findNode(*child, type)) {
      return found;
    }
  }
  return nullptr;
}

// How many cells md4c reads in a header, where a pipe can also belong to a
// spoiler, code or a link: the header is parsed on its own with `endMark`, a
// character it doesn't hold, behind it.
size_t headerCellCount(std::u16string_view header, char16_t endMark) {
  const size_t pipes = static_cast<size_t>(std::count(header.begin(), header.end(), u'|'));
  std::u16string table = u"|";
  table.append(header.empty() || header.front() != u'|' ? header : header.substr(1));
  table += u' ';
  table += endMark;
  table += u"\n|";
  for (size_t column = 0; column <= pipes + 1; column++) {
    table += u"-|";
  }
  const std::shared_ptr<MarkdownASTNode> ast = Markdown::MD4CParser().parse(Markdown::toUtf8(table), parserFlags());
  const MarkdownASTNode *row = ast ? findNode(*ast, NodeType::TableRow) : nullptr;
  const std::string mark = Markdown::toUtf8(std::u16string(1, endMark));
  for (size_t cell = 0; row != nullptr && cell < row->children.size(); cell++) {
    std::string text;
    appendText(*row->children[cell], text);
    const size_t at = text.find(mark);
    if (at != std::string::npos) {
      return text.find_first_not_of(" \t\v\f\r") == at ? cell : cell + 1;
    }
  }
  return 0;
}

// Walks a line from its quote marks to `end`, or until it is `columns` wide,
// with tab stops every four.
struct Indent {
  size_t end = 0;
  size_t columns = 0;
};

Indent indentUpTo(const std::u16string &text, const LineStructure &line, size_t end,
                  size_t columns = std::u16string::npos) {
  size_t quoteColumn = 0;
  size_t column = 0;
  size_t i = line.lineStart;
  for (; i < end && (i < line.quoteEnd || column - quoteColumn < columns); i++) {
    column = text[i] == u'\t' ? (column / 4 + 1) * 4 : column + 1;
    if (i + 1 == line.quoteEnd) {
      quoteColumn = column;
    }
  }
  return {i, column - quoteColumn};
}

constexpr size_t kCodeIndent = 4;

// The list items a line can be in, by the column their content starts at. A
// protected line has no indent left for md4c, so it closes them there.
struct OpenItems {
  std::vector<size_t> indents;
  size_t closedForParser = 0;
  size_t quoteDepth = 0;

  size_t indent() const {
    return indents.empty() ? 0 : indents.back();
  }
  size_t parserIndent() const {
    return closedForParser < indents.size() ? indents.back() : 0;
  }
  void leave(size_t column) {
    while (indents.size() > 0 && indents.back() > column) {
      indents.pop_back();
    }
    closedForParser = std::min(closedForParser, indents.size());
  }
};

struct OpenTable {
  bool open = false;
  size_t quoteDepth = 0;
  size_t itemIndent = 0;

  bool holds(const std::u16string &text, const LineStructure &line, size_t lineEnd) const {
    return line.textStart < lineEnd && line.quoteDepth == quoteDepth && !line.isListItem() &&
           indentUpTo(text, line, line.textStart).columns >= itemIndent && !isRuleLine(text, line.textStart, lineEnd);
  }
};

// Text to drop before parsing, or the place of a guard when empty.
struct Edit {
  size_t from = 0;
  size_t to = 0;
};

bool continuesFence(std::u16string &text, size_t lineStart, size_t lineEnd, OpenFence &fence,
                    WhitespaceStandIns standIns) {
  size_t i = lineStart;
  for (size_t depth = 0; depth < fence.quoteDepth; depth++) {
    if (!skipQuoteMarker(text, i, lineEnd)) {
      fence = OpenFence();
      return false;
    }
  }
  size_t textStart = i;
  while (textStart < lineEnd && isBlank(text[textStart])) {
    textStart++;
  }
  const bool blank = textStart == lineEnd;
  if (!blank && textStart - i < fence.itemIndent) {
    fence = OpenFence();
    return false;
  }
  const size_t run = !blank && text[textStart] == fence.marker ? fenceRunLength(text, textStart, lineEnd) : 0;
  size_t rest = textStart + run;
  while (rest < lineEnd && isBlank(text[rest])) {
    rest++;
  }
  if (run >= fence.length && rest == lineEnd && isIndentOfUpToThreeSpaces(text, i + fence.itemIndent, textStart)) {
    fence = OpenFence();
    return true;
  }
  size_t codeStart = i;
  while (codeStart < textStart && codeStart - i < fence.strippedIndent && text[codeStart] == u' ') {
    codeStart++;
  }
  if (!blank || codeStart - i == fence.strippedIndent) {
    swapForStandIns(text, codeStart, textStart, standIns);
  }
  return true;
}

} // namespace

size_t itemContinuationIndentOf(std::u16string_view line, WhitespaceStandIns standIns) {
  size_t indent = 0;
  while (indent < kItemContinuationIndent && indent < line.size()) {
    const char16_t c = line[indent];
    if (c == u'\t' || c == standIns.tab) {
      return kItemContinuationIndent;
    }
    if (c != u' ' && c != standIns.space) {
      break;
    }
    indent++;
  }
  return indent;
}

bool parseResultFromAst(const MarkdownASTNode &ast, ParseResult &result, const ParseOptions &options,
                        WhitespaceStandIns standIns) {
  WalkState state;
  state.standIns = standIns;
  state.images = options.images;
  walkNode(ast, state, 0, false, 0);
  if (state.tooDeep) {
    return false;
  }
  result.plainText = std::move(state.text);
  result.formattingRanges = normalizeFormattingRanges(std::move(state.formattingRanges));
  result.blockRanges = normalizeBlockRanges(result.plainText, state.blockRanges);
  return true;
}

// Swaps the whitespace that is text for stand-ins: all leading whitespace on a
// line without a marker, or what follows the last marker's (or task mark's) one
// separator.
// Whitespace-only lines, code fences and the lines between them are left alone.
// So are a table's lines: a stand-in would be read as a cell. GFM takes no
// table whose header and delimiter row differ in cells, but md4c does, so a
// guard goes before that delimiter row.
std::u16string protectLeadingWhitespace(std::u16string_view markdown, WhitespaceStandIns standIns) {
  std::u16string text(markdown);
  std::vector<Edit> edits;
  OpenFence fence;
  OpenItems items;
  OpenTable table;
  bool inParagraph = false;
  for (size_t lineStart = 0; lineStart <= text.size();) {
    size_t lineEnd = text.find(u'\n', lineStart);
    if (lineEnd == std::u16string::npos) {
      lineEnd = text.size();
    }
    const size_t next = lineEnd + 1;
    if (lineEnd > lineStart && text[lineEnd - 1] == u'\r') {
      lineEnd--;
    }
    // Lines holding another "\r", U+2028 or U+2029 are left as they are.
    bool matchable = true;
    for (size_t i = lineStart; i < lineEnd && matchable; i++) {
      matchable = text[i] != u'\r' && text[i] != u'\u2028' && text[i] != u'\u2029';
    }
    if (matchable && fence.length > 0 && continuesFence(text, lineStart, lineEnd, fence, standIns)) {
      inParagraph = false;
      lineStart = next;
      continue;
    }
    const LineStructure line = lineStructureOf(text, lineStart, lineEnd);
    const bool blank = line.textStart == lineEnd;
    const size_t fenceLength =
        line.marker == u'#' || line.task ? 0 : openingFenceLength(text, line.contentStart, line.textStart, lineEnd);
    const bool isText = !blank && fenceLength == 0 && line.marker != u'#' && !isRuleLine(text, line.textStart, lineEnd);
    const size_t column = indentUpTo(text, line, line.indentEnd).columns;
    const bool continuesParagraph = inParagraph && isText && line.marker == 0;
    const bool hasContent = !blank || line.marker != 0;
    if (!hasContent ? line.quoteDepth < items.quoteDepth : line.quoteDepth != items.quoteDepth && !continuesParagraph) {
      items = OpenItems();
      items.quoteDepth = line.quoteDepth;
    }
    const size_t openBefore = items.indents.size();
    if (hasContent && !continuesParagraph) {
      items.leave(column);
    }
    // An empty item, or a number other than 1, can't end a paragraph.
    const bool isParagraphText =
        inParagraph && items.indents.size() == openBefore &&
        (blank || (isDigit(line.marker) && (line.marker != u'1' || isDigit(text[line.indentEnd + 1]))));
    const bool startsItem = line.isListItem() && !isParagraphText && column < items.parserIndent() + kCodeIndent;
    const auto dropCodeIndent = [&] {
      const size_t kept = items.parserIndent();
      if (column >= kept + kCodeIndent && column < items.indent() + kCodeIndent) {
        edits.push_back({indentUpTo(text, line, line.textStart, kept).end, line.textStart});
      }
    };
    table.open = table.open && table.holds(text, line, lineEnd);
    if (table.open) {
      dropCodeIndent();
    }
    if (!table.open && isText && next <= text.size() && (!inParagraph || line.marker != 0)) {
      size_t nextEnd = text.find(u'\n', next);
      if (nextEnd == std::u16string::npos) {
        nextEnd = text.size();
      }
      const LineStructure below = lineStructureOf(text, next, nextEnd);
      const size_t columns = below.marker == 0 ? delimiterCellCount(text, below.textStart, nextEnd) : 0;
      if (columns > 0) {
        table.quoteDepth = line.quoteDepth;
        table.itemIndent = line.isListItem() ? indentUpTo(text, line, line.textStart).columns : items.parserIndent();
        table.open = !line.task && (line.isListItem() ? line.indent() : column - items.indent()) < kCodeIndent &&
                     (standIns.guard == 0 ||
                      headerCellCount(std::u16string_view(text).substr(line.textStart, lineEnd - line.textStart),
                                      standIns.guard) == columns) &&
                     table.holds(text, below, nextEnd);
        if (table.open && !line.isListItem()) {
          dropCodeIndent();
        } else if (!table.open && standIns.guard != 0) {
          edits.push_back({below.textStart, below.textStart});
        }
      }
    }
    if (startsItem) {
      items.indents.push_back(
          indentUpTo(text, line, table.open || fenceLength > 0 ? line.textStart : line.itemStart).columns);
    } else if (isText && line.marker == 0 && !table.open && !continuesParagraph) {
      items.closedForParser = items.indents.size();
    }
    inParagraph = isText && !table.open;
    if (matchable && !table.open) {
      if (fenceLength > 0) {
        fence.marker = text[line.textStart];
        fence.length = fenceLength;
        fence.quoteDepth = line.quoteDepth;
        fence.itemIndent = line.marker == 0 ? 0 : line.textStart - line.quoteEnd;
        fence.strippedIndent = line.textStart - line.quoteEnd;
      } else if (!blank) {
        // Nothing but whitespace after the structure: a blank line stays blank.
        swapForStandIns(text, line.contentStart, line.textStart, standIns);
      }
    }
    lineStart = next;
  }
  if (edits.empty()) {
    return text;
  }
  std::u16string edited;
  edited.reserve(text.size() + edits.size());
  size_t written = 0;
  for (const Edit &edit : edits) {
    edited.append(text, written, edit.from - written);
    if (edit.from == edit.to) {
      edited.push_back(standIns.guard);
    }
    written = edit.to;
  }
  return edited.append(text, written);
}

void restoreLeadingWhitespace(std::u16string &text, WhitespaceStandIns standIns) {
  for (char16_t &c : text) {
    if (c == standIns.tab) {
      c = u'\t';
    } else if (c == standIns.space) {
      c = u' ';
    }
  }
}

std::optional<WhitespaceStandIns> chooseWhitespaceStandIns(std::u16string_view markdown) {
  std::bitset<kStandInSpaces.size()> taken;
  for (size_t i = 0; i < markdown.size(); i++) {
    uint32_t c = markdown[i];
    if (c == u'&') {
      c = numericReferenceAt(markdown, i).value_or(c);
    }
    const auto space = std::find(kStandInSpaces.begin(), kStandInSpaces.end(), c);
    if (space != kStandInSpaces.end()) {
      taken.set(static_cast<size_t>(space - kStandInSpaces.begin()));
    }
  }
  WhitespaceStandIns standIns;
  standIns.guard = 0;
  char16_t *const slots[] = {&standIns.tab, &standIns.space, &standIns.guard};
  size_t found = 0;
  for (size_t i = 0; i < taken.size() && found < std::size(slots); i++) {
    if (!taken.test(i)) {
      *slots[found++] = kStandInSpaces[i];
    }
  }
  if (found < 2) {
    return std::nullopt;
  }
  return standIns;
}

ParseResult parse(std::u16string_view markdown, const ParseOptions &options) {
  ParseResult result;
  if (markdown.empty()) {
    return result;
  }
  try {
    // With no stand-ins free, leading whitespace goes the way md4c takes it.
    const std::optional<WhitespaceStandIns> standIns = chooseWhitespaceStandIns(markdown);
    Markdown::MD4CParser parser;
    const std::shared_ptr<MarkdownASTNode> ast = parser.parse(
        Markdown::toUtf8(standIns ? protectLeadingWhitespace(markdown, *standIns) : std::u16string(markdown)),
        parserFlags());
    if (ast && parseResultFromAst(*ast, result, options, standIns.value_or(WhitespaceStandIns{u'\t', u' ', 0}))) {
      if (standIns) {
        restoreLeadingWhitespace(result.plainText, *standIns);
        // A link destination or an image's alt text can sit on an indented line.
        const auto eraseStandIns = [&](std::u16string &text) {
          text.erase(std::remove_if(text.begin(), text.end(),
                                    [&](char16_t c) {
                                      return c == standIns->tab || c == standIns->space || c == standIns->guard;
                                    }),
                     text.end());
        };
        for (FormattingRange &range : result.formattingRanges) {
          eraseStandIns(range.url);
          eraseStandIns(range.alt);
        }
      }
      normalizeListMetadata(result.blockRanges);
      return result;
    }
  } catch (...) {}
  ParseResult fallback;
  fallback.plainText = std::u16string(markdown);
  return fallback;
}

} // namespace Markdown::Input
