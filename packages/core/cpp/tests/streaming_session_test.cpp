/*
 * Checks the streaming session every host and the JS collector share: the
 * finished blocks' bytes stay as they are, the filter withholds trailing blocks and
 * repair handles inline syntax still being typed. Every prefix of the fixtures
 * filters and repairs the same as doing so to it whole. See
 * scripts/test-core-parser.sh.
 */
#include "MarkdownRepair.hpp"
#include "StreamingSession.hpp"
#include <fstream>
#include <iostream>
#include <sstream>
#include <string>

namespace {

int failures = 0;

void check(bool condition, const std::string &what) {
  if (!condition) {
    std::cerr << "FAIL: " << what << "\n";
    failures++;
  }
}

using Markdown::StreamingBlockMode;
using Markdown::StreamingOptions;

void expect(const std::string &markdown, const std::string &expected, const std::string &what,
            const StreamingOptions &options = {}) {
  std::string got = Markdown::streamingSnapshot(markdown, options).markdown;
  check(got == expected, what + "\n  expected: [" + expected + "]\n  got:      [" + got + "]");
}

size_t finished(const std::string &markdown, const StreamingOptions &options = {}) {
  return Markdown::streamingSnapshot(markdown, options).finishedBytes;
}

std::string readFile(const std::string &path) {
  std::ifstream file(path);
  std::stringstream buffer;
  buffer << file.rdbuf();
  return buffer.str();
}

// Streams `document` one character at a time: filtering and repairing only
// what follows the finished blocks gives what doing so to every prefix whole
// gives, and the finished blocks only grow. Repair reads raw HTML as Markdown,
// so `wholeRepair` is off for documents where only the tail repairs right.
void checkPrefixes(const std::string &name, const std::string &document, bool wholeRepair = true) {
  for (int variant = 0; variant < 3; variant++) {
    StreamingBlockMode mode = variant == 1 ? StreamingBlockMode::Hidden : StreamingBlockMode::Progressive;
    StreamingOptions options;
    options.blocks.tableMode = options.blocks.codeBlockMode = options.blocks.mediaMode = mode;
    options.flags.latexMath = variant != 2;
    size_t previous = 0;
    int reported = 0;
    for (size_t length = 1; length <= document.size() && reported < 3; length++) {
      if ((static_cast<unsigned char>(document[length - 1]) & 0xC0) == 0x80)
        continue; // inside a UTF-8 sequence
      std::string prefix = document.substr(0, length);
      Markdown::StreamingSnapshot snapshot = Markdown::streamingSnapshot(prefix, options);
      bool latexMath = options.flags.latexMath;
      Markdown::StreamingFilterResult whole =
          Markdown::renderableMarkdownForStreaming(prefix, options.blocks, latexMath);
      Markdown::StreamingFilterResult tail =
          Markdown::renderableMarkdownForStreaming(prefix.substr(snapshot.finishedBytes), options.blocks, latexMath);
      std::string at = name + (mode == StreamingBlockMode::Hidden ? " (hidden)" : "") +
                       (latexMath ? "" : " (no math)") + " after " + std::to_string(length) + " bytes";
      bool same = prefix.substr(0, snapshot.finishedBytes) + tail.markdown == whole.markdown &&
                  tail.endsInsideOpenCodeFence == whole.endsInsideOpenCodeFence;
      bool repairedSame =
          !wholeRepair || snapshot.markdown ==
                              Markdown::repairInlineMarkdown(whole.markdown, Markdown::streamingRepairOptions(options));
      // No fixture has a quoted fence, the one case where finishedBytes goes back (StreamingFilter.hpp).
      bool grows = snapshot.finishedBytes >= previous &&
                   snapshot.markdown.compare(0, snapshot.finishedBytes, prefix, 0, snapshot.finishedBytes) == 0;
      check(same, at + ": the filter differs from filtering it whole");
      check(repairedSame, at + ": repair differs from repairing it whole");
      check(grows, at + ": the finished blocks shrank or changed");
      reported += !same || !repairedSame || !grows;
      previous = snapshot.finishedBytes;
    }
  }
}

} // namespace

void expectListItems(const std::string &markdown, const std::string &end, const std::string &lastItem,
                     const std::string &what) {
  Markdown::StreamingSnapshot snapshot = Markdown::streamingSnapshot(markdown, {});
  Markdown::FinishedListItems items = Markdown::streamingListItems(markdown, snapshot, {});
  size_t expectedEnd = end.empty() ? snapshot.finishedBytes : markdown.find(end);
  size_t expectedLastItem = lastItem.empty() ? snapshot.finishedBytes : markdown.find(lastItem);
  check(items.end == expectedEnd && items.lastItem == expectedLastItem,
        what + "\n  expected: " + std::to_string(expectedEnd) + ", " + std::to_string(expectedLastItem) +
            "\n  got:      " + std::to_string(items.end) + ", " + std::to_string(items.lastItem));
}

