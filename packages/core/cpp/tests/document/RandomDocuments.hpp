#pragma once

// Made-up documents and options, the same for the same seed.

#include "DocumentParser.hpp"
#include <initializer_list>
#include <random>
#include <string>
#include <vector>

namespace documents {

class RandomDocuments {
public:
  explicit RandomDocuments(unsigned seed) : random_(seed) {}

  size_t below(size_t end) {
    return random_() % end;
  }
  std::string pick(std::initializer_list<const char *> texts) {
    return *(texts.begin() + below(texts.size()));
  }

  std::string text() {
    std::string document;
    size_t kind = below(12);
    if (kind == 0)
      return noise();
    if (kind == 1)
      return shortLines();
    if (kind == 2)
      return containers();
    // A block in front moves the others: where a text stands can matter to md4c.
    if (kind == 3)
      document = std::string(below(260), 'w') + "\n\n";
    for (size_t count = 1 + below(7); count > 0; count--) {
      switch (below(9)) {
        case 0:
        case 1:
          document += list(0);
          break;
        case 2:
          document += table();
          break;
        case 3:
          document += steps();
          break;
        case 4:
          document += code();
          break;
        case 5:
          if (below(3) == 0)
            document += below(8) == 0 ? longDefinition() : definition();
          break;
        default:
          document += block() + "\n";
      }
      document += pick({"\n", "\n", "\n", "", "\n\n", "  \n", "\n\n\n"});
    }
    if (below(8) == 0)
      document += pick(
          {"[a]: http://la", "[b", "[b]:", "[c]: /c \"ti", "Text [a", "```", "$$", "| a", "- ", "1", "\r", "> ```"});
    if (below(10) == 0)
      document = withCarriageReturns(document);
    return below(6) == 0 ? withReferences(document) : document;
  }

  // Text cut into pieces, also inside characters. `size` 0: pieces of many sizes.
  std::vector<std::string> pieces(const std::string &text, size_t size = 0) {
    std::vector<std::string> pieces;
    size_t most = size != 0 ? size : (below(3) == 0 ? 4 : below(2) == 0 ? 30 : 300);
    for (size_t at = 0; at < text.size();) {
      size_t length = size != 0 ? size : 1 + below(most);
      pieces.push_back(text.substr(at, length));
      at += length;
    }
    return pieces;
  }

  Markdown::DocumentOptions options() {
    using Markdown::StreamingBlockMode;
    Markdown::DocumentOptions options;
    auto mode = [&] { return below(4) == 0 ? StreamingBlockMode::Hidden : StreamingBlockMode::Progressive; };
    options.blocks.tableMode = mode();
    options.blocks.codeBlockMode = mode();
    options.blocks.mediaMode = mode();
    options.blocks.tables = below(5) != 0;
    options.flags.underline = below(4) == 0;
    options.flags.latexMath = below(2) == 0;
    options.flags.superscript = below(4) == 0;
    options.flags.subscript = below(4) == 0;
    options.flags.strikethrough = below(2) == 0;
    options.flags.highlight = below(4) == 0;
    options.flags.permissiveAutolinks = below(4) != 0;
    options.flags.hardSoftBreaks = below(4) == 0;
    options.flags.preserveBlankLines = below(4) == 0;
    options.flags.admonitions = below(3) != 0;
    return options;
  }

private:
  // A character reference: for md4c text, whatever it stands for, and letters only behind the parser. Above all for
  // what a parser may write into a text or look for in it, and some that are none.
  std::string reference() {
    return pick({"&#120;",  "&#120;",     "&#x78;",   "&#X78;", "&#0120;", "&#96;",       "&grave;",   "&#126;",
                 "&#91;",   "&lbrack;",   "&#93;",    "&#x5D;", "&#58;",   "&colon;",     "&lt;",      "&#60;",
                 "&gt;",    "&#62;",      "&#45;",    "&#42;",  "&ast;",   "&#124;",      "&vert;",    "&#10;",
                 "&#xA;",   "&NewLine;",  "&#13;",    "&#9;",   "&Tab;",   "&#32;",       "&nbsp;",    "&amp;",
                 "&#38;",   "&bsol;",     "&dollar;", "&num;",  "&quot;",  "&#33;",       "&#0;",      "&#xD800;",
                 "&fjlig;", "&#x10FFFF;", "&#120",    "&#;",    "&#x;",    "&#x78",       "&x;",       "&nosuch;",
                 "&",       "&#",         "&#x",      "&#12",   "&copy",   "&#99999999;", "&amp;#120;"});
  }

