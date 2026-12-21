// Import, over hand-built ASTs and markdown strings.
#include "InputInternal.hpp"
#include "Utf16.hpp"
#include "doctest/doctest.h"
#include <memory>
#include <sstream>

using namespace Markdown::Input;
using Markdown::MarkdownASTNode;
using Markdown::NodeType;

namespace {

using Node = std::shared_ptr<MarkdownASTNode>;

Node node(NodeType type, std::vector<Node> children = {},
          std::unordered_map<std::string, std::string> attributes = {}) {
  auto result = std::make_shared<MarkdownASTNode>(type);
  result->children = std::move(children);
  result->attributes = std::move(attributes);
  return result;
}

Node text(const std::string &content) {
  auto result = std::make_shared<MarkdownASTNode>(NodeType::Text);
  result->content = content;
  return result;
}

// md4c's report of `count` blank source lines (`preserveBlankLines`).
Node blank(int count) {
  return node(NodeType::BlankLine, {}, {{"count", std::to_string(count)}});
}

std::string utf8(std::u16string_view s) {
  return Markdown::toUtf8(s);
}

// One line per range, e.g. "ul:0-5/0" and "strong:6-10".
std::string describe(const std::vector<BlockRange> &blocks) {
  static const char *const names[] = {"p",  "h1", "h2",    "h3",   "h4",   "h5",  "h6",
                                      "ul", "ol", "quote", "code", "task", "row", "admonition"};
  std::ostringstream out;
  for (const BlockRange &b : blocks) {
    out << names[static_cast<int>(b.type)] << (b.checked ? "[x]" : "") << ":" << b.start << "-" << b.end << "/"
        << int(b.level);
    if (!b.language.empty()) {
      out << "(" << utf8(b.language) << ")";
    }
    if (!b.alignments.empty()) {
      out << "(" << utf8(b.alignments) << ")";
    }
    out << " ";
  }
  return out.str();
}

std::string describe(const std::vector<FormattingRange> &ranges) {
  static const char *const names[] = {"strong", "em", "underline", "strikethrough", "link", "spoiler"};
  std::ostringstream out;
  for (const FormattingRange &r : ranges) {
    out << names[static_cast<int>(r.type)] << ":" << r.start << "-" << r.end;
    if (!r.url.empty()) {
      out << "(" << utf8(r.url) << ")";
    }
    out << " ";
  }
  return out.str();
}

ParseResult fromAst(const Node &ast) {
  ParseResult result;
  REQUIRE(parseResultFromAst(*ast, result));
  return result;
}

ParseResult parseUtf8(const std::string &markdown) {
  return parse(Markdown::toUtf16(markdown));
}

std::string textOf(const std::string &markdown) {
  return utf8(parseUtf8(markdown).plainText);
}

} // namespace

TEST_CASE("AST: plain text accumulates and style nodes become ranges") {
  // "merge **fast** now": delimiters live in the AST, not the text.
  auto ast = node(NodeType::Document,
                  {node(NodeType::Paragraph, {text("merge "), node(NodeType::Strong, {text("fast")}), text(" now")})});
  const ParseResult result = fromAst(ast);
  CHECK(result.plainText == u"merge fast now");
  CHECK(describe(result.formattingRanges) == "strong:6-10 ");
  CHECK(result.blockRanges.empty());
}

TEST_CASE("AST: a link keeps its url, a style over empty content is dropped") {
  auto ast = node(NodeType::Document,
                  {node(NodeType::Paragraph, {node(NodeType::Link, {text("docs")}, {{"url", "https://git-scm.com"}}),
                                              node(NodeType::Strong)})});
  CHECK(describe(fromAst(ast).formattingRanges) == "link:0-4(https://git-scm.com) ");
}

TEST_CASE("AST: headings carry their level, paragraphs none, a bad level is a paragraph") {
  auto ast = node(NodeType::Document, {node(NodeType::Heading, {text("Rebase")}, {{"level", "2"}}), blank(1),
                                       node(NodeType::Paragraph, {text("fetch first")})});
  const ParseResult result = fromAst(ast);
  CHECK(result.plainText == u"Rebase\n\nfetch first");
  CHECK(describe(result.blockRanges) == "h2:0-6/2 ");

  auto broken = node(NodeType::Document, {node(NodeType::Heading, {text("broken")}, {{"level", "9"}})});
  CHECK(fromAst(broken).plainText == u"broken");
  CHECK(fromAst(broken).blockRanges.empty());
}

TEST_CASE("AST: list items get first-line bounds and AST-derived depths") {
  // - stack
  //    - review
  // 1. merge   (separate list, so a fresh ordered container)
  auto ast =
      node(NodeType::Document,
           {node(NodeType::UnorderedList,
                 {node(NodeType::ListItem,
                       {text("stack"), node(NodeType::UnorderedList, {node(NodeType::ListItem, {text("review")})})})}),
            blank(1), node(NodeType::OrderedList, {node(NodeType::ListItem, {text("merge")})})});
  const ParseResult result = fromAst(ast);
  CHECK(result.plainText == u"stack\nreview\n\nmerge");
  // Ranges are emitted on node exit, so a nested item precedes its parent; the
  // result is sorted by start on the way out.
  CHECK(describe(result.blockRanges) == "ul:0-5/0 ul:6-12/1 ol:14-19/0 ");
}

TEST_CASE("AST: each blank source line is an empty line between blocks") {
  // Three blank lines after "a", one after "b", none before the heading.
  auto ast = node(NodeType::Document,
                  {node(NodeType::Paragraph, {text("a")}), blank(3), node(NodeType::Paragraph, {text("b")}), blank(1),
                   node(NodeType::Paragraph, {text("c")}), node(NodeType::Heading, {text("d")}, {{"level", "1"}})});
  CHECK(fromAst(ast).plainText == u"a\n\n\n\nb\n\nc\nd");
}

TEST_CASE("AST: blank lines before the first block and after the last are dropped") {
  auto ast = node(NodeType::Document, {blank(2), node(NodeType::Paragraph, {text("a")}), blank(2)});
  CHECK(fromAst(ast).plainText == u"a");
}

TEST_CASE("AST: blank lines between list items stay where they stood") {
  auto ast = node(
      NodeType::Document,
      {node(NodeType::UnorderedList, {node(NodeType::ListItem, {node(NodeType::Paragraph, {text("a")}), blank(2)}),
                                      node(NodeType::ListItem, {node(NodeType::Paragraph, {text("b")}), blank(1)})}),
       node(NodeType::Paragraph, {text("c")})});
  const ParseResult result = fromAst(ast);
  CHECK(result.plainText == u"a\n\n\nb\nc");
  CHECK(describe(result.blockRanges) == "ul:0-1/0 ul:4-5/0 ");
}

