// Export, over hand-built models.
#include "InputInternal.hpp"
#include "doctest/doctest.h"

using namespace Markdown::Input;

namespace {

FormattingRange range(StyleType type, uint32_t start, uint32_t end, std::u16string url = {}) {
  FormattingRange r;
  r.type = type;
  r.start = start;
  r.end = end;
  r.url = std::move(url);
  return r;
}

BlockRange block(BlockType type, uint32_t start, uint32_t end, uint8_t level = 0, uint32_t ordinal = 1) {
  BlockRange b;
  b.type = type;
  b.start = start;
  b.end = end;
  b.level = level;
  b.ordinal = ordinal;
  return b;
}

BlockRange task(uint32_t start, uint32_t end, bool checked = false, uint8_t level = 0) {
  BlockRange b = block(BlockType::TaskListItem, start, end, level);
  b.checked = checked;
  return b;
}

BlockRange code(uint32_t start, uint32_t end, std::u16string language = {}) {
  BlockRange b = block(BlockType::CodeBlock, start, end);
  b.language = std::move(language);
  return b;
}

BlockRange row(uint32_t start, uint32_t end, std::u16string alignments = {}) {
  BlockRange b = block(BlockType::TableRow, start, end);
  b.alignments = std::move(alignments);
  return b;
}

std::u16string inlineOf(std::u16string_view text, const std::vector<FormattingRange> &ranges) {
  return serializeInline(text, ranges);
}

constexpr StyleType Strong = StyleType::Strong;
constexpr StyleType Em = StyleType::Em;
constexpr StyleType Underline = StyleType::Underline;
constexpr StyleType Strike = StyleType::Strikethrough;
constexpr StyleType Link = StyleType::Link;
constexpr StyleType Spoiler = StyleType::Spoiler;

} // namespace

TEST_CASE("inline: each style wraps in its dialect delimiters") {
  const std::u16string_view text = u"The world is big";
  CHECK(inlineOf(text, {range(Strong, 4, 9)}) == u"The **world** is big");
  CHECK(inlineOf(text, {range(Em, 4, 9)}) == u"The *world* is big");
  CHECK(inlineOf(text, {range(Underline, 4, 9)}) == u"The _world_ is big");
  CHECK(inlineOf(text, {range(Strike, 4, 9)}) == u"The ~~world~~ is big");
  CHECK(inlineOf(text, {range(Spoiler, 4, 9)}) == u"The ||world|| is big");
  CHECK(inlineOf(text, {range(Link, 4, 9, u"https://a.example")}) == u"The [world](https://a.example) is big");
}

TEST_CASE("inline: links and spoilers go outside font styles over the same text") {
  const std::u16string_view text = u"The world is big";
  CHECK(inlineOf(text, {range(Spoiler, 4, 9), range(Em, 4, 9)}) == u"The ||*world*|| is big");
  CHECK(inlineOf(text, {range(Link, 4, 9, u"https://a.example"), range(Strong, 4, 9)}) ==
        u"The [**world**](https://a.example) is big");
}

TEST_CASE("inline: nesting follows containment, whatever the types") {
  CHECK(inlineOf(u"click here", {range(Link, 0, 10, u"u"), range(Strong, 6, 10)}) == u"[click **here**](u)");
  CHECK(inlineOf(u"click here", {range(Strong, 0, 5), range(Link, 0, 10, u"u")}) == u"[**click** here](u)");
  CHECK(inlineOf(u"a b", {range(Spoiler, 0, 3), range(Strong, 0, 1)}) == u"||**a** b||");
}

TEST_CASE("inline: a range crossing another closes and reopens") {
  // Bold "ab cd", italic "cd ef": bold ends inside italic.
  CHECK(inlineOf(u"ab cd ef", {range(Strong, 0, 5), range(Em, 3, 8)}) == u"**ab *cd*** *ef*");
  // The reopened italic skips the space, where it could not open.
  CHECK(inlineOf(u"ab cd ef", {range(Em, 0, 5), range(Strong, 3, 8)}) == u"*ab **cd*** **ef**");
  CHECK(inlineOf(u"ab cd", {range(Link, 0, 2, u"u"), range(Em, 0, 5)}) == u"*[ab](u) cd*");
}

TEST_CASE("inline: delimiters are trimmed to hug non-whitespace content") {
  CHECK(inlineOf(u"The world is big", {range(Strong, 3, 10)}) == u"The **world** is big");
  CHECK(inlineOf(u"a b", {range(Strong, 1, 2)}) == u"a b");
}

TEST_CASE("inline: a range closes before the next opens at a shared boundary") {
  CHECK(inlineOf(u"ab", {range(Strong, 0, 1), range(Underline, 1, 2)}) == u"**a**_b_");
}