  // HTML that stays open, where only md4c takes it for HTML: behind a tab.
  std::string unseenHtml() {
    return below(2) == 0 ? ""
                         : pick({"\t<pre", "\t<!--", "    <?", "\t<script>", "\t<div>"}) + "\n\nb" +
                               pick({"", "\n\n</pre>", "\n\n-->", "\n\nc\n\n?>"});
  }

  // Some or all of the characters as references to them.
  std::string withReferences(const std::string &text) {
    std::string out;
    const size_t rate = below(4) == 0 ? 1 : 2 + below(30);
    for (char ch : text) {
      const unsigned code = static_cast<unsigned char>(ch);
      if ((code & 0xC0) != 0x80 && below(60) == 0)
        out += reference();
      if ((code & 0xC0) != 0x80 && below(300) == 0)
        out += '\0'; // md4c leaves it out
      if (code >= 0x80 || ch == '\n' || ch == '\r' || below(rate) != 0)
        out += ch;
      else if (below(2) == 0)
        out += "&#" + std::to_string(code) + ";";
      else
        out += std::string("&#x") + "0123456789abcdef"[code / 16] + "0123456789abcdef"[code % 16] + ";";
    }
    return out;
  }

  // Syntax without sense.
  std::string noise() {
    std::string out;
    for (size_t count = below(150); count > 0; count--)
      out += below(12) == 0
                 ? reference()
                 : pick({" ",   " ",   "  ",   "    ", "\n",  "\n",   "\n",  "\n\n",        "- ",    "* ",     "-",
                         "1. ", "2)",  "`",    "```",  "~~~", "> ",   ">",   "|",           "| a |", "|---|",  "[",
                         "]",   "[a]", "[a]:", "(",    ")",   ":",    "#",   "# ",          "a",     "b c",    "$",
                         "$$",  "~",   "_",    "**",   "<",   "<!--", "-->", "<div>",       "<pre>", "</pre>", "!",
                         "\t",  "\\",  "\"",   "=",    "===", "||",   "ż",   "👩‍👧", "x\n",   "\r\n"});
    return out;
  }

  // Quotes and lists in each other, line by line: with tabs, blank lines with and without their markers, and lines
  // that go on without them.
  std::string containers() {
    std::string out = below(3) == 0 ? "" : std::string(below(260), 'w') + "\n\n";
    std::string begin, next; // what stands in front of the first line of a block, and of the others
    for (size_t count = 3 + below(20); count > 0; count--) {
      if (next.size() > 12 || below(6) == 0)
        begin = next = "";
      if (below(3) == 0) {
        const std::string marker = pick({"> ", "> ", ">", ">\t", "- ", "- ", "-\t", "1. ", "12) ", "-   ", "   - "});
        begin = next + marker;
        next += marker.find('>') != std::string::npos ? marker : below(5) == 0 ? "\t" : std::string(marker.size(), ' ');
      }
      out += begin + inlineText() + "\n";
      begin = next;
      for (size_t blank = below(2) == 0 ? below(4) : 0; blank > 0; blank--)
        out += pick({"\n", "", " "}) + next.substr(0, next.find_last_of('>') + 1) + "\n";
      if (below(4) == 0)
        out += (below(3) == 0 ? "" : next) +
               pick({"  more", "more", "    more", "\tmore", "```", "# h", "[a]: /x", "| a |"}) + "\n";
    }
    return out;
  }

