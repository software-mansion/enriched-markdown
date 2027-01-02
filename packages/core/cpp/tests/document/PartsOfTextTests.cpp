#include "doctest/doctest.h"

#include "DocumentChecks.hpp"
#include "LinkDefinitions.hpp"
#include "MD4CParser.hpp"
#include "Md4cDocumentParser.hpp"
#include "RandomDocuments.hpp"
#include "StreamingFilter.hpp"
#include "Utf8Pieces.hpp"

using Markdown::BlockScan;
using Markdown::LinkDefinitionScan;
using Markdown::Utf8Pieces;

namespace {

std::vector<std::string> linesOf(const std::string &text) {
  std::vector<std::string> lines;
  for (size_t at = 0; at <= text.size();) {
    size_t end = std::min(text.find('\n', at), text.size());
    lines.push_back(text.substr(at, end - at));
    at = end + 1;
  }
  return lines;
}

// A letter for each line: what it begins. The last line has not ended.
std::string starts(const std::string &text, bool latexMath = true) {
  BlockScan scan(latexMath);
  std::string out;
  std::vector<std::string> lines = linesOf(text);
  for (size_t i = 0; i < lines.size(); i++)
    out += ".BLI"[static_cast<int>(scan.read(lines[i], i + 1 < lines.size()))];
  return out;
}

// The same for definitions.
std::string definitions(const std::string &text) {
  LinkDefinitionScan scan;
  std::string out;
  std::vector<std::string> lines = linesOf(text);
  for (size_t i = 0; i < lines.size(); i++)
    out += ".Duo?"[static_cast<int>(scan.read(lines[i], i + 1 < lines.size()))];
  return out;
}

std::string joined(const std::vector<std::string> &pieces) {
  Utf8Pieces utf8;
  std::string out;
  for (const std::string &piece : pieces)
    utf8.add(piece, out);
  utf8.end(out);
  return out;
}

} // namespace

TEST_CASE("lines that begin a block") {
  CHECK(starts("Text\nmore\n\nNext\n\n# Head") == "B..B.B");
  CHECK(starts("Text\n\n- a\n- b\n\n- c\n  more\n\n  two\n\nText\n") == "B.LI.I....B.");
  CHECK(starts("Text\n\n```\n\ncode\n\n```\n\nText") == "B.B.....B");
  // Digits and list markers that begin no item.
  CHECK(starts("\n**bold**\n\n-5 degrees\n\n2024 was\n\n1.5 million\n\n[a]\n") == ".B.B.B.B.B.");
  // What may still become an item begins nothing yet, and a rule of list markers is taken for a list.
  CHECK(starts("\n-") == "..");
  CHECK(starts("\n1") == "..");
  CHECK(starts("\n1.") == "..");
  CHECK(starts("\n- ") == ".L");
  CHECK(starts("\n- - -\n\nText") == ".L.B");
  CHECK(starts("\n1.\n") == ".L.");
  // Code that is not indented far enough ends the list.
  CHECK(starts("10. a\n\n   ```\n   b\n   ```\n\n11. c\n") == "L.....L.");
  CHECK(starts("10. a\n   ```\n   b\n   ```\n\n11. c\n") == "L....L.");
  CHECK(starts("1. a\n\n   ```\n   b\n   ```\n\n2. c\n") == "L.....I.");
  // Blank lines in math, comments and quoted code.
  CHECK(starts("$$\nx\n\ny\n$$\n\nText") == "B.....B");
  CHECK(starts("$$\nx\n\ny\n$$\n\nText", false) == "B..B..B");
  CHECK(starts("<!-- a\n\nb -->\n\nText") == "....B");
  CHECK(starts("> ```\n> a\n\nText") == "B..B");
  CHECK(starts("```\n> ```\n\nText") == "B...");
}

TEST_CASE("what begins a block stays when its line goes on") {
  documents::RandomDocuments random(7);
  for (int i = 0; i < 300; i++) {
    const std::string text = random.text();
    const std::string whole = starts(text + "\n");
    for (size_t length = 1; length < text.size(); length++) {
      const std::string part = starts(text.substr(0, length));
      if (part.back() == 'B' || part.back() == 'L')
        REQUIRE(whole[part.size() - 1] == part.back());
    }
  }
}

TEST_CASE("plain definitions") {
  CHECK(definitions("[a]: http://e.com\n[b]: /b \"Title\"\n[c]:   /c   \n") == "DDD.");
  CHECK(definitions("[a]: http://e.c") == "u");
  CHECK(definitions("[a]:") == "u");
  CHECK(definitions("[a]: /x \"Ti") == "u");
  CHECK(definitions("[ж]: /x\n") == "D.");
  CHECK(definitions("[a] and [b][c]\n[d") == "..");
  // Code is no definition.
  CHECK(definitions("```\n[a]: /x\n```\n") == "....");
}