TEST_CASE("inline: a range closes and reopens on each line it covers") {
  CHECK(inlineOf(u"foo\nbar", {range(Strong, 0, 7)}) == u"**foo**\n**bar**");
  CHECK(inlineOf(u"foo\n\nbar", {range(Em, 0, 8)}) == u"*foo*\n\n*bar*");
  CHECK(inlineOf(u"foo\nbar", {range(Link, 0, 7, u"https://a.example")}) ==
        u"[foo](https://a.example)\n[bar](https://a.example)");
}

TEST_CASE("inline: a \"!\" right before a link is escaped") {
  CHECK(inlineOf(u"Wow!docs", {range(Link, 4, 8, u"u")}) == u"Wow\\![docs](u)");
  // A literal backslash before the "!" stays escaped on its own.
  CHECK(inlineOf(u"Wo\\!docs", {range(Link, 4, 8, u"u")}) == u"Wo\\\\\\![docs](u)");
}

TEST_CASE("inline: a \"!\" is left alone when anything is written between it and the link") {
  CHECK(inlineOf(u"Wow! docs", {range(Link, 5, 9, u"u")}) == u"Wow! [docs](u)");
  // A delimiter closing at the link start lands between the two.
  CHECK(inlineOf(u"Wow!docs", {range(Strong, 0, 4), range(Link, 4, 8, u"u")}) == u"**Wow!**[docs](u)");
  // So does one opening there outside the link.
  CHECK(inlineOf(u"Wow!docs", {range(Strong, 4, 8), range(Link, 4, 6, u"u")}) == u"Wow!**[do](u)cs**");
}

TEST_CASE("inline: bold and italic meeting inside a word are one delimiter run") {
  CHECK(inlineOf(u"abcd", {range(Strong, 0, 1), range(Em, 0, 1)}) == u"***a***bcd");
  CHECK(inlineOf(u"abcd", {range(Strong, 0, 2), range(Em, 1, 2)}) == u"**a*b***cd");
  CHECK(inlineOf(u"abcd", {range(Strong, 1, 3), range(Em, 1, 3)}) == u"a***bc***d");
}

TEST_CASE("inline: a delimiter of another kind is punctuation, and an unreadable style is dropped") {
  CHECK(inlineOf(u"abcd", {range(Strong, 0, 2), range(Strike, 0, 2)}) == u"abcd");
  // Underline and strikethrough do not work inside a word.
  CHECK(inlineOf(u"abcd", {range(Underline, 0, 2)}) == u"abcd");
  CHECK(inlineOf(u"ab cd", {range(Underline, 3, 5)}) == u"ab _cd_");
}

TEST_CASE("inline: flanking uses Unicode whitespace and punctuation") {
  // "**" after an ideographic comma: punctuation before, CJK letter after.
  CHECK(inlineOf(u"、日本", {range(Strong, 1, 3)}) == u"、**日本**");
  // A closing "**" after punctuation and before a letter cannot close.
  CHECK(inlineOf(u"「引用」です", {range(Strong, 0, 4)}) == u"「引用」です");
  // An emoji counts as punctuation next to "**".
  CHECK(inlineOf(u"a\U0001F600b", {range(Strong, 1, 3)}) == u"a\U0001F600b");
  CHECK(inlineOf(u"a \U0001F600b", {range(Strong, 2, 4)}) == u"a \U0001F600b");
  CHECK(inlineOf(u"a \U0001F600 b", {range(Strong, 2, 4)}) == u"a **\U0001F600** b");
  // No-break and ideographic spaces are whitespace: trimmed, and not flanking.
  CHECK(inlineOf(u" ab　", {range(Strong, 0, 4)}) == u" **ab**　");
}

TEST_CASE("inline: a link destination that would end early is wrapped") {
  const auto link = [](std::u16string url) { return inlineOf(u"docs", {range(Link, 0, 4, std::move(url))}); };
  CHECK(link(u"https://a.example/a b") == u"[docs](<https://a.example/a b>)");
  CHECK(link(u"https://a.example/a(b") == u"[docs](<https://a.example/a(b>)");
  // Balanced parens parse fine bare, so they stay bare.
  CHECK(link(u"https://a.example/a(b)c") == u"[docs](https://a.example/a(b)c)");
  CHECK(link(u"a<b>c d") == u"[docs](<a\\<b\\>c d>)");
}

TEST_CASE("inline: a backslash in a link destination is doubled in both forms") {
  const auto link = [](std::u16string url) { return inlineOf(u"docs", {range(Link, 0, 4, std::move(url))}); };
  CHECK(link(u"https://a.example/a b\\") == u"[docs](<https://a.example/a b\\\\>)");
  CHECK(link(u"https://a.example/a\\*b") == u"[docs](https://a.example/a\\\\*b)");
}