  // Few lines of the kind that lists, quotes and code are told apart by.
  std::string shortLines() {
    std::string out;
    for (size_t count = 2 + below(12); count > 0; count--) {
      if (below(8) == 0)
        out += reference() + pick({"\n", "\n\n", "", "x\n\n"});
      out += std::string(pick({"", "", "", " ", "  ", "  ", "   ", "    ", "      "}));
      for (size_t markers = below(3); markers > 0; markers--)
        out += pick({"- ", "- ", "- ", "* ", "1. ", "2. ", "3) ", "> ", "-   "});
      out += pick({"",        "",    "",      "a",     "b c",        "x",     "[ ]",    "[x] t",
                   "[ ] u",   "```", "```",   "~~~",   "# h",        "***",   "---",    "| a |",
                   "|---|",   "$$",  "$$y$$", "<div>", "<!-- c -->", "<pre>", "</pre>", "<video src=\"v\">",
                   "[a]: /x", "[a]", "===",   "**b",   "`c",         "1986.", "\t<pre", "\t<!--",
                   "<?",      "-->"}) +
             "\n";
      if (below(3) == 0)
        out += pick({"\n", "\n", "\n\n", " \n"});
    }
    return out;
  }

  std::string inlineText() {
    if (below(15) == 0)
      return pick({"", "", "x", "a "}) + reference() + pick({"", "", "x", " b"});
    return pick({"one",
                 "a **b** c",
                 "`x`",
                 "it *is*",
                 "*it",
                 "~~s~~ t",
                 "[l](u)",
                 "w **open",
                 "`tick",
                 "***",
                 "a\\",
                 "<b>h</b>",
                 "[a] and [b][a]",
                 "see [the b][b]",
                 "$x^2$ m",
                 "a $open",
                 "||spoiler|| s",
                 "||open",
                 "==mark==",
                 "x^2^ and H~2~O",
                 "![i](http://e.com/i.png)",
                 "![i](http",
                 "[text](http://e",
                 "1986. year",
                 "ends with a | pipe",
                 "https://e.com/bare",
                 "مرحبا **بالعالم** ok",
                 "中文**加粗**文字",
                 "👩‍👩‍👧 family 🇵🇱",
                 "é combining é",
                 "two  \nlines",
                 "soft\nbreak",
                 "_under_ __double__",
                 "x * y * z",
                 "&amp; &#42; &copy;",
                 "~one~",
                 "a_b_c"});
  }

  std::string block() {
    if (below(15) == 0)
      return pick({"", "", "", "x"}) + reference() + pick({"", "", "x", "&#120;"}) + pick({"", "", "\n\n", "\n"}) +
             unseenHtml();
    return pick({"Text here.",
                 "A paragraph with **bold**, `code` and a [link](https://e.com/x).",
                 "# Head",
                 "## Head [a]",
                 "Setext\n===",
                 "Setext\n---",
                 "> quote\n> - q1\n> - q2",
                 "> ```\n> code\n>\n> more\n> ```",
                 "> ```\n> open",
                 "> [!NOTE]\n> Note\n>\n> two.",
                 "> [!tip]",
                 "***",
                 "- - -",
                 "---",
                 "<div>\n\nin\n\n</div>",
                 "<div>\n```\n</div>",
                 "<!-- c\n\nd -->",
                 "<pre>\na\n\n[a]: /pre\n</pre>",
                 "<video src=\"https://e.com/v.mp4\"></video>",
                 "<video\n  src=\"https://e.com/v.mp4\">",
                 "$$\nx^2\n$$",
                 "$$\nx +\n\ny\n$$",
                 "$$x$$",
                 "Text $$x$$\nmore",
                 "$$\nopen",
                 "![i](https://e.com/a.png)",
                 "[file](https://e.com/f.pdf)",
                 "    indented code\n\n    more",
                 "**Bold** start",
                 "*it* start",
                 "2024 was a year",
                 "1.5 million",
                 "-5 degrees",
                 "+x",
                 "[a] starts",
                 "[link](http://e.com) starts",
                 "`code` starts",
                 "``` not ` a fence",
                 "~~struck~~ starts",
                 "| no table |",
                 "| a | b\nno table",
                 "||spoiler|| starts",
                 "مرحبا بالعالم",
                 "第一段。",
                 "Line\\\nbreak",
                 "See [a], [b][b], [c][].",
                 "x",
                 "\\[a]: /x",
                 "[x\n\ny]: /z",
                 "a\n```\nfence after text\n```",
                 "Text\n- list after text\n- two"});
  }

