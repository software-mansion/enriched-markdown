#include "doctest/doctest.h"

#include "DocumentRuns.hpp"
#include "TestedParser.hpp"
#include <algorithm>

using documents::BlockDocument;
using documents::CheckedDocument;
using documents::DocumentBlock;
using documents::DocumentOptions;
using documents::DocumentUpdate;
using documents::makeParser;
using documents::NodeType;

namespace {

std::string repeated(const std::string &text, size_t count) {
  std::string out;
  while (count-- > 0)
    out += text;
  return out;
}

// The text in pieces of `size` bytes, checked after each.
std::string stream(CheckedDocument &checked, const std::string &text, size_t size) {
  for (size_t at = 0; at < text.size(); at += size)
    if (std::string wrong = checked.append(text.substr(at, size)); !wrong.empty())
      return wrong;
  return {};
}

std::vector<uint64_t> idsOf(const BlockDocument &document) {
  std::vector<uint64_t> ids;
  for (const DocumentBlock &block : document.blocks())
    ids.push_back(block.id);
  return ids;
}

BlockDocument withText(const std::string &text, const DocumentOptions &options = {}) {
  BlockDocument document(makeParser(options));
  document.append(text);
  document.update();
  return document;
}

} // namespace

TEST_CASE("random documents in random pieces show what a whole parse shows") {
  documents::Totals totals;
  for (unsigned seed = 1; seed <= 150; seed++)
    CHECK(documents::runStream(makeParser, seed, {}, totals) == "");
  // Something was there to check.
  CHECK(totals.final > totals.documents);
  CHECK(totals.grown > totals.documents);
  CHECK(totals.finalItems > totals.documents);
}

TEST_CASE("random edits show what a new document shows, and the blocks they leave alone keep their ids") {
  documents::Totals totals;
  for (unsigned seed = 1; seed <= 100; seed++)
    CHECK(documents::runEdits(makeParser, seed, {}, totals) == "");
  CHECK(totals.sameItems > totals.documents);
  CHECK(totals.moved > totals.documents);
}