TEST_CASE("inline: a link destination starting with \"<\" is wrapped") {
  const auto link = [](std::u16string url) { return inlineOf(u"docs", {range(Link, 0, 4, std::move(url))}); };
  CHECK(link(u"<foo>") == u"[docs](<\\<foo\\>>)");
  CHECK(link(u"<foo") == u"[docs](<\\<foo>)");
  // Anywhere else a "<" is fine bare.
  CHECK(link(u"a<b") == u"[docs](a<b)");
}

TEST_CASE("inline: an \"&\" that starts an entity in a link destination is escaped") {
  const auto link = [](std::u16string url) { return inlineOf(u"docs", {range(Link, 0, 4, std::move(url))}); };
  CHECK(link(u"https://x.dev/?q=&copy;") == u"[docs](https://x.dev/?q=\\&copy;)");
  CHECK(link(u"https://x.dev/?a=1&amp;b=2") == u"[docs](https://x.dev/?a=1\\&amp;b=2)");
  CHECK(link(u"https://x.dev/?c=&#65;") == u"[docs](https://x.dev/?c=\\&#65;)");
  CHECK(link(u"https://x.dev/a b?q=&copy;") == u"[docs](<https://x.dev/a b?q=\\&copy;>)");
  // An "&" that starts no entity reads back as itself.
  CHECK(link(u"https://x.dev/?a=1&b=2") == u"[docs](https://x.dev/?a=1&b=2)");
}

TEST_CASE("inline: a line ending in a link destination is percent-encoded") {
  CHECK(inlineOf(u"docs", {range(Link, 0, 4, u"https://a.example/a\nb")}) == u"[docs](https://a.example/a%0Ab)");
  CHECK(inlineOf(u"docs", {range(Link, 0, 4, u"https://a.example/a\r\nb")}) == u"[docs](https://a.example/a%0D%0Ab)");
}

TEST_CASE("inline: plain text that would read as markup is escaped") {
  CHECK(inlineOf(u"2 ** 2 and a_b", {}) == u"2 \\*\\* 2 and a\\_b");
  CHECK(inlineOf(u"**bold * star**", {range(Strong, 0, 15)}) == u"**\\*\\*bold \\* star\\*\\***");
}

TEST_CASE("blocks: each line is prefixed with its marker") {
  const std::u16string_view text = u"Rebase\nfetch\nmerge";
  const std::vector<BlockRange> blocks = {block(BlockType::H2, 0, 6, 2), block(BlockType::OrderedListItem, 7, 12),
                                          block(BlockType::OrderedListItem, 13, 18, 0, 2)};
  CHECK(serialize(text, {}, blocks) == u"## Rebase\n1. fetch\n2. merge");
}

TEST_CASE("blocks: markers combine with inline delimiters") {
  const std::vector<BlockRange> blocks = {block(BlockType::OrderedListItem, 7, 12)};
  CHECK(serialize(u"Rebase\nfetch\nmerge", {range(Strong, 7, 12)}, blocks) == u"Rebase\n1. **fetch**\n\nmerge");
  const std::vector<BlockRange> mixed = {block(BlockType::UnorderedListItem, 0, 2), block(BlockType::H2, 3, 5, 2)};
  CHECK(serialize(u"ab\ncd", {range(Strong, 0, 5)}, mixed) == u"- **ab**\n## **cd**");
}

TEST_CASE("blocks: an empty heading anchor keeps its prefix, an empty item under text stays bare") {
  const std::u16string_view text = u"a\n\nb";
  CHECK(serialize(text, {}, {block(BlockType::H1, 2, 2, 1)}) == u"a\n# \nb");
  CHECK(serialize(text, {}, {block(BlockType::UnorderedListItem, 2, 2)}) == u"a\n\nb");
}

TEST_CASE("blocks: an empty item after an item at least as deep, a heading, an empty line or the start is marked") {
  const std::vector<BlockRange> deep = {
      block(BlockType::UnorderedListItem, 0, 1, 0), block(BlockType::UnorderedListItem, 2, 3, 1),
      block(BlockType::UnorderedListItem, 4, 4, 1), block(BlockType::UnorderedListItem, 5, 5, 0)};
  CHECK(serialize(u"a\nb\n\n", {}, deep) == u"- a\n  - b\n  - \n- ");

  const auto item = [](uint32_t at) { return block(BlockType::OrderedListItem, at, at); };
  CHECK(serialize(u"h\n", {}, {block(BlockType::H1, 0, 1, 1), item(2)}) == u"# h\n1. ");
  CHECK(serialize(u"a\n\n", {}, {item(3)}) == u"a\n\n1. ");
  CHECK(serialize(u"\nb", {}, {item(0)}) == u"1. \n\nb");
}