TEST_CASE("AST: an empty item's own line is not a blank one") {
  // "- \n\n- b": md4c reports the empty item's line and the blank line after it
  // as one run of two, first in the item.
  auto ast =
      node(NodeType::Document,
           {node(NodeType::UnorderedList, {node(NodeType::ListItem, {blank(2)}),
                                           node(NodeType::ListItem, {node(NodeType::Paragraph, {text("b")})})})});
  const ParseResult result = fromAst(ast);
  CHECK(result.plainText == u"\n\nb");
  CHECK(describe(result.blockRanges) == "ul:0-0/0 ul:2-3/0 ");
}

TEST_CASE("AST: a blank line above a nested item is dropped rather than de-nesting it") {
  auto ast = node(NodeType::Document,
                  {node(NodeType::UnorderedList,
                        {node(NodeType::ListItem,
                              {node(NodeType::Paragraph, {text("a")}),
                               node(NodeType::UnorderedList,
                                    {node(NodeType::ListItem, {node(NodeType::Paragraph, {text("b")}), blank(1)}),
                                     node(NodeType::ListItem, {node(NodeType::Paragraph, {text("c")})})})})})});
  CHECK(fromAst(ast).plainText == u"a\nb\nc");
}

TEST_CASE("AST: soft and hard breaks are newlines") {
  auto ast =
      node(NodeType::Document, {node(NodeType::Paragraph, {text("pull"), node(NodeType::SoftBreak), text("push")})});
  CHECK(fromAst(ast).plainText == u"pull\npush");
}

TEST_CASE("AST: a list starts on the top-level break without an extra newline") {
  auto ast = node(NodeType::Document,
                  {node(NodeType::Paragraph, {text("intro")}), blank(1),
                   node(NodeType::UnorderedList,
                        {node(NodeType::ListItem, {node(NodeType::Paragraph, {text("fetch")})}),
                         node(NodeType::ListItem, {node(NodeType::Paragraph, {text("merge")}), blank(2)})}),
                   node(NodeType::Paragraph, {text("done")})});
  const ParseResult result = fromAst(ast);
  CHECK(result.plainText == u"intro\n\nfetch\nmerge\n\ndone");
  CHECK(describe(result.blockRanges) == "ul:7-12/0 ul:13-18/0 ");
}

TEST_CASE("AST: an item's further paragraphs go on their own lines") {
  auto ast = node(
      NodeType::Document,
      {node(NodeType::UnorderedList, {node(NodeType::ListItem, {node(NodeType::Paragraph, {text("fetch")}), blank(1),
                                                                node(NodeType::Paragraph, {text("then rebase")})}),
                                      node(NodeType::ListItem, {node(NodeType::Paragraph, {text("push")})})})});
  const ParseResult result = fromAst(ast);
  CHECK(result.plainText == u"fetch\nthen rebase\npush");
  CHECK(describe(result.blockRanges) == "ul:0-5/0 ul:18-22/0 ");
}

TEST_CASE("AST: an item's range ends at a soft break inside its paragraph") {
  auto ast = node(NodeType::Document,
                  {node(NodeType::UnorderedList,
                        {node(NodeType::ListItem, {node(NodeType::Paragraph, {text("fetch"), node(NodeType::SoftBreak),
                                                                              text("then rebase")})})})});
  const ParseResult result = fromAst(ast);
  CHECK(result.plainText == u"fetch\n  then rebase");
  CHECK(describe(result.blockRanges) == "ul:0-5/0 ");
}

TEST_CASE("AST: an empty item is a zero-length range on its own line") {
  auto ast =
      node(NodeType::Document,
           {node(NodeType::OrderedList,
                 {node(NodeType::ListItem, {node(NodeType::Paragraph, {text("fetch")})}), node(NodeType::ListItem),
                  node(NodeType::ListItem, {node(NodeType::Paragraph, {text("push")})})})});
  const ParseResult result = fromAst(ast);
  CHECK(result.plainText == u"fetch\n\npush");
  CHECK(describe(result.blockRanges) == "ol:0-5/0 ol:6-6/0 ol:7-11/0 ");
}

TEST_CASE("AST: a document nested past the walk limit is refused, not recursed into") {
  Node inner = text("x");
  for (int i = 0; i < 2000; i++) {
    inner = node(NodeType::Blockquote, {inner});
  }
  ParseResult result;
  CHECK_FALSE(parseResultFromAst(*node(NodeType::Document, {inner}), result));
}

TEST_CASE("parse: empty input") {
  const ParseResult result = parse(u"");
  CHECK(result.plainText.empty());
  CHECK(result.formattingRanges.empty());
  CHECK(result.blockRanges.empty());
}

TEST_CASE("parse: an unclosed delimiter stays literal text") {
  CHECK(textOf("**force push") == "**force push");
  CHECK(parseUtf8("**force push").formattingRanges.empty());
  CHECK(textOf("use snake_case here") == "use snake_case here");
  CHECK(textOf("2*3 = 6") == "2*3 = 6");
  CHECK(textOf("see [docs") == "see [docs");
  CHECK(textOf("## Title [wip") == "Title [wip");
  const ParseResult list = parseUtf8("- a\n- b\n- c [");
  CHECK(list.plainText == u"a\nb\nc [");
  CHECK(describe(list.blockRanges) == "ul:0-1/0 ul:2-3/0 ul:4-7/0 ");
}

TEST_CASE("parse: escapes and entities decode to text") {
  CHECK(textOf("x\\*y") == "x*y");
  CHECK(textOf("&amp; &copy; &#65; &nope;") == "& \xC2\xA9 A &nope;");
  CHECK(textOf("2 \\*x\\* 6") == "2 *x* 6");
  CHECK(textOf("- \\> x") == "> x");
  CHECK(textOf("## Use \\#") == "Use #");
}