int main(int argc, char **argv) {
  // Inline syntax still being typed: an image waits, a link shows its label.
  expect("- ![a](https://e", "- ", "a list item's half-typed image waits");
  expect("The inline ![leaf](https://e", "The inline ", "an open inline image waits");
  expect("The inline ![leaf", "The inline ", "an inline image without ]( waits");
  expect("> Quote ![q](https://e", "> Quote ", "a quoted inline image waits");
  expect("See [docs](https://e", "See docs", "an open link shows its label");
  expect("See [docs]", "See docs", "a label at the very end may become a link: no brackets yet");
  expect("See [docs](https://e.com/a(b)", "See docs", "a nested parenthesis keeps the link open");
  expect("See [a](u \"t )", "See a", "an open title keeps the link open");
  expect("Use \\![a](https://e", "Use \\!a", "an escaped bang is text, the link after it is still open");
  expect("Use `a` and [docs](https://e", "Use `a` and docs", "a closed code span before an open link");
  expect("See [![thumb](u)](https://e", "See ![thumb](u)", "an open link around a closed image keeps the image");
  expect("see [the\ndocs](https://e", "see the\ndocs", "a label across a soft line break");
  expect("> see [the\n> docs](https://e", "> see the\n> docs", "a quoted label across a soft line break");
  expect("> see [the\ndocs](https://e", "> see the\ndocs", "a lazy continuation line stays in the quoted paragraph");
  expect("para\n    [a](https://e", "para\n    a", "a lazy continuation is not indented code");
  expect("- item\n- see [a](https://e", "- item\n- see a", "only the last list item holds the link");
  expect("# Heading\nsee [a](https://e", "# Heading\nsee a", "the paragraph after a heading");
  expect("[x](a [b](https://e", "[x](a b", "a link after a destination that is prose");
  expect("See [docs][nope]", "See [docs][nope]", "an undefined reference stays literal, as in the finished text");
  expect("> ```md\n> code\n\nAfter ![a](https://e", "> ```md\n> code\n\nAfter ",
         "a quoted fence closes with its quote");

  // Inline syntax the filter leaves to repair: complete or literal syntax stays.
  expect("See [docs] now", "See [docs] now", "plain brackets in prose kept");
  expect("See [docs](https://e.com) now", "See [docs](https://e.com) now", "closed inline link kept");
  expect("Use `a[0](` here", "Use `a[0](` here", "brackets in inline code kept");
  expect("See [docs](https://e\n\nAfter", "See [docs](https://e\n\nAfter",
         "a link left open in an earlier paragraph is literal");
  expect("See [docs](https://e\n```js\nlet a", "See [docs](https://e\n```js\nlet a",
         "a fence ends the paragraph: nothing to repair");

  // The trailing paragraph, not the last line, holds the syntax.
  expect("a `x\n[a](https://e` b", "a `x\n[a](https://e` b", "code span across lines kept");
  expect("# Heading [draft\nsome text after", "# Heading [draft\nsome text after",
         "a heading ends on its line: the paragraph after it is scanned");
  expect("Title [x\n=====\nnext para", "Title [x\n=====\nnext para", "a setext underline ends the block above");
  expect("Title [x\n=====", "Title [x\n=====", "a setext heading with a stray bracket is closed");
  expect("para [x\n***\nnext", "para [x\n***\nnext", "a thematic break ends the block above");
  expect("para [x\n> quoted text", "para [x\n> quoted text", "a quote interrupts the paragraph");
  expect("> a [x\n> > nested text", "> a [x\n> > nested text", "a deeper quote interrupts the paragraph");
  expect("para [x\n<div>raw</div>", "para [x\n<div>raw</div>", "an HTML block interrupts the paragraph");
  expect("See [docs](https://e.com then more", "See [docs](https://e.com then more",
         "a destination followed by prose is no link");
  const std::string stray = "Note [1 " + std::string(600, 'x');
  expect(stray, stray, "a stray bracket far behind is literal");
  expect("[a](https://e.com/`q`) then `[b` c", "[a](https://e.com/`q`) then `[b` c",
         "code spans after a skipped destination still count");

  // References.
  expect("[r]: https://e.com\n\nSee [docs][r]", "[r]: https://e.com\n\nSee [docs][r]", "full reference kept");
  expect("[r]: https://e.com\n\n![logo][r]", "[r]: https://e.com\n\n![logo][r]", "reference image kept");
  expect("[R  x]: https://e.com\n\nSee [docs][r x]", "[R  x]: https://e.com\n\nSee [docs][r x]",
         "reference labels match case and space insensitively");
  expect("[r]: https://e.com\n\nSee [r][]", "[r]: https://e.com\n\nSee [r][]", "collapsed reference kept");

  expect("[note] see [docs] here", "[note] see [docs] here", "two bracketed words are prose");

  // Repair runs with the parser's flags.
  expect("Text **bol", "Text **bol**", "emphasis gets its closer");
  expect("Run `npm i", "Run `npm i`", "inline code gets its closer");
  expect("Energy $E = mc", "Energy", "unclosed math waits");
  expect("Complexity is $O(n)$", "Complexity is $O(n)$", "math closing at the very end shows");
  StreamingOptions noMath;
  noMath.flags.latexMath = false;
  expect("Costs $5 and *a", "Costs $5 and *a*", "without math a dollar is currency", noMath);
  expect("Price\n\n$$\n\nOne\n\nTwo\n\nThree", "Price\n\n$$\n\nOne\n\nTwo\n\nThree", "without math `$$` is text",
         noMath);
  check(finished("Price\n\n$$\n\nOne\n\nTwo\n\nThree", noMath) == 21, "without math `$$` opens no block");
  check(finished("One\n\n$", noMath) == 5, "without math a line still arriving with `$` cannot become `$$`");
  expect("Para\n- ", "Para\n", "a lone list marker waits");
  expect("Para\n#", "Para\n", "a lone heading marker waits");
  expect("Approx ~5 and ~10", "Approx ~5 and ~10", "the parser decides what a single tilde means");

  // The filter still withholds trailing blocks.
  expect("Intro\n\n| a | b |\n|---|---|\n| 1", "Intro\n\n| a | b |\n|---|---|\n", "an incomplete table row");
  expect("Intro\n\n$$\nE = mc^2", "Intro\n\n", "an open display math block");
  check(Markdown::streamingSnapshot("Intro\n\n```js\nlet a", {}).endsInsideOpenCodeFence, "an open fence is flagged");
  check(Markdown::streamingSnapshot("Intro\n\n| a | b |\n", {}).markdown == "Intro\n\n| a | b |\n| --- | --- |",
        "an ended header row shows with an added delimiter row");
  check(Markdown::streamingSnapshot("Intro\n\n| **a | b |\n", {}).markdown.find("| ") == std::string::npos,
        "repair closing syntax in the header holds the header back");
  check(Markdown::streamingSnapshot("Before.\n\n||a|| | **b |\n", {}).markdown == "Before.\n\n||a||",
        "a header held back keeps the spoiler that leads it");
  expect("| a | b | c |\n| --- | --- | --- |\n| 1 || 3 |\n| 4 | 5 | 6 |",
         "| a | b | c |\n| --- | --- | --- |\n| 1 || 3 |\n| 4 | 5 | 6 |", "a `||` in a table row stays in its cell");
  expect("| a | b |\n| --- | --- |\n| ||x|| | 2 |\n| 3 | ||hid", "| a | b |\n| --- | --- |\n| ||x|| | 2 |\n",
         "a spoiler opened in a row that is still arriving waits with the row");
  expect("| a | b |\n| --- | --- |\n||x|| | 2 |\n| 3 | ||hid", "| a | b |\n| --- | --- |\n||x|| | 2 |\n",
         "a row that starts with a spoiler does not show a later row early");
  expect("Intro ||hidden\n|more", "Intro ||hidden\n|more||",
         "a spoiler stays open over a paragraph line that starts with a pipe");
  expect("| a || b |\n| - | - | - |\n| 1 | 2 | 3 |\n", "| a || b |\n| - | - | - |\n| 1 | 2 | 3 |\n",
         "a spoiler mark in a header neither hides the table nor gets a closer");
  {
    StreamingOptions noTables;
    noTables.blocks.tables = false;
    expect("a | b\n---|---\n1 ||hidden | more", "a | b\n---|---\n1 ||hidden | more||",
           "without tables a spoiler closes over pipes", noTables);
  }
  expect("a | b\n--- | ---\n1 | ||x `p|q", "a | b\n--- | ---\n1 | ||x `p|q`||",
         "a pipe in a code span still arriving stays in its cell");
  {
    StreamingOptions math;
    math.flags.latexMath = true;
    expect("a | b\n--- | ---\n1 | $x `p|q", "a | b\n--- | ---\n1 |",
           "math before a code span still arriving waits in its cell", math);
  }
  expect("Intro\n\n||hidden|| and the re", "Intro\n\n||hidden|| and the re", "a paragraph that starts with a spoiler");
  expect("Intro\n\n||hid", "Intro\n\n||hid||", "a spoiler opening a paragraph is closed");
  expect("The ending is |", "The ending is", "half of a spoiler opener waits");
  expect("The ending is ||a surprise|\n", "The ending is ||a surprise||\n",
         "half of a spoiler closer before a newline");
  check(Markdown::streamingSnapshot("Intro\n\n| a | b", {}).showsOnlyFinishedBlocks,
        "a held-back table leaves only finished blocks shown");
  check(!Markdown::streamingSnapshot("Intro\n\nMore te", {}).showsOnlyFinishedBlocks, "an open paragraph is shown");
  check(Markdown::streamingSnapshot("Intro\n\nMore text.\n\n", {}).showsOnlyFinishedBlocks,
        "a paragraph ended by a blank line is finished");
  check(!Markdown::streamingSnapshot("Intro\n\n```js\nlet a\n\n", {}).showsOnlyFinishedBlocks,
        "a blank line inside an open fence finishes nothing");
  check(!Markdown::streamingSnapshot("Intro\nmore\n", {}).showsOnlyFinishedBlocks,
        "a line break alone finishes nothing");
  check(!Markdown::streamingSnapshot("Intro text", {}).showsOnlyFinishedBlocks,
        "a first block still arriving is shown");

  // Finished blocks: only after a blank line, at a complete line that starts a
  // block of its own, outside fences, `$$` and HTML that may hold blank lines.
  check(finished("One\n\nTwo\n\nThree") == 10, "the last paragraph start");
  check(finished("One\n\nTwo") == 5, "a line still arriving that cannot become a fence, `$$` or HTML");
  check(finished("One\n\n``") == 0, "a line still arriving that may become a fence");
  check(finished("One\n\n$") == 0, "a line still arriving that may become `$$`");
  check(finished("One\nTwo\n") == 0, "no blank line, no finished block");
  check(finished("- a\n\n- b\n") == 0, "a list item may belong to the list above");
  check(finished("Para\n\n    code\n") == 0, "an indented line may continue the block above");
  check(finished("Para\n\n[r]: https://e.com\n") == 0, "a reference definition");
  check(finished("```\na\n\nb\n") == 0, "inside an open fence");
  check(finished("```\na\n```\n\nb\n") == 11, "after a closed fence");
  check(finished("$$\nx\n\ny\n") == 0, "inside open display math");
  check(finished("<pre>\n\nx\n\ny\n") == 0, "inside HTML that may hold blank lines");
  check(finished("<!-- c -->\n\nOne\n\nTwo\n") == 17, "after a closed comment");
  check(finished("<pre>\n\nx\n</pre>\n\nOne\n\nTwo\n") == 22, "after a closed raw block");
  check(finished("One\n\n<PRE>\n\n**x\n\ny\n") == 0, "a raw tag in capitals");
  check(finished("<prefix>\n\nOne\n\nTwo\n") == 15, "a tag that only starts like a raw one");
  check(finished("<!--\na\n\nb\n-->\n\nOne\n\nTwo\n") == 20, "a comment closed lines later");
  check(finished("> quote\n\nPara\n") == 9, "after a blockquote");

  expectListItems("Intro\n\n- one\n- two", "- two", "- one", "the items of a list after an unfinished paragraph");
  expectListItems("Para.\n\nNext\n\n- one\n- two\n- three", "- three", "- two",
                  "offsets count from the snapshot's start");
  expectListItems("- one\n- [", "- [", "- one", "an item the snapshot withholds still finishes the one before it");
  expectListItems("Para.\n\nNext paragraph", "", "", "without a list both are the finished blocks' end");
  {
    Markdown::StreamingSnapshot changed;
    changed.markdown = "- ONE\n- two";
    Markdown::FinishedListItems items = Markdown::streamingListItems("- one\n- two", changed, {});
    check(items.end == 0 && items.lastItem == 0, "items the snapshot shows differently are not finished");
  }

  for (int i = 1; i < argc; i++)
    checkPrefixes(argv[i], readFile(argv[i]));
  checkPrefixes("HTML blocks with blank lines",
                "Intro\n\n<!--\nnote\n\nmore\n-->\n\n| A | B |\n| - | - |\n| 1 | 2 |\n\n<PRE>\n**x\n\ny\n</pre>\n\n"
                "```js\nlet a\n```\n\n<?php\n\n?>\n\nEnd **bold**\n",
                false);

  if (failures != 0) {
    std::cerr << failures << " streaming session check(s) failed\n";
    return 1;
  }
  std::cout << "    streaming session checks passed\n";
  return 0;
}