TEST_CASE("blocks: a quote line is marked, an empty one with a bare \">\"") {
  const std::vector<BlockRange> blocks = {block(BlockType::Blockquote, 0, 1), block(BlockType::Blockquote, 2, 2),
                                          block(BlockType::Blockquote, 3, 4)};
  CHECK(serialize(u"a\n\nb", {}, blocks) == u"> a\n>\n> b");
  CHECK(serialize(u"# a", {range(Strong, 2, 3)}, {block(BlockType::Blockquote, 0, 3)}) == u"> \\# **a**");
}

TEST_CASE("blocks: a paragraph below a quote is set off by one more empty line") {
  const BlockRange quote = block(BlockType::Blockquote, 0, 1);
  CHECK(serialize(u"a\nb", {}, {quote}) == u"> a\n\nb");
  CHECK(serialize(u"a\n\nb", {}, {quote}) == u"> a\n\n\nb");
  CHECK(serialize(u"a\n  \nb", {}, {quote}) == u"> a\n\n  \nb");
  CHECK(serialize(u"a\n", {}, {quote}) == u"> a\n");
  CHECK(serialize(u"a\nb", {}, {quote, block(BlockType::H1, 2, 3, 1)}) == u"> a\n# b");
  CHECK(serialize(u"a\n\nb", {}, {quote, block(BlockType::Blockquote, 3, 4)}) == u"> a\n\n> b");
  CHECK(serialize(u"a\nb", {}, {block(BlockType::Blockquote, 2, 3)}) == u"a\n> b");
}

TEST_CASE("blocks: an admonition starts with its type line and marks its lines like a quote") {
  const auto admonition = [](uint32_t start, uint32_t end, uint8_t kind) {
    return block(BlockType::Admonition, start, end, kind);
  };
  CHECK(serialize(u"a", {}, {admonition(0, 1, 0)}) == u"> [!NOTE]\n> a");
  CHECK(serialize(u"a", {}, {admonition(0, 1, 1)}) == u"> [!TIP]\n> a");
  CHECK(serialize(u"a", {}, {admonition(0, 1, 2)}) == u"> [!IMPORTANT]\n> a");
  CHECK(serialize(u"a", {}, {admonition(0, 1, 3)}) == u"> [!WARNING]\n> a");
  CHECK(serialize(u"a", {}, {admonition(0, 1, 4)}) == u"> [!CAUTION]\n> a");
  CHECK(serialize(u"a", {}, {admonition(0, 1, 9)}) == u"> [!NOTE]\n> a");
  CHECK(serialize(u"", {}, {admonition(0, 0, 0)}) == u"> [!NOTE]\n>");
  CHECK(serialize(u"a\n\nb", {}, {admonition(0, 1, 0), admonition(2, 2, 0), admonition(3, 4, 0)}) ==
        u"> [!NOTE]\n> a\n>\n> b");
  CHECK(serialize(u"# a", {range(Strong, 2, 3)}, {admonition(0, 3, 0)}) == u"> [!NOTE]\n> \\# **a**");
  CHECK(serialize(u"[!TIP]", {}, {admonition(0, 6, 0)}) == u"> [!NOTE]\n> \\[!TIP\\]");
  CHECK(serialize(u"[!NOTE]", {}, {block(BlockType::Blockquote, 0, 7)}) == u"> \\[!NOTE\\]");
  CHECK(serialize(u"a\nb", {}, {admonition(2, 3, 0)}) == u"a\n> [!NOTE]\n> b");
  CHECK(serialize(u"a\nb", {}, {block(BlockType::UnorderedListItem, 0, 1), admonition(2, 3, 0)}) ==
        u"- a\n> [!NOTE]\n> b");
  CHECK(serialize(u"a\nb", {}, {admonition(0, 1, 0)}) == u"> [!NOTE]\n> a\n\nb");
  CHECK(serialize(u"a\nb", {}, {admonition(0, 1, 0), block(BlockType::H1, 2, 3, 1)}) == u"> [!NOTE]\n> a\n# b");
}