TEST_CASE("whitespace stand-ins: the first rare spaces the markdown leaves free") {
  auto standIns = chooseWhitespaceStandIns(u"plain text");
  REQUIRE(standIns);
  CHECK(standIns->tab == 0x1680);
  CHECK(standIns->space == 0x2000);
  CHECK(standIns->guard == 0x2001);

  standIns = chooseWhitespaceStandIns(u"a\u1680 b\u2001");
  REQUIRE(standIns);
  CHECK(standIns->tab == 0x2000);
  CHECK(standIns->space == 0x2006);
  CHECK(standIns->guard == 0x202F);

  // A numeric reference decodes to its character, so it takes it too; a named
  // entity or a malformed reference does not.
  standIns = chooseWhitespaceStandIns(u"&#x1680; &#8192; &#x2001 &#x2006x; &amp;");
  REQUIRE(standIns);
  CHECK(standIns->tab == 0x2001);
  CHECK(standIns->space == 0x2006);

  CHECK_FALSE(chooseWhitespaceStandIns(u"\u1680\u2000\u2001\u2006\u202F\u3000"));
  CHECK_FALSE(chooseWhitespaceStandIns(u"\u1680\u2000\u2001\u202F\u3000"));
  standIns = chooseWhitespaceStandIns(u"\u1680\u2000\u2001\u3000");
  REQUIRE(standIns);
  CHECK(standIns->tab == 0x2006);
  CHECK(standIns->space == 0x202F);
  CHECK(standIns->guard == 0);
}

TEST_CASE("parse: rare spaces in the text leave an indent alone") {
  CHECK(textOf("\xE2\x80\x80 x\n\n- a\n\n  b") == "\xE2\x80\x80 x\n\na\n\n  b");
  CHECK(textOf("\xE1\x9A\x80\xE2\x80\x80\xE2\x80\x81\xE3\x80\x80\n  foo\n\n- a\n\n  b") ==
        "\xE1\x9A\x80\xE2\x80\x80\xE2\x80\x81\xE3\x80\x80\n  foo\n\na\n\n  b");
}

TEST_CASE("parse: with every stand-in taken, the markdown parses as given") {
  const std::u16string markdown = u"x \u1680\u2000\u2001\u2006\u202F\u3000y";
  CHECK(parse(markdown).plainText == markdown);
}

TEST_CASE("parse: offsets count UTF-16 units") {
  // The emoji is two units, so the bold run after it starts at 3.
  ParseResult result = parseUtf8("\xF0\x9F\x98\x80 **\xF0\x9F\x98\x80** end");
  CHECK(result.plainText == u"\U0001F600 \U0001F600 end");
  CHECK(describe(result.formattingRanges) == "strong:3-5 ");

  result = parseUtf8("\xE6\x97\xA5\xE6\x9C\xAC *x* \xF0\x9F\x87\xB5\xF0\x9F\x87\xB1 [l](http://u)");
  CHECK(describe(result.formattingRanges) == "em:3-4 link:10-11(http://u) ");
  CHECK(describe(result.blockRanges).empty());
}

TEST_CASE("parse: block ranges") {
  ParseResult result = parseUtf8("# Head\nbody\n\n- a\n  - b\n1. c");
  CHECK(result.plainText == u"Head\nbody\n\na\nb\nc");
  CHECK(describe(result.blockRanges) == "h1:0-4/1 ul:11-12/0 ul:13-14/1 ol:15-16/0 ");

  result = parseUtf8("###### six\n### three");
  CHECK(describe(result.blockRanges) == "h6:0-3/6 h3:4-9/3 ");
}

TEST_CASE("parse: ordered items are numbered from one, whatever the source says") {
  ParseResult result = parseUtf8("9. a\n   - b");
  CHECK(result.plainText == u"a\nb");
  CHECK(describe(result.blockRanges) == "ol:0-1/0 ul:2-3/1 ");
  CHECK(result.blockRanges[0].ordinal == 1);

  result = parseUtf8("5. a\n6. b\n   1. c\n   2. d\n7. e\n\n1. f");
  REQUIRE(result.blockRanges.size() == 6);
  const uint32_t expected[] = {1, 2, 1, 2, 3, 1};
  for (size_t i = 0; i < 6; i++) {
    CHECK_MESSAGE(result.blockRanges[i].ordinal == expected[i], "item " << i);
  }
}

TEST_CASE("parse: an empty list item is a zero-length range") {
  ParseResult result = parseUtf8("- a\n- \n- c");
  CHECK(result.plainText == u"a\n\nc");
  CHECK(describe(result.blockRanges) == "ul:0-1/0 ul:2-2/0 ul:3-4/0 ");

  result = parseUtf8("1. a\n2. \n3. c");
  REQUIRE(result.blockRanges.size() == 3);
  CHECK(result.blockRanges[2].ordinal == 3);

  // An empty heading is dropped on import.
  CHECK(parseUtf8("# ").plainText.empty());
  CHECK(parseUtf8("# ").blockRanges.empty());
}

TEST_CASE("parse: blank lines are empty lines") {
  CHECK(textOf("a\n\nb") == "a\n\nb");
  CHECK(textOf("git fetch\n\n\n\ngit merge") == "git fetch\n\n\n\ngit merge");
  CHECK(textOf("\n\na\n\n") == "a");
  CHECK(textOf("- a\n\n- b") == "a\n\nb");
  CHECK(textOf("- a\n  - b\n\n  - c") == "a\nb\nc");
}

TEST_CASE("parse: syntax the input has no model for loses its markers") {
  CHECK(textOf("---") == "");
  CHECK(textOf("a\n\n---\n\nb") == "a\n\n\n\nb");
  CHECK(textOf("`inline code`") == "inline code");
  CHECK(textOf("$$x^2$$") == "$$x^2$$"); // latexMath is off
  CHECK(textOf("![alt](u)") == "alt");
  CHECK(textOf("bare https://git-scm.com stays plain text") == "bare https://git-scm.com stays plain text");
}

TEST_CASE("parse: a quote is a block on each of its lines, empty ones included") {
  ParseResult result = parseUtf8(">\n> a\n>\n> > b\n>");
  CHECK(result.plainText == u"\na\n\nb\n");
  CHECK(describe(result.blockRanges) == "quote:0-0/0 quote:1-2/0 quote:3-3/0 quote:4-5/0 quote:6-6/0 ");
  CHECK(describe(parseUtf8(">").blockRanges) == "quote:0-0/0 ");
  CHECK(describe(parseUtf8("a\n>").blockRanges) == "quote:2-2/0 ");
}