// Texts that showed something else in parts than in one piece, or finished as another document. Each was made
// small, and each is there for a rule that looks odd without it.
TEST_CASE("texts that are hard to take apart") {
  DocumentOptions plain;
  plain.flags.latexMath = false;
  plain.flags.admonitions = false;
  DocumentOptions math;
  DocumentOptions blankLines = plain;
  blankLines.flags.preserveBlankLines = true;
  DocumentOptions noTables = plain;
  noTables.blocks.tables = false;
  DocumentOptions superscript = plain;
  superscript.flags.superscript = true;
  DocumentOptions hidden = plain;
  hidden.blocks.tableMode = hidden.blocks.codeBlockMode = hidden.blocks.mediaMode =
      Markdown::StreamingBlockMode::Hidden;
  DocumentOptions hiddenTables = plain;
  hiddenTables.blocks.tableMode = Markdown::StreamingBlockMode::Hidden;
  struct Case {
    std::string what;
    const DocumentOptions &options;
    std::string text;
  };
  const std::string address = "[a]: http://e.com/" + std::string(400, 'p') + "\n\n";
  const std::string links = repeated("[a] ", 60), filler = repeated("Some words that fill the text.\n\n", 200);
  const std::vector<Case> cases = {
      {"text inside code that an item began", plain, "*\n ```\n1\n\nn"},
      {"a paragraph that looks like the probe of the parser", plain, "x\n\t<pre\n\nb\n\n</pre>\n\nc"},
      {"a reference that shows the probe", plain, "&#120;\n\t<pre\n\nb\n\n</pre>\n\nc"},
      {"a hexadecimal one", plain, "&#x78;\n\t<pre\n\nb\n\n</pre>\n\nc"},
      {"several of them", plain, "&#120;&#X78;&#0120;\n\t<!--\n\nb\n\n-->\n\nc"},
      {"some beside letters", plain, "x&#120;x&#x78;\n\t<!--\n\nb\n\n-->\n\nc"},
      {"one that is text", plain, "&amp;#120;\n\t<pre\n\nb\n\n</pre>\n\nc"},
      {"references in items, rows and code", plain,
       "- &#120;\n- &#45; x\n- &#96;\n- &#91;a]\n- b\n\n| a |\n|---|\n| &#124; |\n| &#120; |\n| &#10; |\n| b "
       "|\n\n```\n&#120;\n&#10;\n```\n"},
      {"references in what looks like a definition", plain,
       "[a&#93;: /x\n\n&#91;b]: /x\n\n[c]&#58; /x\n\n[&#120;]: /&#120; \"&quot;\"\n\n[&#120;] [x] [a] [b] [c]\n"},
      // md4c stops to resolve links when they come to more than 16 times the text it gets.
      {"links to a long address in a short paragraph of a long text", plain, address + filler + links + "\n\nEnd"},
      {"links to a long address in a list of a long text", plain,
       address + filler + "- a\n- b\n- " + links + "\n- c\n- d\n- e\n\nEnd"},
      {"links to a long address in a short text", plain, address + repeated("[a] [a] [a] [a]\n\n", 30)},
      {"links to a long address in a text that grows", plain, address + links + "\n\n" + filler + "End"},
      {"a backtick behind an item whose code has not closed", plain, "- <v>\n  ```\n\n  ```\n\n`"},
      {"an item that only md4c sees", plain, "- ```\n`- i\n  - a\n-\n- b\n"},
      {"an item that only md4c sees, with text behind it", plain, " - ```\n`- i\n  - |\n- c\n- d\n"},
      {"a marker behind code that is not closed for its item", plain, "<v>\n```\n\n1.\n   ```\n\n3. \n"},
      {"code that is not indented far enough for its item", plain,
       "9. a\n\n   ```\n   b\n   ```\n\n10. c\n\n   ```\n   d\n   ```\n\n11. e\n\n12. f\n"},

      // md4c decides by the offset of an item whether it goes on after two blank lines.
      {"two blank lines in an item", plain, "-   one\n-   two\n\n\n    more\n-   three\n-   four\n"},
      {"two blank lines in a quoted item", plain, "Intro.\n\n> - a\n>\n>\n>   b\n"},
      {"two blank lines in an item behind another block", blankLines, "\n\n1. n\n\n\n   s"},
      {"two blank lines in an item behind a definition", blankLines, "[a]: /x\n\n1. n [a]\n\n\n   s\n"},
      // And never makes a list loose that stands behind a blank line it shows.
      {"a loose list behind a blank line", blankLines, "a\n\n- b\n\n- c\n- d\n- e\n\nf"},
      {"a loose list at the start", blankLines, "- b\n\n- c\n- d\n- e\n\nf"},
      {"a loose list behind indented code", blankLines, "    code\n\n- b\n\n- c\n- d\n- e\n\nf"},
      {"blank lines at the start", blankLines, "\n\n\n`a`\n\n\nb\n"},
      {"blank lines behind a definition", blankLines, "[a]: /x\n\n\nText [a]\n\n- b\n\n- c\n"},

      {"a definition as the last line", plain, "[a]\n\n[a]:a"},
      {"a link behind its definition", plain, "[a]: x\n\n[a]\n\n- [a]\n- b\n- c\n- [a]\n- d\n\n]"},
      {"a definition behind a carriage return", plain, "a\r\r[a]: /y\n\n[a]\n"},
      {"a carriage return that ends a line", math, "*a\n\n$$\rx\n\nb\n\nc\n"},
      {"a carriage return in a table", plain, "*a\n\n| h \r |\n|-\rx\n\nb"},
      {"a carriage return in a list", plain, "- a\n- b\n- c\n- d\n- e\rf\n- g\n\nh"},
      {"a carriage return around HTML in a loose list", plain, "- a\n\n- b\n- c\n- d\r  <!-->\r  e\n"},
      {"a carriage return in a title", plain, "[a]: /x\n\"ti\rtle\"\n\n[a]\n"},
      {"blocks behind a carriage return", plain, "*a\rb\n\n- c\n- d\n- e\n- f\n\n[a]: /x\n\n[a]\n"},
      {"footnotes", plain, "Text [^1] and [^2].\n\n[^1]: A note.\n[^2]: Another \"one\".\n\n[^3]: word\n\nSee [^3]."},
      {"labels with text behind them", plain,
       "[Note]: this is a draft.\n\n- [Required]: must be set\n- [Optional]: x y\n- [a]\n- b\n"},
      {"a line that may become a definition behind kept items", plain, "1. [a]\n\n2. <\n5)\n[a]:1\n"},
      {"a line that only looks like a definition while its end is held back", plain,
       "- [a]\n\n- b\n- c\n-\n    [a]: x ![i](/p.png) y\n"},
      {"a link that crosses a superscript until another definition comes", superscript,
       "[^1][][^a]\n\nb\n\n[^a]:n\n[^1]:o\n\nc\n"},
      {"a link that crosses a superscript", superscript, "q\n\n[^1]: o [x][^a]\n\n[^a]: fn\n\na\n\nb\n"},
      {"a label in an item that only becomes a definition at its end", plain, "[a]\n\n- b\n- [a]: /x"},
      {"a title on the next line", plain, "[a]: /x\n\"t\"\n\n[a]\n"},
      {"text behind the title", plain, "[a]: /x \"t\" u\n\n[a]\n"},
      {"text behind the address", plain, "[a]: /x y\n\n[a]\n"},
      {"a definition that is the head of a table", plain, "[a]: |\n-|\n\n[a]\n"},
      {"a definition behind a table with a fence in it", plain, "| a |\n|---|\nb\n```\n\n[a]: /x\n\n[a]\n\n```\n"},
      {"a definition behind HTML with a fence in it", plain, "<div>\n```\n\n[a]: /x\n\n[a]\n"},
      {"a definition behind indented HTML with a fence in it", plain, "[a]\n\nx\n    <video\n```\n\n[a]: /x\n"},
      {"a definition behind an item with a fence", plain, "- ```\n```\n\n[a]: /x\n\n[a]\n"},
      {"a definition behind math with a fence", math, "$$\n```\n$$\n\n[a]: /x\n\n[a]\n"},
      {"a label over two lines", plain, "[a\nb]: /x\n\n[a b]\n"},
      {"an address on the next line", plain, "[a]:\n/x\n\n[a]\n"},
      {"a definition in an item", plain, "- [a]: /x\n\n[a]\n"},
      {"a definition in a task", plain, "[a]\n\n- [ ] [a]: /x\n"},
      {"a definition behind a backtick that is dropped", plain, "[a]\n\n* ```\n`1. [a]: /x\n"},
      {"a label of spaces", plain, "[ ]: /x\n\n[ ]\n"},
      {"a label with brackets", plain, "[a[]: /x\n\n[a[]\n"},
      {"an address with brackets", plain, "[a]: x(\n\n[a]\n"},
      {"a control character in an address", plain, "[a]: /x\fy\n\n[a]\n"},
      {"code that looks like a definition", plain, "[a]\n\n```\n[a]: /x\n```\n\n[a]\n"},

      {"a blank line before the last item", plain, "- a\n- b\n- c\n- d\n\n- e\n"},
      {"a blank line behind the first item", plain, "- a\n\n- b\n- c\n- d\n- e\n"},
      {"a list that does not start at one", plain, "7. a\n8. b\n9. c\n10. d\n"},
      {"a rule in a list", plain, "- a\n- b\n- - -\n- c\n- d\n"},
      {"markers without text", plain, "* a\n*\n*\n"},
      {"a blank line before a marker without text", plain, "- a\n\n-\n-\n- b\n- c\n"},
      {"a blank line before two markers without text", plain, "- a\n\n- -\n-\n- x\n- y\n"},
      {"a video in a list", plain, "- a\n\n- b\n- <video src=\"v\">\n- c\n"},
      {"a video in an item that goes on", plain, "*  \n  <video src=\"v\">\n  - --\n\n  - a\n"},
      {"a video behind a numbered item", plain, "3. a\n4. b\n5. c\n6. <video src=\"v\">\n"},
      {"items that do not show that the list is loose", plain, "- a\n- *\n\n  #\n-\n"},
      {"items with nothing but lists", plain, "* n\n* 6. r\n\n  - e\n7.\n"},
      {"a formula in an item", math, "- $$x$$\n- r\n\n  n\n- o\n- p\n"},
      {"a formula in the first item", math, "- $$y$$\n\n- **\n2.\n"},
      {"a formula in the last item", math, "- a\n\n- b\n- c\n- $$x$$\n"},
      {"a task without text in a loose list", plain, "- a\n\n- b\n- c\n- [ ]"},
      {"a task with a list and no text", plain, "- a\n\n- b\n- c\n- [ ]\n  1) d\n- e\n- f\n"},
      {"a task without text that stands first", plain, "1. [ ]\n\n2. ~\n6.\n"},
      {"a video behind the text of an item", plain, "- a\n\n- b\n- c\n  <video src=\"v\">\n- d\n"},
      {"HTML between the texts of an item", plain, "- a\n  <!-->\n  b\n- c\n- d\n\n- e\n"},
      {"HTML in the last item of a loose list", plain, "- a\n\n- b\n- c\n- d\n  <!-->\n  e\n"},
      {"an item with nothing but a zero byte in a loose list", plain, std::string("- a\n\n- b\n- c\n- d\n- \0\n", 21)},
      {"a task behind a quote", plain, "- > q\n- [ ] g\n- a\n- b\n"},

      {"a table that ends without a blank line", plain, "| a |\n|---|\n| 1 |\n| 2 |\n| 3 |\n| 4 |\nno pipes\n- item\n"},
      {"a table behind a comment", plain, "<!-- c -->\n|-|\n|-|\n| 1 |\n| 2 |\n| 3 |\n| 4 |\n"},
      {"a table with a spoiler in its head", plain, "| ||s|| |\n|---|\n| 1 |\n| 2 |\n| 3 |\n| 4 |\n\nText"},
      // For md4c a table of many columns with nothing in them is none.
      {"a wide table with next to nothing in it", plain,
       repeated("|a", 40) + "|\n" + repeated("|-", 40) + "|\n" + repeated("|\n", 130) + "\nText"},
      {"a table of pipes only", plain, "$\n|-\n|\n~~~\n~~~\n\nb"},
      {"rows of pipes that are no table", plain, "| a |\n| b |\n| c |\n| d |\n| e |\n\nText"},
      {"rows of pipes without tables", noTables, "| a |\n|---|\n| 1 |\n| 2 |\n| 3 |\n| 4 |\n"},
      {"a hidden table", hidden, "| a |\n|---|\n| 1 |\n| 2 |\n| 3 |\n| 4 |\n\nText"},

      {"a hidden table in an item, with code behind it", hiddenTables, "* e\n* |||\n-|-|-\n  ```\n*\n"},
      {"a table in an item, with code behind it", plain, "* e\n* |||\n-|-|-\n  ```\n*\n"},

      {"long code", plain, "```js\n" + repeated("const a = 1;\n", 130) + "```\n\nText"},
      {"long code between its steps", plain, "```js\n" + repeated("a line that is not as long as a step\n", 50)},
      {"long code that text follows at once", plain, "```\n" + repeated("const a = 1;\n", 60) + "```\nText\n"},
      {"long code that ends before HTML", plain,
       "```\n" + repeated("const a = 1;\n", 37) + "```\n\n<div>\n" + repeated("more HTML\n", 5)},
      {"long code with a fence in a quote", plain,
       "```\n" + repeated("code\n", 50) + "> ```\n\n" + repeated("more\n\n", 150) + "```\n\nText"},
      {"long code with carriage returns", plain, "~~~\r\n" + repeated("const a = 1;\r\n", 90) + "~~~\r\n\r\nText"},
      {"long hidden code", hidden, "Text\n\n```js\n" + repeated("const a = 1;\n", 90) + "```\n\nText"},
      {"a long paragraph that starts like a fence", plain, "``` a ` b\n" + repeated("and more text\n", 90)},
  };
  for (const Case &test : cases) {
    CAPTURE(test.what);
    for (size_t size : {1, 2, 3, 7, 20, 60}) {
      CAPTURE(size);
      CheckedDocument checked(makeParser, test.options);
      CHECK(stream(checked, test.text, size) == "");
      CHECK(checked.finish() == "");
      // And goes on after that.
      CHECK(checked.append("") == "");
      CHECK(checked.append("\n\nMore") == "");
      CHECK(checked.checkHeld() == "");
    }
  }
}