TEST_CASE("blocks: quotes of different kinds are set off by one more empty line") {
  const BlockRange note = block(BlockType::Admonition, 0, 1, 0);
  const BlockRange quote = block(BlockType::Blockquote, 0, 1);
  CHECK(serialize(u"a\nb", {}, {note, block(BlockType::Admonition, 2, 3, 0)}) == u"> [!NOTE]\n> a\n> b");
  CHECK(serialize(u"a\nb", {}, {note, block(BlockType::Admonition, 2, 3, 1)}) == u"> [!NOTE]\n> a\n\n> [!TIP]\n> b");
  CHECK(serialize(u"a\nb", {}, {note, block(BlockType::Blockquote, 2, 3)}) == u"> [!NOTE]\n> a\n\n> b");
  CHECK(serialize(u"a\nb", {}, {quote, block(BlockType::Admonition, 2, 3, 0)}) == u"> a\n\n> [!NOTE]\n> b");
  CHECK(serialize(u"a\n\nb", {}, {note, block(BlockType::Admonition, 3, 4, 0)}) == u"> [!NOTE]\n> a\n\n> [!NOTE]\n> b");
  CHECK(serialize(u"a\n\nb", {}, {note, block(BlockType::Admonition, 3, 4, 1)}) ==
        u"> [!NOTE]\n> a\n\n\n> [!TIP]\n> b");
  CHECK(serialize(u"a\n\nb", {}, {note, block(BlockType::Blockquote, 3, 4)}) == u"> [!NOTE]\n> a\n\n\n> b");
  CHECK(serialize(u"a\n\nb", {}, {quote, block(BlockType::Admonition, 3, 4, 0)}) == u"> a\n\n\n> [!NOTE]\n> b");
  CHECK(serialize(u"a\nx\nb", {}, {note, code(2, 3), block(BlockType::Admonition, 4, 5, 0)}) ==
        u"> [!NOTE]\n> a\n```\nx\n```\n> [!NOTE]\n> b");
  CHECK(serialize(u"x", {}, {note, code(0, 1)}) == u"```\nx\n```");
}

TEST_CASE("blocks: a paragraph below a list is set off by one more empty line") {
  const BlockRange item = block(BlockType::UnorderedListItem, 0, 1);
  CHECK(serialize(u"a\nb", {}, {item}) == u"- a\n\nb");
  CHECK(serialize(u"a\n\nb", {}, {item}) == u"- a\n\n\nb");
  CHECK(serialize(u"a\n", {}, {item}) == u"- a\n");
  CHECK(serialize(u"a\nb\nc", {}, {item, block(BlockType::UnorderedListItem, 2, 3, 1)}) == u"- a\n  - b\n\nc");
  CHECK(serialize(u"a\nb", {}, {item, block(BlockType::H1, 2, 3, 1)}) == u"- a\n# b");
  CHECK(serialize(u"a\nb", {}, {item, block(BlockType::Blockquote, 2, 3)}) == u"- a\n> b");
  CHECK(serialize(u"a\nb", {}, {item, code(2, 3)}) == u"- a\n```\nb\n```");
}

TEST_CASE("blocks: an indented line below a list item stays in the item") {
  const BlockRange item = block(BlockType::UnorderedListItem, 0, 1);
  CHECK(serialize(u"a\n  b", {}, {item}) == u"- a\n  b");
  CHECK(serialize(u"a\n\tb", {}, {item}) == u"- a\n\tb");
  CHECK(serialize(u"a\n\n  b", {}, {item}) == u"- a\n\n  b");
  CHECK(serialize(u"a\n b", {}, {item}) == u"- a\n\n b");
  CHECK(serialize(u"a\n  b\nc", {}, {item, block(BlockType::UnorderedListItem, 6, 7)}) == u"- a\n  b\n- c");
  CHECK(serialize(u"a\n  b", {}, {block(BlockType::Blockquote, 0, 1)}) == u"> a\n\n  b");
}

TEST_CASE("blocks: an empty item right below a quote is marked") {
  const std::vector<BlockRange> blocks = {block(BlockType::Blockquote, 0, 1),
                                          block(BlockType::UnorderedListItem, 2, 2)};
  CHECK(serialize(u"a\n", {}, blocks) == u"> a\n- ");
}

TEST_CASE("blocks: a task item is written with its checkbox") {
  CHECK(serialize(u"a\nb\nc", {}, {task(0, 1), task(2, 3, true), block(BlockType::UnorderedListItem, 4, 5)}) ==
        u"- [ ] a\n- [x] b\n- c");
  CHECK(serialize(u"done", {range(Strong, 0, 4)}, {task(0, 4, true)}) == u"- [x] **done**");
}

TEST_CASE("blocks: an item below a task item is indented to the text after its dash") {
  CHECK(serialize(u"a\nb\nc", {}, {task(0, 1), task(2, 3, true, 1), block(BlockType::UnorderedListItem, 4, 5, 2)}) ==
        u"- [ ] a\n  - [x] b\n    - c");
  CHECK(serialize(u"a\nb\nc", {},
                  {block(BlockType::OrderedListItem, 0, 1), task(2, 3, false, 1),
                   block(BlockType::UnorderedListItem, 4, 5, 2)}) == u"1. a\n   - [ ] b\n     - c");
}