TEST_CASE("parse: a code block is a block on each of its lines, with its language") {
  ParseResult result = parseUtf8("a\n\n```js\nx\n\ny\n```\nb");
  CHECK(result.plainText == u"a\n\nx\n\ny\nb");
  CHECK(describe(result.blockRanges) == "code:3-4/0(js) code:5-5/0(js) code:6-7/0(js) ");
  CHECK(describe(parseUtf8("~~~\nt\n~~~").blockRanges) == "code:0-1/0 ");
  CHECK(describe(parseUtf8("``` js title\nx").blockRanges) == "code:0-1/0(js) ");
  CHECK(describe(parseUtf8("```c\\+\\+\nx\n```").blockRanges) == "code:0-1/0(c++) ");
}

TEST_CASE("parse: an empty code block is one empty line") {
  for (const char *markdown : {"```\n```", "```\n\n```", "```"}) {
    const ParseResult result = parseUtf8(markdown);
    CHECK(result.plainText.empty());
    CHECK(describe(result.blockRanges) == "code:0-0/0 ");
  }
  const ParseResult result = parseUtf8("```\n```\nafter");
  CHECK(result.plainText == u"\nafter");
  CHECK(describe(result.blockRanges) == "code:0-0/0 ");
}

TEST_CASE("parse: the text of a code block is kept as written") {
  const ParseResult result = parseUtf8("```\n**b** [l](u) \\* &amp;\n> q\n-  l\n\tx  \n  \n```");
  CHECK(result.plainText == u"**b** [l](u) \\* &amp;\n> q\n-  l\n\tx  \n  ");
  CHECK(result.formattingRanges.empty());
  CHECK(result.blockRanges.size() == 5);
  CHECK(textOf("````\n```\nx\n```\n````") == "```\nx\n```");
}

TEST_CASE("parse: a code block loses the indentation of its fence") {
  CHECK(textOf("  ```\n  x\n   y\n z\n  ```") == "x\n y\nz");
  CHECK(textOf("- a\n  ```\n  x\n    y\n  ```") == "a\nx\n  y");
}

TEST_CASE("parse: a code block takes its lines from the quote or list item it is in") {
  ParseResult result = parseUtf8("> a\n> ```\n> x\n> ```\n> b");
  CHECK(result.plainText == u"a\nx\nb");
  CHECK(describe(result.blockRanges) == "quote:0-1/0 code:2-3/0 quote:4-5/0 ");
  result = parseUtf8("- ```\n  x\n  ```\n- b");
  CHECK(result.plainText == u"x\nb");
  CHECK(describe(result.blockRanges) == "code:0-1/0 ul:2-3/0 ");
  result = parseUtf8("1. a\n   ```\n   x\n   ```\n2. b");
  CHECK(result.plainText == u"a\nx\nb");
  CHECK(describe(result.blockRanges) == "ol:0-1/0 code:2-3/0 ol:4-5/0 ");
}

TEST_CASE("parse: an info word too long for a language is dropped") {
  const std::string dropped = "```" + std::string(257, 'a') + "\nx\n```";
  CHECK(describe(parseUtf8(dropped).blockRanges) == "code:0-1/0 ");
  const std::string kept = "```" + std::string(256, 'a') + "\nx\n```";
  CHECK(parseUtf8(kept).blockRanges[0].language.size() == 256);
}

TEST_CASE("parse: an empty line keeps two code blocks in a row apart") {
  for (const char *markdown :
       {"```\na\n```\n```\nb\n```", "```\na\n```\n> ```\n> b\n> ```", "```\na\n```\n- ```\n  b\n  ```"}) {
    const ParseResult result = parseUtf8(markdown);
    CHECK(result.plainText == u"a\n\nb");
    CHECK(describe(result.blockRanges) == "code:0-1/0 code:3-4/0 ");
  }
  CHECK(textOf("```\na\n```\n\n```\nb\n```") == "a\n\nb");
}

TEST_CASE("parse: a table is a row on each line, its cells divided by tabs") {
  const ParseResult result = parseUtf8("| a | b |\n| --- | --- |\n| 1 | 2 |");
  CHECK(utf8(result.plainText) == "a\tb\n1\t2");
  CHECK(describe(result.blockRanges) == "row:0-3/0(--) row:4-7/0(--) ");

  CHECK(utf8(parseUtf8("a | b\n-|-\n1 | 2").plainText) == "a\tb\n1\t2");
  CHECK(describe(parseUtf8("| a |\n|-|").blockRanges) == "row:0-1/0(-) ");
}

TEST_CASE("parse: every row of a table carries the alignment of its columns") {
  const ParseResult result = parseUtf8("| a | b | c | d |\n| :-- | :-: | --: | --- |\n| 1 | 2 | 3 | 4 |");
  CHECK(describe(result.blockRanges) == "row:0-7/0(lcr-) row:8-15/0(lcr-) ");
}

TEST_CASE("parse: a cell keeps its styles and loses the whitespace at its edges") {
  ParseResult result = parseUtf8("| **a** b | [c](u) |\n|-|-|");
  CHECK(utf8(result.plainText) == "a b\tc");
  CHECK(describe(result.formattingRanges) == "strong:0-1 link:4-5(u) ");

  // md4c keeps the spaces inside the link; the next import would not.
  result = parseUtf8("| x |   [  a ](u) |\n|-|-|");
  CHECK(utf8(result.plainText) == "x\ta");
  CHECK(describe(result.formattingRanges) == "link:2-3(u) ");
}

TEST_CASE("parse: an escaped pipe is text, and a tab in a cell is a space") {
  CHECK(utf8(parseUtf8("| a \\| b | c\td |\n|-|-|").plainText) == "a | b\tc d");
}

TEST_CASE("parse: a row has as many cells as the header") {
  CHECK(utf8(parseUtf8("| a | b |\n|-|-|\n| 1 |\n| 2 | 3 | 4 |").plainText) == "a\tb\n1\t\n2\t3");
}

TEST_CASE("parse: an empty row of a one-column table is a zero-length row") {
  const ParseResult result = parseUtf8("| a |\n|-|\n|  |\n| b |");
  CHECK(utf8(result.plainText) == "a\n\nb");
  CHECK(describe(result.blockRanges) == "row:0-1/0(-) row:2-2/0(-) row:3-4/0(-) ");
}

TEST_CASE("parse: one blank line between a table and the text next to it only separates them") {
  CHECK(textOf("a\n\n| b |\n|-|\n\nc") == "a\nb\nc");
  CHECK(textOf("a\n\n\n| b |\n|-|\n\n\nc") == "a\n\nb\n\nc");
  CHECK(textOf("# h\n| b |\n|-|\n> q") == "h\nb\nq");
  CHECK(describe(parseUtf8("a\n\n| b |\n|-|\n\nc").blockRanges) == "row:2-3/0(-) ");
}