  std::string list(size_t depth) {
    std::string indent(depth, ' '), out;
    bool ordered = below(3) == 0;
    std::string bullet = pick({"- ", "- ", "* ", "+ ", "-   "});
    size_t number = below(4) != 0 ? 1 : below(200);
    bool loose = below(4) == 0;
    for (size_t i = 0, items = 1 + below(depth == 0 ? 9 : 4); i < items; i++) {
      std::string marker = ordered ? std::to_string(number + i) + (below(12) != 0 ? ". " : ") ")
                                   : (below(25) != 0 ? bullet : pick({"- ", "* ", "+ "}));
      std::string inside(depth + marker.size(), ' ');
      out += indent + (below(20) == 0 ? " " : "") + marker +
             (below(10) == 0 ? pick({"", "[ ] task", "[x] done", "[ ]", "[x] ", "- same line", "- -", ">", "> q", "***",
                                     "$$x$$", "    code", "[a]: http://in", "# head", "<div>",
                                     "<video src=\"https://e.com/v.mp4\"></video>", "| a |"})
                             : inlineText()) +
             "\n";
      if (loose || below(12) == 0)
        out += "\n";
      switch (below(12)) {
        case 0:
          if (depth < 6)
            out += list(depth + marker.size());
          break;
        case 1:
          out += "\n" + inside + "second paragraph\n";
          break;
        case 2:
          out += inside + "```js\n" + inside + "code\n" + inside + "- no\n\n" + inside + "```\n";
          break;
        case 3:
          out += pick({"lazy line\n", "\n\n", "  two in\n", "\n  two in\n", "```\nnot in it\n```\n"});
          break;
        case 4:
          if (below(4) == 0)
            out += pick({"[a]: http://x\n", "<!-- c -->\n", "\n<div>\nh\n</div>\n\n", "---\n", "# head\n", "$$\n"});
          break;
        default:
          break;
      }
    }
    return out;
  }

  // Steps as models write them: a bold line, then code that stands three spaces in, which is not enough from
  // step 10 on.
  std::string steps() {
    std::string out;
    size_t first = below(2) == 0 ? 1 : 7;
    for (size_t i = first, end = first + 1 + below(6); i < end; i++) {
      out += std::to_string(i) + ". **Step " + std::to_string(i) + "**: " + inlineText() + "\n" + pick({"", "\n"});
      if (below(3) != 0)
        out += "   ```" + pick({"bash", "", "ts"}) + "\n   run --now\n   # " + inlineText() + "\n   ```\n" +
               pick({"", "\n"});
      if (below(4) == 0)
        out += "   - sub\n   - two\n" + pick({"", "\n"});
    }
    return out;
  }

  // md4c stops to resolve links when what they refer to is much more than the text, and takes a table with many
  // columns and hardly any cells for none.
  std::string longDefinition() {
    std::string out = "[a]: http://e.com/" + std::string(below(1500), 'p') + "\n\n";
    for (size_t count = below(70); count > 0; count--)
      out += pick({"[a] ", "[a]", "[x][a] ", "- [a]\n", "\n\n"});
    return out + "\n";
  }
  std::string sparseTable() {
    std::string out = "|", line = "|";
    for (size_t columns = 30 + below(20); columns > 0; columns--) {
      out += "a|";
      line += "-|";
    }
    out += "\n" + line + "\n";
    for (size_t rows = 80 + below(80); rows > 0; rows--)
      out += pick({"|\n", "|a\n", "|a|b|\n"});
    return out;
  }