TEST_CASE("blocks: an empty task item keeps its checkbox, even right below a paragraph") {
  CHECK(serialize(u"", {}, {task(0, 0)}) == u"- [ ] ");
  CHECK(serialize(u"a\n", {}, {task(2, 2, true)}) == u"a\n- [x] ");
  CHECK(serialize(u"a\n", {}, {block(BlockType::UnorderedListItem, 0, 1), task(2, 2, false, 1)}) == u"- a\n  - [ ] ");
}

TEST_CASE("blocks: text that starts like a task mark is escaped") {
  CHECK(serialize(u"[ ] a", {}, {block(BlockType::UnorderedListItem, 0, 5)}) == u"- \\[ \\] a");
  CHECK(serialize(u"[x] a", {}, {task(0, 5)}) == u"- [ ] \\[x\\] a");
}

TEST_CASE("blocks: adjacent code lines go between one pair of fences") {
  CHECK(serialize(u"a\nx\n\ny\nb", {}, {code(2, 3), code(4, 4), code(5, 6)}) == u"a\n```\nx\n\ny\n```\nb");
  CHECK(serialize(u"x", {}, {code(0, 1)}) == u"```\nx\n```");
  CHECK(serialize(u"", {}, {code(0, 0)}) == u"```\n\n```");
  CHECK(serialize(u"x\n", {}, {code(0, 1), code(2, 2)}) == u"```\nx\n\n```");
  CHECK(serialize(u"x\n\ny", {}, {code(0, 1), code(3, 4)}) == u"```\nx\n```\n\n```\ny\n```");
}

TEST_CASE("blocks: a code block is fenced off from the blocks around it") {
  const std::vector<BlockRange> blocks = {block(BlockType::Blockquote, 0, 1), code(2, 3),
                                          block(BlockType::UnorderedListItem, 4, 4)};
  CHECK(serialize(u"a\nx\n", {}, blocks) == u"> a\n```\nx\n```\n- ");
  CHECK(serialize(u"a\nx\nb", {}, {block(BlockType::H1, 0, 1, 1), code(2, 3), block(BlockType::H2, 4, 5, 2)}) ==
        u"# a\n```\nx\n```\n## b");
}

TEST_CASE("blocks: the text of a code line is written as it is") {
  const std::u16string_view text = u"# *a* [b] \\ &amp;\n  - c\nd";
  CHECK(serialize(text, {range(Strong, 0, 25), range(Link, 2, 5, u"u")}, {code(0, 17), code(18, 23)}) ==
        u"```\n# *a* [b] \\ &amp;\n  - c\n```\n**d**");
}

TEST_CASE("blocks: an image on a code line is written as its markdown") {
  FormattingRange image = range(StyleType::Image, 1, 2, u"u");
  image.alt = u"a]";
  const std::u16string markdown = serialize(u"x\uFFFCy", {image, range(Strong, 0, 3)}, {code(0, 3)});
  CHECK(markdown == u"```\nx![a\\]](u)y\n```");
  CHECK(parse(markdown, {true}).plainText == u"x![a\\]](u)y");
}

TEST_CASE("blocks: a fence is longer than any run of backticks starting a line of its code") {
  CHECK(serialize(u"```\nx\n  ````", {}, {code(0, 3), code(4, 5), code(6, 12)}) == u"`````\n```\nx\n  ````\n`````");
  CHECK(serialize(u"a ````", {}, {code(0, 6)}) == u"```\na ````\n```");
}

TEST_CASE("blocks: a code block takes the first language set on its lines") {
  CHECK(serialize(u"x\ny", {}, {code(0, 1, u"js"), code(2, 3)}) == u"```js\nx\ny\n```");
  CHECK(serialize(u"x\ny", {}, {code(0, 1), code(2, 3, u"py")}) == u"```py\nx\ny\n```");
  CHECK(serialize(u"x\ny", {}, {code(0, 1, u"js"), code(2, 3, u"py")}) == u"```js\nx\ny\n```");
}

TEST_CASE("blocks: a language is written as one word that reads back") {
  CHECK(serialize(u"x", {}, {code(0, 1, u"c++")}) == u"```c++\nx\n```");
  CHECK(serialize(u"x", {}, {code(0, 1, u"a b\n`c`")}) == u"```abc\nx\n```");
  CHECK(serialize(u"x", {}, {code(0, 1, u"a\\b&amp;c&d")}) == u"```a\\\\b\\&amp;c&d\nx\n```");
}

TEST_CASE("blocks: a code block wins the line it shares with another block") {
  CHECK(serialize(u"x", {}, {block(BlockType::Blockquote, 0, 1), code(0, 1)}) == u"```\nx\n```");
  CHECK(serialize(u"x", {}, {code(0, 1), block(BlockType::UnorderedListItem, 0, 1)}) == u"```\nx\n```");
}