TEST_CASE("parse: the blank lines between two tables are all kept") {
  CHECK(textOf("| a |\n|-|\n\n| b |\n|-|") == "a\n\nb");
  CHECK(textOf("| a |\n|-|\n\n\n| b |\n|-|") == "a\n\n\nb");

  // md4c always reports a blank line between two tables.
  const auto table = [] {
    return node(NodeType::Table, {node(NodeType::TableHead,
                                       {node(NodeType::TableRow, {node(NodeType::TableHeaderCell, {text("a")})})})});
  };
  CHECK(utf8(fromAst(node(NodeType::Document, {table(), table()})).plainText) == "a\n\na");
}

TEST_CASE("parse: a table takes its lines from the quote or list item it is in") {
  ParseResult result = parseUtf8("> | a |\n> |-|\n> | 1 |");
  CHECK(utf8(result.plainText) == "a\n1");
  CHECK(describe(result.blockRanges) == "row:0-1/0(-) row:2-3/0(-) ");

  result = parseUtf8("- | a |\n  |-|\n- next");
  CHECK(utf8(result.plainText) == "a\nnext");
  CHECK(describe(result.blockRanges) == "row:0-1/0(-) ul:2-6/0 ");
}

TEST_CASE("parse: an indented table is still a table") {
  const ParseResult result = parseUtf8("  | a | b |\n  |---|---|\n  | 1 | 2 |");
  CHECK(utf8(result.plainText) == "a\tb\n1\t2");
  CHECK(describe(result.blockRanges) == "row:0-3/0(--) row:4-7/0(--) ");
}

TEST_CASE("parse: a table in a list item is indented from the item's text") {
  for (const char *markdown : {
           "- i\n\n    | a |\n    |-|",
           "- i\n\n\t| a |\n\t|-|",
           "10. i\n\n       | a |\n       |-|",
           "- [ ] i\n\n    | a |\n    |-|",
           "> - i\n>\n>     | a |\n>     |-|",
           "- i\nlazy\n\n    | a |\n    |-|",
           "- i\n\n  text\n\n    | a |\n    |-|",
           "- i\n\n    # h\n    | a |\n    |-|",
           "- i\n  - j\n\n      | a |\n      |-|",
           "- i\r\n\r\n    | a |\r\n    |-|\r\n",
       }) {
    INFO(markdown);
    CHECK(describe(parseUtf8(markdown).blockRanges).find("row:") != std::string::npos);
  }
  for (const char *markdown : {
           "    | a |\n    |-|",
           "\t| a |\n\t|-|",
           "- i\n\n      | a |\n      |-|",
           "- i\n\ntext\n\n    | a |\n    |-|",
           "- i\n\n# h\n\n    | a |\n    |-|",
           "> - i\n\n    | a |\n    |-|",
           "text\n2. i\n\n    | a |\n    |-|",
       }) {
    INFO(markdown);
    const ParseResult result = parseUtf8(markdown);
    CHECK(describe(result.blockRanges).find("row:") == std::string::npos);
    CHECK(result.plainText.find(u"| a |\n") != std::u16string::npos);
  }
}

TEST_CASE("parse: a table's rows keep the indent of their list item") {
  const ParseResult result =
      parseUtf8("- i\n\n  text\n\n     | a | b |\n     |-|-|\n     | 1 | 2 |\n     | 3 | 4 |\n- j");
  CHECK(utf8(result.plainText) == "i\n\n  text\na\tb\n1\t2\n3\t4\nj");
}

TEST_CASE("parse: a table on a task item's line is text, so its checkbox is kept") {
  for (const char *markdown : {"- [x] | a |\n  |-|", "- [x] | a |\n      |-|"}) {
    INFO(markdown);
    const ParseResult result = parseUtf8(markdown);
    CHECK(utf8(result.plainText).rfind("| a |\n", 0) == 0);
    CHECK(describe(result.blockRanges).rfind("task[x]:0-5/0 ", 0) == 0);
  }
}

TEST_CASE("parse: a line right under a table is one more row") {
  CHECK(utf8(parseUtf8("| a | b |\n|-|-|\n  plain\n\nafter").plainText) == "a\tb\nplain\t\nafter");
}

TEST_CASE("parse: a header and a delimiter row with different cell counts are text") {
  for (const char *markdown :
       {"| a | b |\n|-|\n| 1 | 2 |", "a\n|-|-|\nb", "a | b\r\n|-|\r\nc", "- a | b\n  |-|", "| a \\| b |\n|-|-|"}) {
    INFO(markdown);
    const ParseResult result = parseUtf8(markdown);
    CHECK(result.plainText.find(u'\t') == std::u16string::npos);
    CHECK(result.plainText.find(u"|-|") != std::u16string::npos);
  }
  CHECK(textOf("| `a|b` | c |\n|-|-|") == "a|b\tc");
  CHECK(textOf("a | b\n:-:|-\nc | d") == "a\tb\nc\td");
}

TEST_CASE("parse: a table ends where another block starts") {
  CHECK(textOf("| a |\n|-|\n> q\n   x") == "a\nq\n   x");
  CHECK(textOf("| a |\n|-|\n---\n   x") == "a\n\n   x");
  CHECK(textOf("- | a |\n  |-|\n   x\n\n   y") == "a\nx\n   y");
}

TEST_CASE("parse: a table right under a paragraph is text") {
  const ParseResult result = parseUtf8("text\n| a |\n|-|");
  CHECK(utf8(result.plainText) == "text\n| a |\n|-|");
  CHECK(result.blockRanges.empty());
}

TEST_CASE("parse: a task item is a list item with its checkbox") {
  ParseResult result = parseUtf8("- [ ] a\n- [x] b\n* [X] c\n- d");
  CHECK(result.plainText == u"a\nb\nc\nd");
  CHECK(describe(result.blockRanges) == "task:0-1/0 task[x]:2-3/0 task[x]:4-5/0 ul:6-7/0 ");
  result = parseUtf8("- [ ] a\n  - b\n    - [x] c");
  CHECK(describe(result.blockRanges) == "task:0-1/0 ul:2-3/1 task[x]:4-5/2 ");
}

TEST_CASE("parse: a numbered task item loads as a task item") {
  const ParseResult result = parseUtf8("1. [x] a\n2. b");
  CHECK(result.plainText == u"a\nb");
  CHECK(describe(result.blockRanges) == "task[x]:0-1/0 ol:2-3/0 ");
  CHECK(result.blockRanges[1].ordinal == 1);
}

