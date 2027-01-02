#include "BlockGrowth.hpp"

namespace Markdown {

namespace {

using NodePtr = std::shared_ptr<const MarkdownASTNode>;

bool isMark(NodeType type) {
  switch (type) {
    case NodeType::Strong:
    case NodeType::Emphasis:
    case NodeType::Strikethrough:
    case NodeType::Underline:
    case NodeType::Highlight:
    case NodeType::Superscript:
    case NodeType::Subscript:
    case NodeType::Code:
    case NodeType::Link:
      return true;
    default:
      return false;
  }
}

bool holdsText(NodeType type) {
  return type == NodeType::Paragraph || type == NodeType::Heading || type == NodeType::CodeBlock ||
         type == NodeType::TableCell || type == NodeType::TableHeaderCell;
}

bool isText(NodeType type) {
  return type == NodeType::Text || type == NodeType::SoftBreak || isMark(type);
}

void addMark(const MarkdownASTNode &node, TextRun &look) {
  look.marks.push_back(node.type);
  if (node.type == NodeType::Link) {
    auto url = node.attributes.find("url");
    look.url = url == node.attributes.end() ? "" : url->second;
  }
}

// False when `node` holds something that is no text.
bool collectRuns(const MarkdownASTNode &node, TextRun look, std::vector<TextRun> &runs) {
  if (node.type == NodeType::Text || node.type == NodeType::SoftBreak) {
    look.text = node.type == NodeType::Text ? node.content : " ";
    if (!look.text.empty())
      runs.push_back(std::move(look));
    return true;
  }
  if (!isMark(node.type))
    return false;
  addMark(node, look);
  for (const auto &child : node.children)
    if (!collectRuns(*child, look, runs))
      return false;
  return true;
}

// `length`: how much of the old text has to be the start of the new one.
bool textGrew(const MarkdownASTNode &was, const MarkdownASTNode &now, size_t length, TextRun look,
              std::vector<TextRun> &added) {
  if (length == 0 || now.content.compare(0, length, was.content, 0, length) != 0)
    return false;
  look.text = now.content.substr(length);
  if (!look.text.empty())
    added.push_back(std::move(look));
  return true;
}

bool grew(const MarkdownASTNode &was, const NodePtr &now, TextRun look, Growth &growth) {
  if (was.type != now->type || was.attributes != now->attributes)
    return false;
  if (was.type == NodeType::Text)
    return textGrew(was, *now, was.content.size(), std::move(look), growth.added);
  if (was.type == NodeType::SoftBreak)
    return true;
  size_t count = was.children.size();
  if (was.content != now->content || count == 0 || now->children.size() < count)
    return false;

  const MarkdownASTNode &last = *was.children.back();
  if (isMark(was.type))
    addMark(was, look);
  else if (holdsText(was.type))
    growth.paragraph = now;
  else if (isText(last.type))
    return false; // a spoiler
  if (was.type == NodeType::CodeBlock)
    return count == 1 && now->children.size() == 1 &&
           textGrew(last, *now->children[0], last.content.find_last_not_of('\n') + 1, std::move(look), growth.added);
  for (size_t i = 0; i + 1 < count; i++)
    if (!isSameNode(*was.children[i], *now->children[i]))
      return false;
  if (!grew(last, now->children[count - 1], look, growth))
    return false;
  // Another item, row or paragraph is more than text, and so is text behind a block in an item.
  for (size_t i = count; i < now->children.size(); i++)
    if (!(holdsText(was.type) || isMark(was.type)) || !collectRuns(*now->children[i], look, growth.added))
      return false;
  return true;
}

} // namespace

Growth growthOf(const MarkdownASTNode &was, const NodePtr &now) {
  Growth growth;
  if (!grew(was, now, {}, growth) || !growth.paragraph)
    return {};
  return growth;
}

bool isSameNode(const MarkdownASTNode &a, const MarkdownASTNode &b) {
  if (&a == &b)
    return true;
  if (a.type != b.type || a.children.size() != b.children.size() || a.content != b.content ||
      a.attributes != b.attributes)
    return false;
  for (size_t i = 0; i < a.children.size(); i++)
    if (!isSameNode(*a.children[i], *b.children[i]))
      return false;
  return true;
}

} // namespace Markdown