TEST_CASE("edits that are hard to follow") {
  struct Case {
    std::string what;
    std::vector<documents::Edit> edits;
  };
  const std::vector<Case> cases = {
      {"a line that only its beginning made a block", {{"\ne"}, {"", 1}}},
      {"the definition goes", {{"Text [a]\n\n[a]: /x\n\nEnd"}, {"Other\n\nMore", 10}, {"[a]: /y\n", 17}}},
      {"text in front of a definition goes", {{"- [a]\n- b\n- c\n- d\n\n[a]: /x\n"}, {"[a]: /x\n", 12}, {"e", 3}}},
      {"a list becomes loose and tight again",
       {{"- a\n- b\n- c\n- d\n- e\n- f"}, {"- x\n\n- y\n- z\n", 12}, {"- x\n- y\n- z\n- q\n", 12}, {"b\n\n- c", 2}}},
      {"a kept item is edited", {{"- a\n- b\n- c\n- d\n- e\n- f\n"}, {"B\n- c\n- d\n- e\n", 6, true}, {"- g\n- h\n"}}},
      {"a kept row is edited",
       {{"| a |\n|---|\n| 1 |\n| 2 |\n| 3 |\n| 4 |\n| 5 |\n"}, {"x |\n| 4 |\n", 26}, {"| 5 |\n| 6 |\n"}, {"b", 2}}},
      {"kept code is edited",
       {{"```\n" + repeated("const a = 1;\n", 150)}, {"b\n```\n", 1500}, {"c\n", 700}, {repeated("d\n", 300), 700}}},
      {"the space behind a long number goes", {{"*a\n\n   12345678. "}, {"", 16}}},
      {"a start that the parser did not agree to", {{"-     e\n\n  n\n\n- h\n- t\n*\n\n\n"}, {"e", 25}}},
      {"a start that the parser did not agree to, in front of what is open",
       {{"-     e\n\n  n\n\n- h\n- t\n- u\n- v\n- w\n- x"}, {"w\n- y\n\nText\n\n", 36}, {"z\n\nText\n\n", 36}}},
      {"links to a long address go",
       {{"[a]: http://e.com/" + std::string(400, 'p') + "\n\n" + repeated("Some words that fill the text.\n\n", 200)},
        {repeated("[a] ", 200)},
        {"End", 800}}},
      {"a block becomes another behind a kept list", {{"- a\n- b\n- c\n- d\n\nText\n\nMore"}, {"- e\n- f\n- g", 17}}},
  };
  for (const Case &test : cases) {
    CAPTURE(test.what);
    CheckedDocument checked(makeParser, DocumentOptions{});
    for (const documents::Edit &edit : test.edits)
      CHECK(edit.apply(checked) == "");
    CHECK(checked.finish() == "");
    CHECK(checked.append("") == "");
  }
}