TEST_CASE("parse: an empty task item is a zero-length task item") {
  for (const char *markdown : {"- [ ]", "- [ ] ", "- [ ]  "}) {
    const ParseResult result = parseUtf8(markdown);
    CHECK(result.plainText.empty());
    CHECK(describe(result.blockRanges) == "task:0-0/0 ");
  }
  CHECK(describe(parseUtf8("a\n- [x]").blockRanges) == "task[x]:2-2/0 ");
  CHECK(describe(parseUtf8("- [ ] \nfoo").blockRanges) == "task:0-0/0 ");
}

TEST_CASE("parse: whitespace after a task mark's one blank is kept as text") {
  CHECK(textOf("- [ ]   a") == "  a");
  CHECK(textOf("- [x]\t\ta") == "\ta");
  CHECK(textOf("- [ ]\ta") == "a");
}

TEST_CASE("parse: a task mark that is not followed by a blank is text") {
  ParseResult result = parseUtf8("- [ ]a");
  CHECK(result.plainText == u"[ ]a");
  CHECK(describe(result.blockRanges) == "ul:0-4/0 ");
  CHECK(textOf("- [] a") == "[] a");
  CHECK(textOf("- [ ] ```js\n      x") == "```js\n      x");
  CHECK(describe(parseUtf8("- [ ] ```js\n      x").blockRanges) == "task:0-5/0 ");
}

TEST_CASE("parse: an admonition is a block on each of its lines, with its kind and without its type line") {
  ParseResult result = parseUtf8("> [!NOTE]\n> x\n> y");
  CHECK(result.plainText == u"x\ny");
  CHECK(describe(result.blockRanges) == "admonition:0-1/0 admonition:2-3/0 ");
  CHECK(describe(parseUtf8("> [!TIP]").blockRanges) == "admonition:0-0/1 ");
  CHECK(describe(parseUtf8("> [!important]\n> x").blockRanges) == "admonition:0-1/2 ");
  CHECK(describe(parseUtf8("> [!Warning]\n>\n> x").blockRanges) == "admonition:0-0/3 admonition:1-2/3 ");
  CHECK(describe(parseUtf8("> [!CAUTION]\n> x\n>").blockRanges) == "admonition:0-1/4 admonition:2-2/4 ");
}

TEST_CASE("parse: a type line is text anywhere but on the first line of a quote") {
  CHECK(textOf("> a\n> [!NOTE]") == "a\n[!NOTE]");
  CHECK(describe(parseUtf8("> a\n> [!NOTE]").blockRanges) == "quote:0-1/0 quote:2-9/0 ");
  CHECK(describe(parseUtf8("> [!NOTE] a").blockRanges) == "quote:0-9/0 ");
  CHECK(describe(parseUtf8("> [!OTHER]\n> a").blockRanges) == "quote:0-8/0 quote:9-10/0 ");
  CHECK(describe(parseUtf8("[!NOTE]\na").blockRanges).empty());
}

TEST_CASE("parse: the outer quote decides whether nested quotes are an admonition") {
  CHECK(describe(parseUtf8("> [!NOTE]\n> > a\n> b").blockRanges) == "admonition:0-1/0 admonition:2-3/0 ");
  CHECK(describe(parseUtf8("> > [!NOTE]\n> > a").blockRanges) == "quote:0-1/0 ");
  CHECK(describe(parseUtf8("> [!NOTE]\n> # h\n> a\n> - b").blockRanges) == "h1:0-1/1 admonition:2-3/0 ul:4-5/0 ");
  CHECK(describe(parseUtf8("- a\n  > [!TIP]\n  > t").blockRanges) == "ul:0-1/0 admonition:2-3/1 ");
}

TEST_CASE("parse: one blank line between two quotes of different kinds only separates them") {
  CHECK(textOf("> [!NOTE]\n> a\n\n> b") == "a\nb");
  CHECK(describe(parseUtf8("> [!NOTE]\n> a\n\n> b").blockRanges) == "admonition:0-1/0 quote:2-3/0 ");
  CHECK(textOf("> a\n\n> [!NOTE]\n> b") == "a\nb");
  CHECK(textOf("> [!NOTE]\n> a\n\n> [!TIP]\n> b") == "a\nb");
  CHECK(textOf("> [!NOTE]\n> a\n\n\n> [!TIP]\n> b") == "a\n\nb");
  CHECK(textOf("> [!NOTE]\n> a\n\n> [!NOTE]\n> b") == "a\n\nb");
  CHECK(textOf("> [!NOTE]\n> a\n\n> # b") == "a\n\nb");
  CHECK(textOf("> [!NOTE]\n> a\n\n> - b") == "a\n\nb");
  CHECK(textOf("> [!NOTE]\n> - a\n\n> b") == "a\n\nb");
  CHECK(textOf("> [!NOTE]\n> a\n\nb") == "a\nb");
}

TEST_CASE("parse: list items and headings keep their lines inside a quote") {
  const ParseResult result = parseUtf8("> # h\n> a\n> - b");
  CHECK(result.plainText == u"h\na\nb");
  CHECK(describe(result.blockRanges) == "h1:0-1/1 quote:2-3/0 ul:4-5/0 ");
}

TEST_CASE("parse: one blank line between a quote and a paragraph below it only separates them") {
  CHECK(textOf("> a\n\nb") == "a\nb");
  CHECK(textOf("> a\n\n\nb") == "a\n\nb");
  CHECK(textOf(">\n\nb") == "\nb");
  CHECK(textOf("- a\n  > b\n\nc") == "a\nb\nc");
  CHECK(textOf("> a\n\n# b") == "a\n\nb");
  CHECK(textOf("> a\n\n- b") == "a\n\nb");
  CHECK(textOf("> a\n\n> b") == "a\n\nb");
  CHECK(textOf("> > a\n>\n> b") == "a\n\nb");
  CHECK(textOf("> - a\n\nb") == "a\nb");
  CHECK(textOf("> a\n> b\n> ===\n\nc") == "a\nb\n\nc");
  CHECK(textOf("- > a\n\nb") == "a\nb");
}

