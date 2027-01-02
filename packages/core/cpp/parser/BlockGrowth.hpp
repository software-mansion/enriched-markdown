#pragma once

#include "MarkdownASTNode.hpp"
#include <memory>
#include <string>
#include <vector>

namespace Markdown {

// Text with the marks on it, from the outside in.
struct TextRun {
  std::string text;
  std::vector<NodeType> marks;
  std::string url; // of the link it is in
};

struct Growth {
  // The text that was added. Of code it is everything behind what was its last letter, line breaks first: the
  // parser ends code with a line break, also where the last line is not complete.
  std::vector<TextRun> added;
  // What it was added to, as it is now.
  std::shared_ptr<const MarkdownASTNode> paragraph;
};

// How `now` differs from `was` when that is only text at its very end; nothing added when it is more, or
// when that is not sure.
Growth growthOf(const MarkdownASTNode &was, const std::shared_ptr<const MarkdownASTNode> &now);

// Whether two trees are equal in everything a host can see.
bool isSameNode(const MarkdownASTNode &a, const MarkdownASTNode &b);

} // namespace Markdown