TEST_CASE("an update says what it did") {
  BlockDocument document(makeParser({}));
  document.append("First.\n\nSecond");
  DocumentUpdate update = document.update();
  CHECK(update.number == 1);
  CHECK(update.firstChanged == 0);
  CHECK(update.changed == std::vector<uint64_t>{1, 2});
  CHECK(update.finalCount == 1);
  CHECK(document.blocks()[0].isFinal);
  CHECK_FALSE(document.blocks()[1].isFinal);

  document.append(" and more");
  update = document.update();
  CHECK(update.number == 2);
  CHECK(update.firstChanged == 1);
  CHECK(update.changed == std::vector<uint64_t>{2});
  CHECK(update.grown.id == 2);
  CHECK(update.grown.fromVersion == 0);
  REQUIRE(update.grown.added.size() == 1);
  CHECK(update.grown.added[0].text == " and more");
  CHECK(update.grown.paragraph->children[0]->content == "Second and more");

  update = document.update();
  CHECK(update.number == 3);
  CHECK(update.firstChanged == 2);
  CHECK(update.changed.empty());
  CHECK(update.grown.id == 0);

  update = document.finish();
  CHECK(update.changed.empty());
  CHECK(update.finalCount == 2);
  CHECK(document.blocks()[1].isFinal);

  document.reset();
  CHECK(document.text().empty());
  CHECK(document.parsedBytes() > 0); // since the document was made
  CHECK(document.blocks().empty());
  document.append("New");
  document.update();
  CHECK(idsOf(document) == std::vector<uint64_t>{3});
}