TEST_CASE("parse: one blank line between a list and a paragraph below it only separates them") {
  CHECK(textOf("- a\n\nb") == "a\nb");
  CHECK(textOf("- a\n\n\nb") == "a\n\nb");
  CHECK(textOf("- a\n  - b\n\nc") == "a\nb\nc");
  CHECK(textOf("- a\n  b\n\nc") == "a\n  b\n\nc");
  CHECK(textOf("- a\n\n# b") == "a\n\nb");
  CHECK(textOf("- a\n\n- b") == "a\n\nb");
  CHECK(textOf("- a\n\n> b") == "a\n\nb");
  CHECK(textOf("- ```\n  a\n  ```\n\nb") == "a\n\nb");
  const ParseResult result = parseUtf8("- \n\nb");
  CHECK(result.plainText == u"\nb");
  CHECK(describe(result.blockRanges) == "ul:0-0/0 ");
}

TEST_CASE("parse: a blank line above an indented paragraph of a list item stays") {
  CHECK(textOf("- a\n\n  b") == "a\n\n  b");
  CHECK(textOf("- a\n\n\tb") == "a\n\n\tb");
  CHECK(textOf("1. a\n\n   **b**\n- c") == "a\n\n   b\nc");
  CHECK(textOf("- a\n\n b") == "a\n b");
  CHECK(textOf("> a\n\n  b") == "a\n  b");
  CHECK(textOf("- a\n\n[](u)  b") == "a\n\n  b");
}

TEST_CASE("parse: a line that continues a list item is indented") {
  CHECK(textOf("- a\n  b\n- c") == "a\n  b\nc");
  CHECK(textOf("- a\nb\n- c") == "a\n  b\nc");
  CHECK(textOf("- a\n b") == "a\n  b");
  CHECK(textOf("- a\n\tb") == "a\n\tb");
  CHECK(textOf("- a\\\nb") == "a\n  b");
  CHECK(textOf("- a\nb\nc") == "a\n  b\nc");
  CHECK(textOf("- a\n  - b\nc") == "a\nb\n  c");
  CHECK(textOf("a\nb") == "a\nb");
  CHECK(textOf("> - a\n> b") == "a\nb");
  const ParseResult bold = parseUtf8("- a\n**b**");
  CHECK(bold.plainText == u"a\n  b");
  CHECK(describe(bold.formattingRanges) == "strong:4-5 ");
  const ParseResult across = parseUtf8("- *a\nb*");
  CHECK(across.plainText == u"a\n  b");
  CHECK(describe(across.formattingRanges) == "em:0-5 ");
}

TEST_CASE("parse: a style at the start of a line that continues a list item is kept") {
  for (const std::string style : {"~~b~~", "_b_", "**,b**", "**[b](u)c**", "**||b||c**", "*)*"}) {
    INFO(style);
    const ParseResult lazy = parseUtf8("- a\n" + style);
    const ParseResult indented = parseUtf8("- a\n  " + style);
    CHECK(lazy.plainText.rfind(u"a\n  ", 0) == 0);
    CHECK(lazy.plainText == indented.plainText);
    CHECK_FALSE(lazy.formattingRanges.empty());
    CHECK(describe(lazy.formattingRanges) == describe(indented.formattingRanges));
    const ParseResult again = parse(serialize(lazy.plainText, lazy.formattingRanges, lazy.blockRanges));
    CHECK(again.plainText == lazy.plainText);
    CHECK(describe(again.formattingRanges) == describe(lazy.formattingRanges));
  }
}

TEST_CASE("parse: a style opens after leading whitespace but does not close right after it") {
  CHECK(describe(parseUtf8("  ~~a~~").formattingRanges) == "strikethrough:2-3 ");
  CHECK(describe(parseUtf8("\t**,a**").formattingRanges) == "strong:1-3 ");
  CHECK(describe(parseUtf8("- \t_a_").formattingRanges) == "underline:1-2 ");
  const ParseResult open = parseUtf8(" _b\n _");
  CHECK(open.plainText == u" _b\n _");
  CHECK(open.formattingRanges.empty());
}

TEST_CASE("parse: CRLF line endings read as LF ones") {
  for (const std::string lf : {"a\n  b\nc", "```\nx\n```\n  # h", "```\n\tx\n```", "a\n\n    code\n\nb",
                               "> ```\n>   x\n> ```\n> y", "- a\n\t- b\n\nc", "  a\n"}) {
    std::string crlf;
    for (char c : lf) {
      crlf += c == '\n' ? "\r\n" : std::string(1, c);
    }
    INFO(lf);
    CHECK(textOf(crlf) == textOf(lf));
    CHECK(describe(parseUtf8(crlf).blockRanges) == describe(parseUtf8(lf).blockRanges));
  }
}

TEST_CASE("parse: whitespace after a quote marker is kept as text") {
  ParseResult result = parseUtf8(">   a\n>     b\n> >  c");
  CHECK(result.plainText == u"  a\n    b\n c");
  CHECK(describe(result.blockRanges) == "quote:0-3/0 quote:4-9/0 quote:10-12/0 ");
  result = parseUtf8(">   - a\n> #  h");
  CHECK(result.plainText == u"a\n h");
  CHECK(describe(result.blockRanges) == "ul:0-1/0 h1:2-4/1 ");
}

TEST_CASE("parse: leading whitespace is kept as text") {
  CHECK(textOf("\tfoo") == "\tfoo");
  CHECK(textOf("  foo") == "  foo");
  CHECK(textOf("    foo") == "    foo");
  CHECK(textOf("\t\tfoo\nbar") == "\t\tfoo\nbar");
  CHECK(textOf("a\n\tb") == "a\n\tb");
  CHECK(textOf("a\n\n    b") == "a\n\n    b");
  CHECK(textOf("    \\- x\n\t\\# y\n      1\\. z") == "    - x\n\t# y\n      1. z");
  // The whitespace after a marker is the item's text.
  ParseResult result = parseUtf8("1.  x");
  CHECK(result.plainText == u" x");
  CHECK(describe(result.blockRanges) == "ol:0-2/0 ");
  result = parseUtf8("-   foo\n# \tbar");
  CHECK(result.plainText == u"  foo\n\tbar");
  CHECK(describe(result.blockRanges) == "ul:0-5/0 h1:6-10/1 ");
  // Structure stays structure, and a whitespace-only line is still blank.
  result = parseUtf8("- a\n  - b\n   - c");
  CHECK(result.plainText == u"a\nb\nc");
  CHECK(describe(result.blockRanges) == "ul:0-1/0 ul:2-3/1 ul:4-5/1 ");
  CHECK(textOf("a\n   \nb") == "a\n\nb");
  result = parseUtf8("  **bold**");
  CHECK(result.plainText == u"  bold");
  CHECK(describe(result.formattingRanges) == "strong:2-6 ");
}