TEST_CASE("blocks: adjacent table rows are one table, with the delimiter row under the first") {
  CHECK(serialize(u"a\tb\n1\t2", {}, {row(0, 3), row(4, 7)}) == u"| a | b |\n| --- | --- |\n| 1 | 2 |");
  CHECK(serialize(u"a", {}, {row(0, 1)}) == u"| a |\n| --- |");
}

TEST_CASE("blocks: a table's alignments are written in its delimiter row") {
  CHECK(serialize(u"a\tb\tc\td", {}, {row(0, 7, u"lcr-")}) == u"| a | b | c | d |\n| :-- | :-: | --: | --- |");
  // Too few are filled up, an unknown one is none.
  CHECK(serialize(u"a\tb\tc", {}, {row(0, 5, u"r?")}) == u"| a | b | c |\n| --: | --- | --- |");
}

TEST_CASE("blocks: a table takes the first alignments set on its rows") {
  CHECK(serialize(u"a\n1\n2", {}, {row(0, 1), row(2, 3, u"c"), row(4, 5, u"r")}) == u"| a |\n| :-: |\n| 1 |\n| 2 |");
}

TEST_CASE("blocks: every row gets as many cells as the widest") {
  CHECK(serialize(u"a\n1\t2\t3\n4\t5", {}, {row(0, 1), row(2, 7), row(8, 11)}) ==
        u"| a |  |  |\n| --- | --- | --- |\n| 1 | 2 | 3 |\n| 4 | 5 |  |");
}

TEST_CASE("blocks: an empty cell and an empty row are written") {
  CHECK(serialize(u"\t\n\t", {}, {row(0, 1), row(2, 3)}) == u"|  |  |\n| --- | --- |\n|  |  |");
  CHECK(serialize(u"a\n", {}, {row(0, 1), row(2, 2)}) == u"| a |\n| --- |\n|  |");
  CHECK(serialize(u"", {}, {row(0, 0)}) == u"|  |\n| --- |");
}

TEST_CASE("blocks: a blank line goes between a table and the text next to it") {
  CHECK(serialize(u"x\na\ny", {}, {row(2, 3)}) == u"x\n\n| a |\n| --- |\n\ny");
  CHECK(serialize(u"x\n\na\n\ny", {}, {row(3, 4)}) == u"x\n\n\n| a |\n| --- |\n\n\ny");
  CHECK(serialize(u"x\na", {}, {block(BlockType::UnorderedListItem, 0, 1), row(2, 3)}) == u"- x\n\n| a |\n| --- |");
  // An empty item is not a blank line.
  CHECK(serialize(u"\na\n", {}, {block(BlockType::Blockquote, 0, 0), row(1, 2), block(BlockType::H1, 3, 3)}) ==
        u">\n\n| a |\n| --- |\n\n# ");
}

TEST_CASE("blocks: two tables keep the empty lines between them as they are") {
  CHECK(serialize(u"a\n\nb", {}, {row(0, 1), row(3, 4)}) == u"| a |\n| --- |\n\n| b |\n| --- |");
}

TEST_CASE("blocks: a table under a code block follows its closing fence") {
  CHECK(serialize(u"c\na\nd", {}, {code(0, 1), row(2, 3), code(4, 5)}) ==
        u"```\nc\n```\n\n| a |\n| --- |\n\n```\nd\n```");
}

TEST_CASE("blocks: a style over two cells is written in each") {
  CHECK(serialize(u"a\tb c", {range(Strong, 0, 5)}, {row(0, 5)}) == u"| **a** | **b c** |\n| --- | --- |");
  CHECK(serialize(u"a \t b", {range(Em, 0, 5)}, {row(0, 5)}) == u"| *a*  |  *b* |\n| --- | --- |");
}

TEST_CASE("blocks: a pipe in a cell is escaped, also in a link's url") {
  CHECK(serialize(u"a|b\tc", {range(Link, 4, 5, u"x|y")}, {row(0, 5)}) == u"| a\\|b | [c](x\\|y) |\n| --- | --- |");
  CHECK(serialize(u"c", {range(Link, 0, 1, u"x\\|y")}, {row(0, 1)}) == u"| [c](x\\\\\\|y) |\n| --- |");
  // Outside a table a url keeps its pipe.
  CHECK(serialize(u"c", {range(Link, 0, 1, u"x|y")}, {block(BlockType::H1, 0, 1)}) == u"# [c](x|y)");
}

TEST_CASE("blocks: a table row wins the line it shares with another block") {
  CHECK(serialize(u"a", {}, {block(BlockType::UnorderedListItem, 0, 1), row(0, 1)}) == u"| a |\n| --- |");
  CHECK(serialize(u"a", {}, {row(0, 1), block(BlockType::Blockquote, 0, 1)}) == u"| a |\n| --- |");
}