TEST_CASE("an open block is a new one when it turns into another kind") {
  BlockDocument document = withText("a | b");
  CHECK(document.blocks()[0].node->type == NodeType::Paragraph);
  document.append("\n---|---\n");
  DocumentUpdate update = document.update();
  CHECK(document.blocks()[0].node->type == NodeType::Table);
  CHECK(update.changed == std::vector<uint64_t>{2});
}

TEST_CASE("what grows keeps its marks") {
  BlockDocument document = withText("- one\n- a **bold** and [lin](https://e.com)");
  document.append(" **two *thr");
  document.update();
  document.append("ee");
  DocumentUpdate update = document.update();
  REQUIRE(update.grown.added.size() == 1);
  CHECK(update.grown.added[0].text == "ee");
  CHECK(update.grown.added[0].marks == std::vector<NodeType>{NodeType::Strong, NodeType::Emphasis});

  // Code ends with a line break that the last line does not have yet.
  document = withText("```\nlet a");
  document.append(" = 1\n");
  document.append("b");
  update = document.update();
  REQUIRE(update.grown.added.size() == 1);
  CHECK(update.grown.added[0].text == " = 1\nb\n");

  // Another item is more than text at the end.
  document = withText("- one");
  document.append("\n- two");
  CHECK(document.update().grown.id == 0);

  // And so is a space behind the code of an item, which is no paragraph there.
  document = withText("- a\n  - b\n    ```\n    c");
  document.append("d\n  &#32;");
  CHECK(document.update().grown.id == 0);
}

TEST_CASE("items, rows and the end of code say how far they are final") {
  CHECK(withText("- a\n- b\n- c\n- d").blocks()[0].node->children.size() == 4);
  BlockDocument document(makeParser({}));
  document.append("Intro\n\n- a\n- b\n- c\n- d\n");
  DocumentUpdate update = document.update();
  CHECK(update.finalCount == 1);
  CHECK(update.finalItems.id == document.blocks()[1].id);
  CHECK(update.finalItems.count == 2);

  document = BlockDocument(makeParser({}));
  document.append("| a |\n|---|\n| 1 |\n| 2 |\n| 3 |\n| 4 |\n");
  update = document.update();
  CHECK(update.finalItems.count == 2);

  document = BlockDocument(makeParser({}));
  document.append("- a\n\n  ```js\n  let a");
  CHECK(document.update().endsInOpenCode);
  document.append("\n  ```\n");
  CHECK_FALSE(document.update().endsInOpenCode);
}