TEST_CASE("normalization: a setext heading over two lines is one heading per line") {
  const ParseResult result = parseUtf8("Foo\nbar\n===");
  CHECK(result.plainText == u"Foo\nbar");
  CHECK(describe(result.blockRanges) == "h1:0-3/1 h1:4-7/1 ");
}

TEST_CASE("normalization: the list item of a heading inside one is kept") {
  ParseResult result = parseUtf8("- # foo");
  CHECK(result.plainText == u"foo");
  CHECK(describe(result.blockRanges) == "ul:0-3/0 ");
  result = parseUtf8("1. # h\n2. x");
  CHECK(describe(result.blockRanges) == "ol:0-1/0 ol:2-3/0 ");
}

TEST_CASE("normalization: nested same-type styles merge") {
  CHECK(describe(parseUtf8("**foo **bar** baz**").formattingRanges) == "strong:0-11 ");
}

TEST_CASE("normalization: touching links merge only when their urls match") {
  CHECK(describe(parseUtf8("[a](x)[b](x)").formattingRanges) == "link:0-2(x) ");
  CHECK(describe(parseUtf8("[a](x)[b](y)").formattingRanges) == "link:0-1(x) link:1-2(y) ");
}

TEST_CASE("normalization: styles of other types and separate same-type styles are left alone") {
  CHECK(describe(parseUtf8("*a* *b* **c**").formattingRanges) == "em:0-1 em:2-3 strong:4-5 ");
}

namespace {
FormattingRange range(StyleType type, uint32_t start, uint32_t end) {
  FormattingRange r;
  r.type = type;
  r.start = start;
  r.end = end;
  return r;
}
BlockRange block(BlockType type, uint32_t start, uint32_t end, uint8_t level = 0) {
  BlockRange b;
  b.type = type;
  b.start = start;
  b.end = end;
  b.level = level;
  return b;
}
} // namespace

TEST_CASE("normalizeBlockRanges: a block spanning lines is copied onto each, at line bounds") {
  const auto result = normalizeBlockRanges(u"ab\ncd\n", {block(BlockType::H2, 0, 5, 2)});
  CHECK(describe(result) == "h2:0-2/2 h2:3-5/2 ");
}

TEST_CASE("normalizeBlockRanges: a zero-length anchor stays on its empty line") {
  const auto result = normalizeBlockRanges(u"a\n\nb", {block(BlockType::UnorderedListItem, 2, 2)});
  CHECK(describe(result) == "ul:2-2/0 ");
}

TEST_CASE("normalizeBlockRanges: a table row wins a line over every other block") {
  BlockRange row = block(BlockType::TableRow, 0, 3);
  row.alignments = u"lr";
  for (BlockType other : {BlockType::CodeBlock, BlockType::UnorderedListItem, BlockType::H1, BlockType::Blockquote}) {
    CHECK(describe(normalizeBlockRanges(u"a\tb", {block(other, 0, 3), row})) == "row:0-3/0(lr) ");
    CHECK(describe(normalizeBlockRanges(u"a\tb", {row, block(other, 0, 3)})) == "row:0-3/0(lr) ");
  }
}

TEST_CASE("normalizeBlockRanges: a code block wins a line over every other block") {
  const auto result = normalizeBlockRanges(u"ab", {block(BlockType::OrderedListItem, 0, 2),
                                                   block(BlockType::CodeBlock, 0, 2), block(BlockType::H1, 0, 2, 1)});
  CHECK(describe(result) == "code:0-2/0 ");
}

TEST_CASE("normalizeBlockRanges: a list item wins over a heading over a quote over a paragraph on one line") {
  const auto result = normalizeBlockRanges(
      u"ab", {block(BlockType::Paragraph, 0, 2), block(BlockType::Blockquote, 0, 2), block(BlockType::H1, 0, 2, 1),
              block(BlockType::OrderedListItem, 0, 2), block(BlockType::H3, 0, 2, 3)});
  CHECK(describe(result) == "ol:0-2/0 ");
  CHECK(describe(normalizeBlockRanges(u"ab", {block(BlockType::Blockquote, 0, 2), block(BlockType::H2, 0, 2, 2)})) ==
        "h2:0-2/2 ");
  CHECK(describe(normalizeBlockRanges(
            u"ab", {block(BlockType::Paragraph, 0, 2), block(BlockType::Blockquote, 0, 2)})) == "quote:0-2/0 ");
  CHECK(describe(normalizeBlockRanges(u"ab", {block(BlockType::Admonition, 0, 2, 3), block(BlockType::H2, 0, 2, 2)})) ==
        "h2:0-2/2 ");
  CHECK(describe(normalizeBlockRanges(
            u"ab", {block(BlockType::Paragraph, 0, 2), block(BlockType::Admonition, 0, 2, 3)})) == "admonition:0-2/3 ");
}

TEST_CASE("normalizeFormattingRanges: merges overlapping and touching same-type ranges, sorted by start") {
  const auto result = normalizeFormattingRanges({range(StyleType::Strong, 4, 7), range(StyleType::Em, 1, 2),
                                                 range(StyleType::Strong, 0, 4), range(StyleType::Strong, 6, 9),
                                                 range(StyleType::Strong, 11, 12)});
  CHECK(describe(result) == "strong:0-9 em:1-2 strong:11-12 ");
}

TEST_CASE("normalizeFormattingRanges: empty ranges are dropped") {
  CHECK(normalizeFormattingRanges({range(StyleType::Em, 3, 3)}).empty());
}

TEST_CASE("normalizeListMetadata: depths clamp to one below the adjacent item, ordinals count the run") {
  std::vector<BlockRange> blocks = {
      block(BlockType::OrderedListItem, 0, 1, 3), // starts a run: depth 0
      block(BlockType::OrderedListItem, 2, 3, 0), block(BlockType::UnorderedListItem, 4, 5, 4),
      block(BlockType::OrderedListItem, 7, 8, 1), // a gap: a new run, depth 0
  };
  normalizeListMetadata(blocks);
  CHECK(describe(blocks) == "ol:0-1/0 ol:2-3/0 ul:4-5/1 ol:7-8/0 ");
  CHECK(blocks[0].ordinal == 1);
  CHECK(blocks[1].ordinal == 2);
  CHECK(blocks[3].ordinal == 1);
}