TEST_CASE("lines that look like definitions and are none") {
  for (const char *line :
       {"[^1]: A footnote.", "[Note]: this part is a draft.", "- [Required]: must be set", "[]: two words",
        "> [a]: /x \"title\" and more", "[a]: x(1 and more", "[a]: /x (title) more", "[a]: /x 'a' b"}) {
    CAPTURE(line);
    CHECK(definitions(std::string(line) + "\n") == "..");
    CHECK(definitions(line) == ".");
  }
  CHECK(definitions("[^1]: One note.\n[^2]: Another note.\n") == "...");
  CHECK(definitions("[a\nb]: two words\n") == "...");
  // So far it could be one.
  CHECK(definitions("[^1]: A") == "u");
  CHECK(definitions("- [Required]: must") == "o");
  CHECK(definitions("[^1]: note\n") == "D.");
}

TEST_CASE("definitions that take a parser") {
  for (const char *line : {"[]: /x", "[\u00a0]: /x", "[a[]: /x", "[a\\]]: /x", "[a]: <x>", "[a]: <x y>", "[a]: x(1)",
                           "[a]: x\\y", "[a]: /x (title)", "[a]: /x \"a", "[a]: /x \"a\\\"\"", "[a]: /x\fy", " [a]: /x",
                           "- [a]: /x", "- [ ] [a]: /x", "> [a]: /x"}) {
    CAPTURE(line);
    CHECK(definitions(std::string(line) + "\n") == "?.");
  }
  // Only when their line has ended.
  CHECK(definitions("- [a]: /x") == "o");
  CHECK(definitions("[a]: x(1") == "o");
  CHECK(definitions("[a\nb]: /x") == ".o");
  CHECK(definitions("[a]:\n/x") == "?.");
  CHECK(definitions("\n[a]: /x\n") == ".?."); // every block has a scan of its own
  CHECK(definitions("Text\n[a]: /x\n") == ".?.");
  CHECK(definitions("[a\nb]: /x\n") == ".?.");
  CHECK(definitions("[" + std::string(1000, 'a') + "]: /x\n") == "?.");
  // A title on the next line, or the line under the head of a table.
  CHECK(definitions("[a]: /x\n\"title\"\n") == "D?.");
  CHECK(definitions("[a]: |\n-|\n") == "D?.");
  CHECK(definitions("[a]: |\n-|") == "Du");
  // Fences that may be none.
  CHECK(definitions("| a |\n|---|\nb\n```\n[a]: /x\n") == "....?.");
  CHECK(definitions("<div>\n```\n[a]: /x\n") == "..?.");
  CHECK(definitions("a\n    <div\n```\n[a]: /x\n") == "...?.");
  CHECK(definitions("- ```\n`1. [a]: /x\n") == ".?.");
  CHECK(definitions("- ```\n `* [a]: /x\n") == ".?.");
  CHECK(definitions("$$\n```\n[a]: /x\n") == "..?.");
  CHECK(definitions("- ```\n```\n[a]: /x\n") == "..?.");
}

TEST_CASE("UTF-8 in pieces") {
  const std::string text = "aż中👩z and sixteen letters, then ż, and then 中中中中 and 👩 at the end👩";
  for (size_t at = 0; at <= text.size(); at++)
    CHECK(joined({text.substr(0, at), text.substr(at)}) == text);
  const std::string broken = "\xEF\xBF\xBD";
  CHECK(joined({"a\x80z"}) == "a" + broken + "z");
  CHECK(joined({"a\xC3z"}) == "a" + broken + "z");
  CHECK(joined({"a\xC3", "z"}) == "a" + broken + "z");
  CHECK(joined({"a\xF0\x9F", "\x91z"}) == "a" + broken + "z");
  CHECK(joined({"a\xF0\x9F\x91"}) == "a" + broken);
  CHECK(joined({"\xC0\xAF"}) == broken + broken);                           // a longer form than needed
  CHECK(joined({"\xED\xA0\x80"}) == broken + broken + broken);              // half of a pair of UTF-16
  CHECK(joined({"\xF4\x90\x80\x80"}) == broken + broken + broken + broken); // past the last character
  Utf8Pieces utf8;
  std::string out;
  utf8.add("\xE4\xB8", out);
  CHECK(out.empty());
  CHECK(utf8.holdsBack());
  utf8.add("\xAD", out);
  CHECK(out == "中");
  CHECK_FALSE(utf8.holdsBack());
}

TEST_CASE("a streamed text finishes as md4c parses it whole") {
  for (unsigned seed = 1; seed <= 150; seed++) {
    CAPTURE(seed);
    documents::RandomDocuments random(seed);
    const std::string text = random.text();
    const Markdown::DocumentOptions options = random.options();
    Markdown::Md4cDocumentParser parser(options);
    std::vector<std::shared_ptr<Markdown::MarkdownASTNode>> nodes;
    auto take = [&](const Markdown::ParsedBlocks &blocks) {
      nodes.resize(blocks.first);
      nodes.insert(nodes.end(), blocks.nodes.begin(), blocks.nodes.end());
    };
    Utf8Pieces utf8;
    for (const std::string &piece : random.pieces(text)) {
      std::string characters;
      utf8.add(piece, characters);
      parser.append(characters);
      take(parser.update());
    }
    take(parser.finish());
    auto whole = Markdown::MD4CParser().parse(text, options.flags, options.blocks.tables);
    REQUIRE(nodes.size() == whole->children.size());
    for (size_t i = 0; i < nodes.size(); i++)
      REQUIRE(documents::written(*nodes[i]) == documents::written(*whole->children[i]));
  }
}