TEST_CASE("an update says when text is held back") {
  auto holdsBack = [](const std::string &text, const DocumentOptions &options = {}) {
    BlockDocument document(makeParser(options));
    document.append(text);
    return document.update().holdsBack;
  };
  CHECK_FALSE(holdsBack("Some text"));
  CHECK_FALSE(holdsBack("Some **bold")); // closed while it is open
  CHECK(holdsBack("Some **"));
  CHECK(holdsBack("An image ![alt](http"));
  CHECK(holdsBack("Text\n\n```"));
  CHECK(holdsBack("Text\n\n[a]: http://e"));
  CHECK(holdsBack("- [Note]: this"));
  CHECK_FALSE(holdsBack("- [Note]: this is"));
  CHECK(holdsBack("Some caf\xC3"));
  CHECK_FALSE(holdsBack("Some caf\xC3\xA9"));
  CHECK(withText("[a]:").blocks().empty());
  // All of a table that the session takes for something else, for now.
  CHECK(withText("| ||s|| |\n|---|\n| 1 |\n| 2 |\n| 3 |\n| 4 |\n").blocks().empty());
  DocumentOptions hidden;
  hidden.blocks.tableMode = Markdown::StreamingBlockMode::Hidden;
  CHECK(holdsBack("| a |\n|---|\n| 1 |\n", hidden));
  CHECK_FALSE(holdsBack("| a |\n|---|\n| 1 |\n"));
}

TEST_CASE("text may be cut inside a character") {
  CheckedDocument checked(makeParser, {});
  const std::string text = "Zażółć 中文 👩‍👩‍👧\n\n- é\n";
  CHECK(stream(checked, text, 1) == "");
  CHECK(checked.document().text() == text);

  BlockDocument document(makeParser({}));
  document.append("caf\xC3");
  document.update();
  CHECK(document.text() == "caf");
  document.finish();
  CHECK(document.text() == "caf\xEF\xBF\xBD");
  // The first byte of "é" is kept, and "è" has the same one.
  document = withText("caf\xC3\xA9");
  document.replace(4, "\xA8", false);
  CHECK(document.text() == "caf\xC3\xA8");
  // What was held back is no part of the text.
  document = withText("caf\xC3");
  document.replace(3, "\xA9", false);
  CHECK(document.text() == "caf\xEF\xBF\xBD");
  document = withText("caf\xC3\xA9");
  document.replace(4, "x", false);
  CHECK(document.text() == "caf\xEF\xBF\xBDx");
}

TEST_CASE("an edit leaves the other blocks alone") {
  const std::string text = "One\n\nTwo\n\n- a\n- b\n- c\n\nThree\n\nFour";
  BlockDocument document = withText(text);
  const std::vector<uint64_t> ids = idsOf(document);

  // A letter in "Two".
  size_t at = text.find("Two");
  DocumentUpdate update = document.replace(at, "Tvo" + text.substr(at + 3), false);
  CHECK(idsOf(document) == ids);
  CHECK(update.firstChanged == 1);
  CHECK(update.changed == std::vector<uint64_t>{ids[1]});

  // A block in front of it: the others move.
  const std::string now = document.text();
  update = document.replace(at, "New\n\n" + now.substr(at), false);
  CHECK(update.changed.size() == 1);
  CHECK(update.firstChanged == 1);
  CHECK(document.blocks().size() == 6);
  CHECK(document.blocks()[0].id == ids[0]);
  CHECK(document.blocks()[2].id == ids[1]);
  CHECK(document.blocks()[5].id == ids[4]);

  // And it goes again. Its id is not used for another.
  update = document.replace(at, now.substr(at), true);
  CHECK(update.changed.empty());
  CHECK(update.firstChanged == 1);
  CHECK(idsOf(document) == ids);

  // The last item of the list.
  at = now.find("- c");
  update = document.replace(at, "- d" + now.substr(at + 3), true);
  CHECK(update.changed == std::vector<uint64_t>{ids[2]});
  CHECK(update.sameItems.id == ids[2]);
  CHECK(update.sameItems.count == 2);

  // Two places at once, far apart.
  std::string both = document.text();
  both.replace(both.find("One"), 3, "Uno");
  both.replace(both.find("Three"), 5, "Tres");
  update = document.replace(0, both, true);
  CHECK(update.changed == std::vector<uint64_t>{ids[0], ids[3]});
  CHECK(idsOf(document) == ids);
}