  std::string table() {
    if (below(60) == 0)
      return sparseTable();
    size_t columns = 1 + below(4), rows = below(12);
    auto row = [&](size_t count, bool pipes) {
      std::string line = pipes ? "|" : "";
      for (size_t i = 0; i < count; i++) {
        line += pick({" a ", " **b** ", " `x|y` ", " c \\| d ", "", " *it", " **open ", " [l](u) ", " [a] ", " 12.5 ",
                      " ||s|| ", " $x$ ", " ~~s~~", " `tick ", " long text here ", " [open", " 中文 ", " ***"});
        if (pipes || i + 1 < count)
          line += "|";
      }
      return line + "\n";
    };
    std::string out = row(columns, true) + "|";
    for (size_t i = 0; i < columns; i++)
      out += pick({"---|", ":--|", ":-:|", "--:|"});
    out += "\n";
    for (size_t i = 0; i < rows; i++) {
      out += row(below(6) != 0 ? columns : 1 + below(5), below(8) != 0);
      if (below(40) == 0)
        out += pick({"no pipes here\n", "# head\n", "- li\n", "> q\n", "```\ncode\n```\n", "[a]: http://x\n", "***\n"});
    }
    return out;
  }

  std::string code() {
    std::string fence = pick({"```", "```", "~~~", "````"});
    std::string out = fence + pick({"js", "", "ts title=\"x\""}) + "\n";
    for (size_t i = 0, lines = below(4) == 0 ? below(90) : below(6); i < lines; i++)
      out += pick({"const a = 1;", "", "  indented", "- item", "| a | b |", "# no head", "[key: string]: number;", "$$",
                   "<div>", "ż ó ł ć", "`tick`", "a much longer line of code that goes on for a while"}) +
             std::string("\n");
    return below(5) == 0 ? out : out + fence + "\n";
  }

  // Definitions of every kind, also where none can be.
  std::string definition() {
    return pick({"[a]: http://one\n",
                 "[a]: http://two \"T\"\n",
                 "[b]: http://b 'x'\n",
                 "[c]: /c\n",
                 "[a]: http://one\n[b]: http://b\n[c]: /c\n",
                 "[A]: http://upper\n",
                 " [a]: http://indent\n",
                 "[a]:\nhttp://next\n",
                 "[a]: http://x\n\"title\"\n",
                 "[a]: <http://angle>\n",
                 "[a]: http://p(1)\n",
                 "[^1]: note\n",
                 "[^1]: a longer note\n",
                 "[^1]: One note.\n[^2]: Another \"note\" here.\n",
                 "[Note]: this is a draft.\n",
                 "- [Required]: must be set\n",
                 "[a]: x(1) two\n",
                 "[a]: /x (t) two\n",
                 "- [a]: http://in\n",
                 "> [a]: http://quote\n",
                 "[a\nb]: http://two\n",
                 "[c]: /c trailing\n",
                 "[b]: http://b\nText right after.\n",
                 "<div>\n[a]: http://html\n</div>\n",
                 "    [a]: http://codeblock\n",
                 "[]: http://e\n",
                 "[a] : http://space\n",
                 "[Note]:\n",
                 "[ ]: /x\n",
                 "[a]: /x\fy\n",
                 "[ж]: /ru\n",
                 "[a]: some words here\n",
                 "[b]:   http://b   \n",
                 "[a]: /x\n===\n",
                 "[a]: /x\n---\n",
                 "[a]: /x\n- item\n",
                 "[&#120;]: /x\n",
                 "[&nbsp;]: /x\n",
                 "[a&#93;: /x\n",
                 "&#91;a]: /x\n",
                 "[a]&#58; /x\n",
                 "[a]: /&#120;?a&amp;b \"&quot;\"\n",
                 "[a]: /x &quot;t&quot;\n"});
  }

  std::string withCarriageReturns(const std::string &text) {
    std::string out;
    bool all = below(6) != 0;
    for (char ch : text) {
      if (ch == '\n' && (all || below(3) == 0))
        out += '\r';
      if (ch == '\n' && !all && below(40) == 0)
        out += '\r';
      else
        out += ch;
    }
    return out;
  }

  std::mt19937 random_;
};

} // namespace documents