TEST_CASE("blocks: a first child is left bare when its parent has text") {
  // "- a\n  -" makes "a" a setext heading inside the item.
  const std::vector<BlockRange> blocks = {block(BlockType::UnorderedListItem, 0, 1, 0),
                                          block(BlockType::UnorderedListItem, 2, 2, 1),
                                          block(BlockType::UnorderedListItem, 3, 4, 1)};
  CHECK(serialize(u"a\n\nc", {}, blocks) == u"- a\n\n  - c");
}

TEST_CASE("blocks: a link url carrying a line ending keeps the block prefixes") {
  const std::vector<BlockRange> blocks = {block(BlockType::H1, 0, 6, 1), block(BlockType::UnorderedListItem, 7, 12)};
  CHECK(serialize(u"Rebase\nfetch\nmerge", {range(Link, 7, 12, u"https://a.example/a\nb")}, blocks) ==
        u"# Rebase\n- [fetch](https://a.example/a%0Ab)\n\nmerge");
}

TEST_CASE("blocks: a nested item indents to its parent's marker width") {
  const auto nested = [](uint32_t ordinal) {
    return serialize(
        u"a\nb", {},
        {block(BlockType::OrderedListItem, 0, 1, 0, ordinal), block(BlockType::UnorderedListItem, 2, 3, 1)});
  };
  // Three spaces clear "1. " but not "10. ", which would de-nest the child.
  CHECK(nested(1) == u"1. a\n   - b");
  CHECK(nested(10) == u"10. a\n    - b");
}

TEST_CASE("blocks: blocks handed over out of order still get every marker") {
  const std::vector<BlockRange> blocks = {block(BlockType::H1, 13, 18, 1), block(BlockType::UnorderedListItem, 7, 12),
                                          block(BlockType::H3, 0, 6, 3)};
  CHECK(serialize(u"Rebase\nfetch\nmerge", {}, blocks) == u"### Rebase\n- fetch\n# merge");
}

TEST_CASE("blocks: the trailing empty line after a final newline can be anchored") {
  CHECK(serialize(u"a\n", {}, {block(BlockType::H1, 2, 2, 1)}) == u"a\n# ");
}

TEST_CASE("blocks: ranges past the text are clamped, not read out of bounds") {
  CHECK(serialize(u"ab", {range(Strong, 1, 99)}, {block(BlockType::H1, 0, 99, 1)}) == u"# a**b**");
  CHECK(serialize(u"", {range(Strong, 0, 4)}, {}) == u"");
  CHECK(serialize(u"ab", {range(Strong, 5, 9)}, {block(BlockType::UnorderedListItem, 7, 9)}) == u"ab");
}

TEST_CASE("markdownLinePrefix: heading, bullet and numbered markers") {
  CHECK(markdownLinePrefix(block(BlockType::H3, 0, 5, 3)) == u"### ");
  CHECK(markdownLinePrefix(block(BlockType::Paragraph, 0, 5)).empty());
  CHECK(markdownLinePrefix(block(BlockType::UnorderedListItem, 0, 5, 1)) == u"   - ");
  CHECK(markdownLinePrefix(block(BlockType::OrderedListItem, 0, 5, 2, 3)) == u"      3. ");
  CHECK(markdownLinePrefix(block(BlockType::OrderedListItem, 0, 5, 1, 12), 4) == u"    12. ");
  CHECK(markdownLinePrefix(block(BlockType::Blockquote, 0, 5)) == u"> ");
  CHECK(markdownLinePrefix(block(BlockType::Admonition, 0, 5, 2)) == u"> ");
  CHECK(markdownLinePrefix(block(BlockType::CodeBlock, 0, 5)).empty());
  CHECK(markdownLinePrefix(task(0, 5)) == u"- [ ] ");
  CHECK(markdownLinePrefix(task(0, 5, true, 1)) == u"   - [x] ");
  CHECK(markdownLinePrefix(task(0, 5, false, 1), 2) == u"  - [ ] ");
}

TEST_CASE("markdownLinePrefix: a table row opens its first cell") {
  CHECK(markdownLinePrefix(row(0, 1)) == u"| ");
}

TEST_CASE("markdownLinePrefix: a heading's level comes from its type") {
  CHECK(markdownLinePrefix(block(BlockType::H3, 0, 5)) == u"### ");
  CHECK(markdownLinePrefix(block(BlockType::H6, 0, 5, 2)) == u"###### ");
}

TEST_CASE("markdownLinePrefix: list indentation clamps to the deepest nesting the store allows") {
  CHECK(markdownLinePrefix(block(BlockType::UnorderedListItem, 0, 5, 9)) == std::u16string(15, u' ') + u"- ");
}