TEST_CASE("blocks that were put in do not take the ids of those behind them") {
  std::string text = "Head\n\n", more;
  for (int i = 0; i < 100; i++)
    more += "New " + std::to_string(i) + "\n\n";
  BlockDocument document = withText(text + "# Tail\n\nEnd");
  const std::vector<uint64_t> ids = idsOf(document);
  document.replace(text.size(), more + "# Tail\n\nEnd", false);
  REQUIRE(document.blocks().size() == 103);
  CHECK(document.blocks()[0].id == ids[0]);
  CHECK(document.blocks()[101].id == ids[1]);
  CHECK(document.blocks()[102].id == ids[2]);
}

TEST_CASE("blocks between two edits are found again") {
  BlockDocument document = withText("A\n\nB\n\n# C\n\nD\n\nE");
  const std::vector<uint64_t> ids = idsOf(document);
  document.replace(0, "A\n\nX\n\nB\n\n# C2\n\nD\n\nY\n\nE", false);
  std::vector<uint64_t> now = idsOf(document);
  REQUIRE(now.size() == 7);
  CHECK(now[0] == ids[0]);
  CHECK(now[2] == ids[1]);
  CHECK(now[3] == ids[2]);
  CHECK(now[4] == ids[3]);
  CHECK(now[6] == ids[4]);
  // And when one between them goes.
  document.replace(0, "A2\n\nX\n\n# C2\n\nD\n\nY\n\nE2", false);
  std::vector<uint64_t> later = idsOf(document);
  now.erase(now.begin() + 2);
  CHECK(later == now);
}

TEST_CASE("blocks keep their ids however many come in front of them") {
  std::string text, added;
  for (int i = 0; i < 10; i++)
    text += "Text " + std::to_string(i) + "\n\n***\n\n";
  for (int i = 0; i < 200; i++)
    added += (i % 100 == 0 ? "***" : "New " + std::to_string(i)) + "\n\n";
  for (bool isInFront : {true, false}) {
    CAPTURE(isInFront);
    // And the end changes as well.
    BlockDocument document = withText((isInFront ? "" : added) + text + "End");
    std::vector<uint64_t> ids = idsOf(document);
    document.replace(0, (isInFront ? added : "") + text + "Another end", false);
    std::vector<uint64_t> now = idsOf(document);
    REQUIRE(std::max(ids.size(), now.size()) == 221);
    std::vector<uint64_t> &longer = isInFront ? now : ids;
    longer.erase(longer.begin(), longer.begin() + 200);
    ids.pop_back();
    now.pop_back();
    CHECK(now == ids);
  }

  // Also when none of them is there only once.
  BlockDocument document = withText(repeated("One\n\nTwo\n\n# Three\n\n", 20) + "End");
  std::vector<uint64_t> ids = idsOf(document);
  document.replace(0, added + repeated("One\n\nTwo\n\n# Three\n\n", 20) + "Another end", false);
  std::vector<uint64_t> now = idsOf(document);
  ids.pop_back();
  now.pop_back();
  now.erase(now.begin(), now.begin() + 200);
  CHECK(now == ids);
}

TEST_CASE("blocks that changed their order keep as many ids as they can") {
  CheckedDocument checked(makeParser, DocumentOptions{});
  CHECK(checked.append("Start\n\nA\n\nB\n\nC\n\nD\n\nEnd") == "");
  std::vector<uint64_t> ids = idsOf(checked.document());
  CHECK(checked.replace(0, "New start\n\nB\n\nC\n\nD\n\nA\n\nNew end", false) == "");
  std::vector<uint64_t> now = idsOf(checked.document());
  CHECK(std::equal(ids.begin() + 2, ids.begin() + 5, now.begin() + 1));

  // Lists in each other are not the same the other way round.
  CHECK(checked.replace(0, "Start\n\n- 1. a\n\nB\n\nEnd", false) == "");
  ids = idsOf(checked.document());
  CHECK(checked.replace(0, "B\n\n1. - a\n\nNew end", false) == "");
  CHECK(idsOf(checked.document())[0] == ids[2]);
}

TEST_CASE("equal blocks keep their ids when one in front of them goes") {
  BlockDocument document = withText("Gone\n\nSame\n\nSame\n");
  document.replace(0, "Same\n\nSame\n\nNew\n", false);
  CHECK(idsOf(document) == std::vector<uint64_t>{2, 3, 4});
  CHECK(document.blocks()[0].version == 0);
  CHECK(document.blocks()[1].version == 0);
}

