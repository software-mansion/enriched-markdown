#include "FixtureFile.hpp"
#include "InputInternal.hpp"
#include "TestSupport.hpp"
#include "doctest/doctest.h"
#include <memory>
#include <sstream>

using namespace TestSupport;
using Markdown::MarkdownASTNode;
using Markdown::NodeType;

namespace {

FormattingRange range(StyleType type, uint32_t start, uint32_t end, std::u16string url = {}) {
  FormattingRange r;
  r.type = type;
  r.start = start;
  r.end = end;
  r.url = std::move(url);
  return r;
}

FormattingRange image(uint32_t at, std::u16string url, std::u16string alt) {
  FormattingRange r = range(StyleType::Image, at, at + 1, std::move(url));
  r.alt = std::move(alt);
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

std::string describe(const std::vector<FormattingRange> &ranges) {
  static const char *const names[] = {"strong", "em", "underline", "strikethrough", "link", "spoiler", "image"};
  std::ostringstream out;
  for (const FormattingRange &r : ranges) {
    out << names[static_cast<int>(r.type)] << ":" << r.start << "-" << r.end;
    if (r.type == StyleType::Image) {
      out << "(" << Markdown::toUtf8(r.url) << "|" << Markdown::toUtf8(r.alt) << ")";
    } else if (!r.url.empty()) {
      out << "(" << Markdown::toUtf8(r.url) << ")";
    }
    out << " ";
  }
  return out.str();
}

std::string rangesOf(std::u16string_view markdown) {
  return describe(parse(markdown, kWithImages).formattingRanges);
}

std::u16string textOf(std::u16string_view markdown) {
  return parse(markdown, kWithImages).plainText;
}

} // namespace

TEST_CASE("images: fixtures settle in one round trip") {
  for (const auto &fixture : FixtureFile::load("images.json")) {
    const std::u16string &expected = fixture.back();
    INFO("markdown: " << show(fixture[0]));
    CHECK(show(roundTrip(fixture[0], kWithImages)) == show(expected));
    CHECK(show(roundTrip(expected, kWithImages)) == show(expected));
  }
}

TEST_CASE("images: an image loads as one placeholder under a range with its url and alt") {
  CHECK(show(textOf(u"see ![a cat](https://x.dev/cat.png) here")) == show(u"see ￼ here"));
  CHECK(rangesOf(u"see ![a cat](https://x.dev/cat.png) here") == "image:4-5(https://x.dev/cat.png|a cat) ");
  CHECK(rangesOf(u"![](u)") == "image:0-1(u|) ");
  CHECK(rangesOf(u"![a]()") == "image:0-1(|a) ");
  CHECK(rangesOf(u"![a](<u v> \"title\")") == "image:0-1(u v|a) ");
  CHECK(rangesOf(u"![a][r]\n\n[r]: https://x.dev/i.png") == "image:0-1(https://x.dev/i.png|a) ");
}

TEST_CASE("images: without the option an image loads as its alt text") {
  const ParseResult parsed = parse(u"see ![a *big* cat](u) here");
  CHECK(show(parsed.plainText) == show(u"see a big cat here"));
  CHECK(describe(parsed.formattingRanges) == "em:6-9 ");
  CHECK(show(roundTrip(u"see ![a cat](u) here")) == show(u"see a cat here"));
}

TEST_CASE("images: alt text is the plain text of the description") {
  CHECK(rangesOf(u"![ a *b* `c` ](u)") == "image:0-1(u| a b c ) ");
  CHECK(rangesOf(u"![a\nb](u)") == "image:0-1(u|a b) ");
  CHECK(rangesOf(u"![a  \nb](u)") == "image:0-1(u|a b) ");
  CHECK(rangesOf(u"![a\n  b](u)") == "image:0-1(u|a b) ");
  CHECK(rangesOf(u"![a ![b](v) c](u)") == "image:0-1(u|a b c) ");
  CHECK(rangesOf(u"![a [b](v) c](u)") == "image:0-1(u|a b c) ");
  CHECK(rangesOf(u"![a\\]b &amp; \\&amp; \\*c\\*](u)") == "image:0-1(u|a]b & &amp; *c*) ");
}

TEST_CASE("images: adjacent images stay separate, also with one url") {
  CHECK(show(textOf(u"![a](u)![b](u)")) == show(u"￼￼"));
  CHECK(rangesOf(u"![a](u)![b](u)") == "image:0-1(u|a) image:1-2(u|b) ");
}

TEST_CASE("images: styles and links around an image cover its placeholder") {
  CHECK(rangesOf(u"[**![a](i)**](l)") == "image:0-1(i|a) strong:0-1 link:0-1(l) ");
  CHECK(rangesOf(u"x **a ![a](u)** y") == "strong:2-5 image:4-5(u|a) ");
}

TEST_CASE("images: an image below a list item is a paragraph, or continues the item") {
  for (const std::u16string markdown :
       {u"- a\n\n![x](u)", u"- a\n\n![  x](u)", u"- a\n\n  ![x](u)", u"- a\n  ![x](u)"}) {
    CHECK(show(roundTrip(markdown, kWithImages)) == show(markdown));
  }
  CHECK(show(roundTrip(u"- a\n![  x](u)", kWithImages)) == show(u"- a\n  ![  x](u)"));
  CHECK(rangesOf(u"- a\n![x](u)") == "image:4-5(u|x) ");
}

TEST_CASE("images: a placeholder typed as text has no range") {
  CHECK(show(textOf(u"x￼y")) == show(u"x￼y"));
  CHECK(rangesOf(u"x￼y") == "");
  CHECK(show(serialize(u"x￼y", {}, {})) == show(u"x￼y"));
}

TEST_CASE("images: alt text nested too deep fails the walk") {
  auto leaf = std::make_shared<MarkdownASTNode>(NodeType::Text);
  leaf->content = "a";
  std::shared_ptr<MarkdownASTNode> inner = leaf;
  for (int i = 0; i < 600; i++) {
    auto wrapper = std::make_shared<MarkdownASTNode>(NodeType::Emphasis);
    wrapper->children = {inner};
    inner = wrapper;
  }
  auto picture = std::make_shared<MarkdownASTNode>(NodeType::Image);
  picture->children = {inner};
  auto document = std::make_shared<MarkdownASTNode>(NodeType::Document);
  document->children = {picture};
  ParseResult result;
  CHECK_FALSE(parseResultFromAst(*document, result, kWithImages));
}

TEST_CASE("images: an image range is written in place of its placeholder") {
  CHECK(show(serialize(u"see ￼ here", {image(4, u"https://x.dev/cat.png", u"a cat")}, {})) ==
        show(u"see ![a cat](https://x.dev/cat.png) here"));
  CHECK(show(serialize(u"￼", {image(0, u"", u"")}, {})) == show(u"![]()"));
  CHECK(show(serialize(u"￼￼", {image(0, u"u", u"a"), image(1, u"u", u"b")}, {})) == show(u"![a](u)![b](u)"));
}

TEST_CASE("images: an image range that is not exactly one placeholder is ignored") {
  CHECK(show(serialize(u"abc", {image(1, u"u", u"a")}, {})) == show(u"abc"));
  CHECK(show(serialize(u"￼￼", {range(StyleType::Image, 0, 2, u"u")}, {})) == show(u"￼￼"));
  CHECK(show(serialize(u"a￼", {range(StyleType::Image, 1, 5, u"u")}, {})) == show(u"a￼"));
  CHECK(show(serialize(u"a", {image(7, u"u", u"a")}, {})) == show(u"a"));
}

TEST_CASE("images: two image ranges on one placeholder leave one placeholder") {
  const std::u16string markdown = serialize(u"￼", {image(0, u"u", u"a"), image(0, u"v", u"b")}, {});
  CHECK(show(textOf(markdown)) == show(u"￼"));
}

TEST_CASE("images: alt text and urls are escaped and come back as given") {
  const std::u16string_view alts[] = {u"",       u"a cat", u" a ",     u"a]b",    u"[a](b)", u"*a* _b_ ~~c~~ ||d||",
                                      u"`code`", u"a\\",   u"\\[",     u"&amp;",  u"a & b",  u"<b>",
                                      u"# a #",  u"- a",   u"![x](y)", u"日本 😀", u"x￼y",    u"!"};
  const std::u16string_view urls[] = {u"",   u"https://x.dev/i.png",       u"a b", u"a(b", u"a)b", u"a\\", u"x<y>z",
                                      u"<a", u"https://x.dev/?a=1&amp;b=2"};
  for (std::u16string_view alt : alts) {
    for (std::u16string_view url : urls) {
      const std::u16string markdown = serialize(u"a ￼ b", {image(2, std::u16string(url), std::u16string(alt))}, {});
      INFO("markdown: " << show(markdown));
      const ParseResult parsed = parse(markdown, kWithImages);
      CHECK(show(parsed.plainText) == show(u"a ￼ b"));
      REQUIRE(parsed.formattingRanges.size() == 1);
      CHECK(parsed.formattingRanges[0].type == StyleType::Image);
      CHECK(parsed.formattingRanges[0].start == 2);
      CHECK(parsed.formattingRanges[0].end == 3);
      CHECK(show(parsed.formattingRanges[0].alt) == show(alt));
      CHECK(show(parsed.formattingRanges[0].url) == show(url));
    }
  }
}

TEST_CASE("images: a line ending in alt text is written as a space") {
  CHECK(show(serialize(u"￼", {image(0, u"u", u"a\nb\r\nc")}, {})) == show(u"![a b  c](u)"));
  CHECK(show(serialize(u"￼\n￼", {image(0, u"u", u"a\n- b"), image(2, u"v", u"c")},
                       {block(BlockType::UnorderedListItem, 0, 1), block(BlockType::UnorderedListItem, 2, 3)})) ==
        show(u"- ![a - b](u)\n- ![c](v)"));
}

TEST_CASE("images: a style next to an image flanks against punctuation") {
  CHECK(show(serialize(u"x￼", {range(StyleType::Strong, 1, 2), image(1, u"u", u"a")}, {})) == show(u"x![a](u)"));
  CHECK(show(serialize(u"￼x", {range(StyleType::Strong, 0, 1), image(0, u"u", u"a")}, {})) == show(u"![a](u)x"));
  CHECK(show(serialize(u"￼", {range(StyleType::Strong, 0, 1), image(0, u"u", u"a")}, {})) == show(u"**![a](u)**"));
  CHECK(show(serialize(u"x￼y", {range(StyleType::Strong, 0, 1), image(1, u"u", u"a"), range(StyleType::Em, 2, 3)},
                       {})) == show(u"**x**![a](u)*y*"));
  CHECK(show(serialize(u"x￼y",
                       {range(StyleType::Underline, 0, 1), image(1, u"u", u"a"), range(StyleType::Strikethrough, 2, 3)},
                       {})) == show(u"_x_![a](u)~~y~~"));
}

TEST_CASE("images: styles covering an image nest around it") {
  const std::vector<FormattingRange> ranges = {image(2, u"i", u"a"), range(StyleType::Strong, 0, 5),
                                               range(StyleType::Link, 2, 3, u"l"), range(StyleType::Spoiler, 2, 3)};
  CHECK(show(serialize(u"x ￼ y", ranges, {})) == show(u"**x [||![a](i)||](l) y**"));
  CHECK(show(serialize(u"ab ￼ cd", {range(StyleType::Strong, 0, 4), range(StyleType::Em, 3, 7), image(3, u"u", u"a")},
                       {})) == show(u"**ab *![a](u)*** *cd*"));
}

TEST_CASE("images: a \"!\" before an image stays, before a link around an image it is escaped") {
  CHECK(show(serialize(u"!￼", {image(1, u"u", u"a")}, {})) == show(u"!![a](u)"));
  CHECK(show(serialize(u"!￼", {image(1, u"i", u"a"), range(StyleType::Link, 1, 2, u"l")}, {})) ==
        show(u"\\![![a](i)](l)"));
}

TEST_CASE("images: a line holding only an image keeps its block") {
  const std::u16string_view text = u"￼\n￼\n￼\n￼";
  const std::vector<FormattingRange> ranges = {image(0, u"a", u""), image(2, u"b", u""), image(4, u"c", u""),
                                               image(6, u"d", u"")};
  const std::vector<BlockRange> blocks = {block(BlockType::H2, 0, 1, 2), block(BlockType::UnorderedListItem, 2, 3),
                                          block(BlockType::OrderedListItem, 4, 5), block(BlockType::Blockquote, 6, 7)};
  const std::u16string markdown = serialize(text, ranges, blocks);
  CHECK(show(markdown) == show(u"## ![](a)\n- ![](b)\n1. ![](c)\n> ![](d)"));
  const ParseResult parsed = parse(markdown, kWithImages);
  CHECK(show(parsed.plainText) == show(text));
  CHECK(describe(parsed.formattingRanges) == "image:0-1(a|) image:2-3(b|) image:4-5(c|) image:6-7(d|) ");
  REQUIRE(parsed.blockRanges.size() == 4);
  CHECK(parsed.blockRanges[0].type == BlockType::H2);
  CHECK(parsed.blockRanges[3].type == BlockType::Blockquote);
}