TEST_CASE("a changed block is not taken for one that looks like it further on") {
  BlockDocument document = withText("***\n\nOne\n\n***\n\nTwo");
  const std::vector<uint64_t> ids = idsOf(document);
  document.replace(0, "# New\n\nOne\n\n***\n\nThree", false);
  CHECK(document.blocks()[1].id == ids[1]);
  CHECK(document.blocks()[2].id == ids[2]);

  // Also among blocks that are all there more than once.
  document = withText(repeated("One\n\nTwo\n\n", 3) + "End");
  const std::vector<uint64_t> before = idsOf(document);
  document.replace(0, "# New\n\nTwo\n\n" + repeated("One\n\nTwo\n\n", 2) + "Another end", false);
  const std::vector<uint64_t> now = idsOf(document);
  CHECK(std::equal(now.begin() + 1, now.end(), before.begin() + 1, before.end()));
}

TEST_CASE("a new definition changes the blocks that use it and no others") {
  BlockDocument document = withText("See [a].\n\nPlain\n\n- item [a]\n\nEnd\n\n");
  const std::vector<uint64_t> ids = idsOf(document);
  document.append("[a]: https://e.com\n");
  DocumentUpdate update = document.update();
  CHECK(update.firstChanged == 0);
  CHECK(update.changed == std::vector<uint64_t>{ids[0], ids[2]});
  CHECK(idsOf(document) == ids);
  CHECK(update.finalCount == 4);
}

TEST_CASE("a copy of the blocks is a state that lasts") {
  BlockDocument document = withText("- a\n- b\n- c\n- d\n- e\n");
  const std::vector<DocumentBlock> copy = document.blocks();
  const std::string before = documents::written(*copy[0].node);
  // Makes the whole list loose, the items that are kept as well.
  document.append("\n- f\n");
  document.update();
  CHECK(documents::written(*copy[0].node) == before);
  CHECK(documents::written(*document.blocks()[0].node) != before);
}

// The guard against parsing all of the text on every update. Counted in bytes, so that it does not depend on the
// machine.
TEST_CASE("an update costs what is open, not what is there") {
  const size_t piece = 24;
  auto parsedPerUpdate = [&](const std::string &text, size_t from) {
    BlockDocument document(makeParser({}));
    size_t before = 0, updates = 0;
    for (size_t at = 0; at < text.size(); at += piece) {
      if (at >= from && updates++ == 0)
        before = document.parsedBytes();
      document.append(text.substr(at, piece));
      document.update();
    }
    return (document.parsedBytes() - before) / updates;
  };
  const std::string paragraph =
      "A paragraph with **bold** text, `code` and a [link](https://e.com/x), long enough.\n\n";
  std::string items, rows = "| a | b |\n|---|---|\n", code = "```js\n", steps, loose;
  for (int i = 1; i <= 1500; i++) {
    const std::string number = std::to_string(i);
    items += "- item " + number + " with **bold** text\n";
    loose += number + ". item " + number + "\n\n   with a second paragraph\n\n";
    rows += "| row " + number + " | with `code` |\n";
    code += "const value" + number + " = " + number + ";\n";
    // From step 10 on the code is not in the item: it is not indented far enough.
    steps += number + ". **Step " + number + "**\n\n   ```bash\n   run --now\n   ```\n\n";
  }
  struct Case {
    std::string what;
    std::string text;
  };
  for (const Case &test : std::vector<Case>{
           {"paragraphs", repeated(paragraph, 600)},
           {"a list", items},
           {"a loose list", loose},
           {"a table", rows},
           {"code", code},
           {"steps with code", steps},
           {"after a definition", "[a]: https://e.com\n\n" + repeated(paragraph, 600)},
           {"after a carriage return", "a\rb\n\n" + items},
           {"after HTML", "<div>\n\n" + repeated(paragraph, 600)},
           {"with footnotes", repeated(paragraph + "[^1]: A note of some words.\n\n- [Note]: a draft.\n\n", 400)}}) {
    CAPTURE(test.what);
    REQUIRE(test.text.size() > 30000);
    CHECK(parsedPerUpdate(test.text, test.text.size() * 9 / 10) < 900);
  }
  // It can tell: a definition that is not plain is the known case where all of it is parsed.
  const std::string unclear = "[a]: https://e.com (title)\n\n" + repeated(paragraph, 100);
  CHECK(parsedPerUpdate(unclear, unclear.size() * 9 / 10) > 7000);
}

TEST_CASE("a start that the parser does not agree to is not tried for every line") {
  // By its line the code is closed, but the parser takes no form feed behind the fence.
  const std::string text = "```\na\n```\f\n\n" + repeated("b\n\n", 3000);
  BlockDocument document(makeParser({}));
  document.append(text);
  document.update();
  CHECK(document.parsedBytes() < 12 * text.size());
}
