// Seeded fuzz tests; a failure names its seed, to pin in fixtures/input.
//  * parse(serialize(model)) gives a random editor model back.
//  * Any markdown settles within three round trips and keeps its text.
#include "InputInternal.hpp"
#include "TestSupport.hpp"
#include "doctest/doctest.h"
#include <algorithm>
#include <climits>
#include <cstdint>
#include <map>
#include <set>
#include <sstream>

using namespace TestSupport;

namespace {

// mulberry32.
class Rng {
public:
  explicit Rng(uint32_t seed) : state_(seed) {}

  double next() {
    state_ += 0x6D2B79F5u;
    uint32_t t = (state_ ^ (state_ >> 15)) * (1u | state_);
    t = (t + ((t ^ (t >> 7)) * (61u | t))) ^ t;
    return (t ^ (t >> 14)) / 4294967296.0;
  }

  size_t pick(size_t n) {
    return static_cast<size_t>(next() * static_cast<double>(n));
  }

  bool chance(double p) {
    return next() < p;
  }

private:
  uint32_t state_;
};

// Pieces of plain text. Heavy in what markdown reads as syntax.
const std::u16string kMarkupPieces[] = {u"*",  u"_",  u"~",  u"|",  u"[",  u"]",     u"#",   u"-",   u"+",  u">",
                                        u"1.", u"2)", u"\\", u"&",  u"`",  u"<",     u"!",   u"=",   u"(",  u")",
                                        u"**", u"__", u"~~", u"||", u"](", u"&amp;", u"10.", u"---", u"```"};
const std::u16string kWordPieces[] = {u"a", u"bc", u"xyz", u"foo", u"7", u"snake_case", u"x1"};
// Only in the rough mode: text where a delimiter often cannot work.
const std::u16string kRoughPieces[] = {u"日本", u"「引用」", u"です", u"\U0001F600", u"\U0001F1F5\U0001F1F1",
                                       u"é",    u"\"",       u".",    u",",          u":",
                                       u"(x)",  u"'s"};
const std::u16string kUrls[] = {u"https://x.dev/a", u"https://x.dev/a b", u"a(b", u"a)b", u"a\\", u"x<y>z", u"u"};

struct Word {
  size_t start = 0;
  size_t end = 0;
  bool alphanumeric = false;
};

struct Model {
  std::u16string text;
  std::vector<FormattingRange> ranges;
  std::vector<BlockRange> blocks;
};

struct Line {
  enum Kind { Empty, Paragraph, Heading, Unordered, Ordered, Quote } kind = Paragraph;
  int headingLevel = 1;
  uint8_t level = 0;
  uint32_t ordinal = 1;
  std::u16string text;
  std::vector<Word> words; // offsets within `text`
};

bool isAlphanumericWord(const std::u16string &piece) {
  for (char16_t c : piece) {
    if (!((c >= u'a' && c <= u'z') || (c >= u'0' && c <= u'9'))) {
      return false;
    }
  }
  return true;
}

Line makeTextLine(Rng &rng, Line::Kind kind, bool rough) {
  Line line;
  line.kind = kind;
  // Leading whitespace is text the document keeps.
  if (rng.chance(0.08)) {
    line.text.append(1 + rng.pick(5), u' ');
  }
  const size_t words = 1 + rng.pick(4);
  for (size_t w = 0; w < words; w++) {
    if (w > 0) {
      line.text.push_back(u' ');
    }
    Word word;
    word.start = line.text.size();
    const bool styleable = rng.chance(0.6);
    const size_t pieces = 1 + rng.pick(3);
    word.alphanumeric = true;
    for (size_t p = 0; p < pieces; p++) {
      const std::u16string *piece;
      if (styleable && !rough) {
        piece = &kWordPieces[rng.pick(std::size(kWordPieces))];
      } else if (rough && rng.chance(0.3)) {
        piece = &kRoughPieces[rng.pick(std::size(kRoughPieces))];
      } else if (rng.chance(0.3)) {
        piece = &kWordPieces[rng.pick(std::size(kWordPieces))];
      } else {
        piece = &kMarkupPieces[rng.pick(std::size(kMarkupPieces))];
      }
      word.alphanumeric = word.alphanumeric && isAlphanumericWord(*piece);
      line.text += *piece;
    }
    word.end = line.text.size();
    line.words.push_back(word);
  }
  return line;
}

// A random model that is canonical by construction. `rough` lets styles start
// and end anywhere, where a delimiter often cannot work.
Model makeModel(uint32_t seed, bool rough) {
  Rng rng(seed);
  const size_t lineCount = 1 + rng.pick(7);
  std::vector<Line> lines;
  for (size_t i = 0; i < lineCount; i++) {
    const bool edge = i == 0 || i + 1 == lineCount;
    const double roll = rng.next();
    if (!edge && roll < 0.15) {
      lines.push_back(Line{});
      lines.back().kind = Line::Empty;
      continue;
    }
    Line::Kind kind = Line::Paragraph;
    if (roll >= 0.35 && roll < 0.5) {
      kind = Line::Quote;
    } else if (roll >= 0.5 && roll < 0.65) {
      kind = Line::Heading;
    } else if (roll >= 0.65 && roll < 0.85) {
      kind = Line::Unordered;
    } else if (roll >= 0.85) {
      kind = Line::Ordered;
    }
    Line line = makeTextLine(rng, kind, rough);
    line.headingLevel = 1 + static_cast<int>(rng.pick(6));
    line.level = static_cast<uint8_t>(rng.pick(3));
    lines.push_back(std::move(line));
  }

  const auto compose = [&](Model &model) {
    model.text.clear();
    model.blocks.clear();
    for (size_t i = 0; i < lines.size(); i++) {
      if (i > 0) {
        model.text.push_back(u'\n');
      }
      const Line &line = lines[i];
      BlockRange block;
      block.start = static_cast<uint32_t>(model.text.size());
      block.end = static_cast<uint32_t>(model.text.size() + line.text.size());
      if (line.kind == Line::Heading) {
        block.type = static_cast<BlockType>(static_cast<int>(BlockType::H1) + line.headingLevel - 1);
        block.level = static_cast<uint8_t>(line.headingLevel);
      } else if (line.kind == Line::Unordered || line.kind == Line::Ordered) {
        block.type = line.kind == Line::Unordered ? BlockType::UnorderedListItem : BlockType::OrderedListItem;
        block.level = line.level;
        block.ordinal = line.ordinal;
      } else if (line.kind == Line::Quote) {
        block.type = BlockType::Blockquote;
      } else {
        model.text += line.text;
        continue;
      }
      model.text += line.text;
      model.blocks.push_back(block);
    }
  };

  // The levels and ordinals a block store would settle on.
  Model model;
  compose(model);
  normalizeListMetadata(model.blocks);
  {
    size_t next = 0;
    for (Line &line : lines) {
      if (line.kind == Line::Unordered || line.kind == Line::Ordered) {
        line.level = model.blocks[next].level;
        line.ordinal = model.blocks[next].ordinal;
        next++;
      } else if (line.kind == Line::Heading || line.kind == Line::Quote) {
        next++;
      }
    }
  }

  // Some items empty: only between items and not above a paragraph (see
  // known-limitations.json).
  const auto paragraphFollows = [&](size_t index) {
    for (size_t next = index + 1; next < lines.size(); next++) {
      if (lines[next].kind != Line::Empty) {
        return lines[next].kind == Line::Paragraph;
      }
    }
    return false;
  };
  int previousDepth = -1;
  bool previousWasItem = false;
  for (size_t index = 0; index < lines.size(); index++) {
    Line &line = lines[index];
    const bool item = line.kind == Line::Unordered || line.kind == Line::Ordered;
    if (item && rng.chance(0.15) && previousDepth >= line.level && previousWasItem && !paragraphFollows(index)) {
      line.text.clear();
      line.words.clear();
    }
    if (line.kind == Line::Quote && rng.chance(0.2)) {
      line.text.clear();
      line.words.clear();
    }
    previousWasItem = item;
    previousDepth = item ? line.level : line.kind == Line::Heading || line.kind == Line::Quote ? INT_MAX : -1;
  }
  compose(model);
  normalizeListMetadata(model.blocks);

  // Formatting over whole words (safe) or anywhere (rough).
  std::vector<size_t> lineOffsets;
  {
    size_t offset = 0;
    for (const Line &line : lines) {
      lineOffsets.push_back(offset);
      offset += line.text.size() + 1;
    }
  }
  std::vector<Word> words;
  for (size_t i = 0; i < lines.size(); i++) {
    for (Word word : lines[i].words) {
      word.start += lineOffsets[i];
      word.end += lineOffsets[i];
      words.push_back(word);
    }
  }
  if (!words.empty()) {
    bool hasLink = false;
    for (size_t n = 1 + rng.pick(4); n > 0; n--) {
      FormattingRange range;
      range.type = static_cast<StyleType>(rng.pick(6));
      if (range.type == StyleType::Link) {
        if (hasLink) {
          continue;
        }
        hasLink = true;
        range.url = kUrls[rng.pick(std::size(kUrls))];
      }
      if (rough) {
        // Anywhere, on code point boundaries.
        std::vector<size_t> points{0};
        for (size_t i = 0; i < model.text.size(); i++) {
          const bool pairHead = model.text[i] >= 0xD800 && model.text[i] <= 0xDBFF;
          if (!pairHead) {
            points.push_back(i + 1);
          }
        }
        const size_t a = points[rng.pick(points.size())];
        const size_t b = points[rng.pick(points.size())];
        if (a == b) {
          continue;
        }
        range.start = static_cast<uint32_t>(std::min(a, b));
        range.end = static_cast<uint32_t>(std::max(a, b));
      } else {
        const size_t first = rng.pick(words.size());
        const size_t last = first + rng.pick(std::min<size_t>(3, words.size() - first));
        if (!words[first].alphanumeric || !words[last].alphanumeric) {
          continue;
        }
        range.start = static_cast<uint32_t>(words[first].start);
        range.end = static_cast<uint32_t>(words[last].end);
      }
      model.ranges.push_back(std::move(range));
    }
  }
  model.ranges = normalizeFormattingRanges(std::move(model.ranges));
  return model;
}

// Per non-whitespace character, the sorted styles covering it.
std::vector<std::string> stylesPerCharacter(std::u16string_view text, const std::vector<FormattingRange> &ranges) {
  static const char *const names[] = {"strong", "em", "underline", "strikethrough", "link", "spoiler", "image"};
  std::vector<std::string> out;
  for (size_t i = 0; i < text.size(); i++) {
    if (text[i] == u' ' || text[i] == u'\n' || text[i] == u'\t' || text[i] == u' ') {
      continue;
    }
    std::set<std::string> styles;
    for (const FormattingRange &r : ranges) {
      if (r.start <= i && i < r.end) {
        if (r.type == StyleType::Link) {
          styles.insert("link(" + Markdown::toUtf8(r.url) + ")");
        } else if (r.type == StyleType::Image) {
          styles.insert("image(" + Markdown::toUtf8(r.url) + "|" + Markdown::toUtf8(r.alt) + ")");
        } else {
          styles.insert(names[static_cast<int>(r.type)]);
        }
      }
    }
    std::string joined = Markdown::toUtf8(text.substr(i, 1)) + "\x01";
    for (const std::string &s : styles) {
      joined += s + ",";
    }
    out.push_back(joined);
  }
  return out;
}

std::string describe(const std::vector<BlockRange> &blocks) {
  std::ostringstream out;
  for (const BlockRange &b : blocks) {
    out << int(b.type) << (b.checked ? "x" : "") << ":" << b.start << "-" << b.end << "/" << int(b.level) << "#"
        << b.ordinal << "(" << Markdown::toUtf8(b.language) << ")(" << Markdown::toUtf8(b.alignments) << ") ";
  }
  return out.str();
}

// Styles per character that the parse added over the model's: never allowed. The
// other way round - a style the serializer had to drop - is by design.
bool addsNoStyle(std::u16string_view text, const std::vector<FormattingRange> &model,
                 const std::vector<FormattingRange> &parsed) {
  const auto expected = stylesPerCharacter(text, model);
  const auto actual = stylesPerCharacter(text, parsed);
  if (expected.size() != actual.size()) {
    return false;
  }
  for (size_t i = 0; i < actual.size(); i++) {
    std::set<std::string> allowed;
    std::stringstream had(expected[i].substr(expected[i].find('\x01') + 1));
    for (std::string s; std::getline(had, s, ',');) {
      allowed.insert(s);
    }
    std::stringstream kept(actual[i].substr(actual[i].find('\x01') + 1));
    for (std::string s; std::getline(kept, s, ',');) {
      if (!allowed.count(s)) {
        return false;
      }
    }
  }
  return true;
}

const std::u16string kAlts[] = {u"",    u"a cat",     u"a]b", u"*x* _y_",         u"[a](b)",
                                u"a\\", u"&amp; <b>", u"# a", u"日本 \U0001F600", u"!"};

Model withImages(Model model, uint32_t seed, bool rough) {
  Rng rng(seed ^ 0x9E3779B9u);
  for (size_t n = 1 + rng.pick(4); n > 0; n--) {
    size_t at = rng.pick(model.text.size() + 1);
    if (at < model.text.size() && model.text[at] >= 0xDC00 && model.text[at] <= 0xDFFF) {
      at++;
    }
    const bool atStyleEdge = std::any_of(model.ranges.begin(), model.ranges.end(), [&](const FormattingRange &range) {
      return range.type != StyleType::Image && (range.start == at || range.end == at);
    });
    if (atStyleEdge && !rough) {
      continue;
    }
    model.text.insert(at, 1, kImagePlaceholder);
    for (FormattingRange &range : model.ranges) {
      range.start += range.start >= at ? 1 : 0;
      range.end += range.end > at ? 1 : 0;
    }
    for (BlockRange &block : model.blocks) {
      block.start += block.start > at ? 1 : 0;
      block.end += block.end >= at ? 1 : 0;
    }
    FormattingRange image;
    image.type = StyleType::Image;
    image.start = static_cast<uint32_t>(at);
    image.end = image.start + 1;
    image.url = kUrls[rng.pick(std::size(kUrls))];
    image.alt = kAlts[rng.pick(std::size(kAlts))];
    model.ranges.push_back(std::move(image));
  }
  return model;
}

std::vector<FormattingRange> imagesOf(std::vector<FormattingRange> ranges) {
  ranges.erase(std::remove_if(ranges.begin(), ranges.end(),
                              [](const FormattingRange &range) { return range.type != StyleType::Image; }),
               ranges.end());
  std::stable_sort(ranges.begin(), ranges.end(),
                   [](const FormattingRange &a, const FormattingRange &b) { return a.start < b.start; });
  return ranges;
}

const std::u16string kLanguages[] = {u"", u"", u"js", u"c++", u"objective-c"};

Model withCodeBlocks(Model model, uint32_t seed) {
  Rng rng(seed ^ 0x51ED270Bu);
  const std::vector<size_t> lineStarts = lineStartsOf(model.text);
  std::vector<BlockRange> blocks;
  std::vector<FormattingRange> ranges;
  size_t next = 0;
  bool inCode = false;
  std::u16string language;
  for (size_t line = 0; line < lineStarts.size(); line++) {
    const uint32_t start = static_cast<uint32_t>(lineStarts[line]);
    const uint32_t end = static_cast<uint32_t>(lineEndOf(model.text, lineStarts, line));
    const BlockRange *block =
        next < model.blocks.size() && model.blocks[next].start == start ? &model.blocks[next] : nullptr;
    next += block != nullptr ? 1 : 0;
    const bool item =
        block != nullptr && (block->type == BlockType::UnorderedListItem || block->type == BlockType::OrderedListItem);
    if (item || !rng.chance(0.4)) {
      if (block != nullptr) {
        blocks.push_back(*block);
      }
      for (FormattingRange range : model.ranges) {
        range.start = std::max(range.start, start);
        range.end = std::min(range.end, end);
        if (range.start < range.end) {
          ranges.push_back(std::move(range));
        }
      }
      inCode = false;
      continue;
    }
    if (!inCode) {
      language = kLanguages[rng.pick(std::size(kLanguages))];
    }
    BlockRange code;
    code.type = BlockType::CodeBlock;
    code.start = start;
    code.end = end;
    code.language = language;
    blocks.push_back(std::move(code));
    inCode = true;
  }
  model.blocks = std::move(blocks);
  model.ranges = std::move(ranges);
  return model;
}

Model withTaskItems(Model model, uint32_t seed) {
  Rng rng(seed ^ 0x7A5C11E5u);
  for (BlockRange &block : model.blocks) {
    const bool item = block.type == BlockType::UnorderedListItem || block.type == BlockType::OrderedListItem;
    if (item && rng.chance(0.6)) {
      block.type = BlockType::TaskListItem;
      block.checked = rng.chance(0.5);
    }
  }
  normalizeListMetadata(model.blocks);
  return model;
}

Model withAdmonitions(Model model, uint32_t seed) {
  Rng rng(seed ^ 0xAD30171Fu);
  for (BlockRange &block : model.blocks) {
    if (block.type == BlockType::Blockquote && rng.chance(0.7)) {
      block.type = BlockType::Admonition;
      block.level = static_cast<uint8_t>(rng.pick(3));
    }
  }
  return model;
}

bool isEdgeBlank(char16_t c) {
  return c == u' ' || c == u'\t';
}

// Turns runs of lines into tables: every row of a run gets the same number of
// cells, cut at single spaces, and no cell starts or ends with one. List items
// stay, so the lists around them keep their shape.
Model withTables(Model model, uint32_t seed) {
  Rng rng(seed ^ 0x7AB1E5u);
  const std::vector<size_t> lineStarts = lineStartsOf(model.text);
  const size_t lineCount = lineStarts.size();
  std::vector<std::vector<size_t>> cuts(lineCount);
  std::vector<char> rows(lineCount, 0);
  std::vector<const BlockRange *> lineBlocks(lineCount, nullptr);
  size_t nextBlock = 0;
  for (size_t line = 0; line < lineCount; line++) {
    const size_t start = lineStarts[line];
    const size_t end = lineEndOf(model.text, lineStarts, line);
    if (nextBlock < model.blocks.size() && model.blocks[nextBlock].start == start) {
      lineBlocks[line] = &model.blocks[nextBlock++];
    }
    const BlockType type = lineBlocks[line] != nullptr ? lineBlocks[line]->type : BlockType::Paragraph;
    const bool item = type == BlockType::UnorderedListItem || type == BlockType::OrderedListItem;
    const std::u16string_view text = std::u16string_view(model.text).substr(start, end - start);
    const bool edgeBlank = !text.empty() && (isEdgeBlank(text.front()) || isEdgeBlank(text.back()));
    rows[line] = !item && !edgeBlank && text.find(u'\t') == std::u16string_view::npos && rng.chance(0.5);
    for (size_t i = 1; i + 1 < text.size(); i++) {
      if (text[i] == u' ' && !isEdgeBlank(text[i - 1]) && !isEdgeBlank(text[i + 1])) {
        cuts[line].push_back(start + i);
      }
    }
  }
  std::vector<BlockRange> blocks;
  for (size_t line = 0; line < lineCount;) {
    if (!rows[line]) {
      if (lineBlocks[line] != nullptr) {
        blocks.push_back(*lineBlocks[line]);
      }
      line++;
      continue;
    }
    size_t last = line;
    size_t columns = cuts[line].size() + 1;
    while (last + 1 < lineCount && rows[last + 1]) {
      last++;
      columns = std::min(columns, cuts[last].size() + 1);
    }
    columns = 1 + rng.pick(columns);
    std::u16string alignments;
    for (size_t column = 0; column < columns; column++) {
      alignments.push_back(u"-lcr"[rng.pick(4)]);
    }
    for (; line <= last; line++) {
      for (size_t cut = 0; cut + 1 < columns; cut++) {
        model.text[cuts[line][cut]] = kTableCellSeparator;
      }
      BlockRange row;
      row.type = BlockType::TableRow;
      row.start = static_cast<uint32_t>(lineStarts[line]);
      row.end = static_cast<uint32_t>(lineEndOf(model.text, lineStarts, line));
      row.alignments = alignments;
      blocks.push_back(std::move(row));
    }
  }
  model.blocks = std::move(blocks);
  return model;
}

constexpr uint32_t kModelSeeds = 3000;
constexpr uint32_t kMarkdownSeeds = 4000;

} // namespace

TEST_CASE("fuzz: text and blocks of a model come back, and styles on whole words exactly") {
  for (uint32_t seed = 1; seed <= kModelSeeds; seed++) {
    const Model model = makeModel(seed, false);
    const std::u16string markdown = serialize(model.text, model.ranges, model.blocks);
    const ParseResult parsed = parse(markdown);
    INFO("seed " << seed << ", markdown " << show(markdown));
    REQUIRE(show(parsed.plainText) == show(model.text));
    REQUIRE(describe(parsed.blockRanges) == describe(model.blocks));
    REQUIRE(stylesPerCharacter(parsed.plainText, parsed.formattingRanges) ==
            stylesPerCharacter(model.text, model.ranges));
  }
}

TEST_CASE("fuzz: styles anywhere never change the text or blocks and never add a style") {
  uint32_t skipped = 0;
  for (uint32_t seed = 1; seed <= kModelSeeds; seed++) {
    const Model model = makeModel(seed, true);
    const std::u16string markdown = serialize(model.text, model.ranges, model.blocks);
    // Known limitation (see known-limitations.json): bold and italic meeting at
    // one point give a run of four or more "*" that md4c can't pair back.
    if (markdown.find(u"****") != std::u16string::npos) {
      skipped++;
      continue;
    }
    const ParseResult parsed = parse(markdown);
    INFO("seed " << seed << ", markdown " << show(markdown));
    REQUIRE(show(parsed.plainText) == show(model.text));
    REQUIRE(describe(parsed.blockRanges) == describe(model.blocks));
    REQUIRE(addsNoStyle(model.text, model.ranges, parsed.formattingRanges));
  }
  CHECK(skipped < kModelSeeds / 10);
}

TEST_CASE("fuzz: images in a model come back, with its text, blocks and styles on whole words") {
  for (uint32_t seed = 1; seed <= kModelSeeds; seed++) {
    const Model model = withImages(makeModel(seed, false), seed, false);
    const std::u16string markdown = serialize(model.text, model.ranges, model.blocks);
    const ParseResult parsed = parse(markdown, kWithImages);
    INFO("seed " << seed << ", markdown " << show(markdown));
    REQUIRE(show(parsed.plainText) == show(model.text));
    REQUIRE(describe(parsed.blockRanges) == describe(model.blocks));
    REQUIRE(stylesPerCharacter(parsed.plainText, parsed.formattingRanges) ==
            stylesPerCharacter(model.text, model.ranges));
  }
}

TEST_CASE("fuzz: images survive styles anywhere, which never change the text or blocks and never add a style") {
  uint32_t skipped = 0;
  for (uint32_t seed = 1; seed <= kModelSeeds; seed++) {
    const Model model = withImages(makeModel(seed, true), seed, true);
    const std::u16string markdown = serialize(model.text, model.ranges, model.blocks);
    if (markdown.find(u"****") != std::u16string::npos) {
      skipped++;
      continue;
    }
    const ParseResult parsed = parse(markdown, kWithImages);
    INFO("seed " << seed << ", markdown " << show(markdown));
    REQUIRE(show(parsed.plainText) == show(model.text));
    REQUIRE(describe(parsed.blockRanges) == describe(model.blocks));
    REQUIRE(addsNoStyle(model.text, model.ranges, parsed.formattingRanges));
    const std::vector<FormattingRange> expected = imagesOf(model.ranges);
    const std::vector<FormattingRange> actual = imagesOf(parsed.formattingRanges);
    REQUIRE(actual.size() == expected.size());
    for (size_t i = 0; i < actual.size(); i++) {
      REQUIRE(actual[i].start == expected[i].start);
      REQUIRE(show(actual[i].url) == show(expected[i].url));
      REQUIRE(show(actual[i].alt) == show(expected[i].alt));
    }
  }
  CHECK(skipped < kModelSeeds / 10);
}

TEST_CASE("fuzz: code blocks in a model come back, with its text, blocks and styles on whole words") {
  for (uint32_t seed = 1; seed <= kModelSeeds; seed++) {
    const Model model = withCodeBlocks(makeModel(seed, false), seed);
    const std::u16string markdown = serialize(model.text, model.ranges, model.blocks);
    const ParseResult parsed = parse(markdown);
    INFO("seed " << seed << ", markdown " << show(markdown));
    REQUIRE(show(parsed.plainText) == show(model.text));
    REQUIRE(describe(parsed.blockRanges) == describe(model.blocks));
    REQUIRE(stylesPerCharacter(parsed.plainText, parsed.formattingRanges) ==
            stylesPerCharacter(model.text, model.ranges));
  }
}

TEST_CASE("fuzz: code blocks survive styles anywhere, which never change the text or blocks and never add a style") {
  uint32_t skipped = 0;
  for (uint32_t seed = 1; seed <= kModelSeeds; seed++) {
    const Model styled = makeModel(seed, true);
    const Model model = withCodeBlocks(styled, seed);
    const std::u16string markdown = serialize(model.text, styled.ranges, model.blocks);
    if (markdown.find(u"****") != std::u16string::npos) {
      skipped++;
      continue;
    }
    const ParseResult parsed = parse(markdown);
    INFO("seed " << seed << ", markdown " << show(markdown));
    REQUIRE(show(parsed.plainText) == show(model.text));
    REQUIRE(describe(parsed.blockRanges) == describe(model.blocks));
    REQUIRE(addsNoStyle(model.text, model.ranges, parsed.formattingRanges));
  }
  CHECK(skipped < kModelSeeds / 10);
}

TEST_CASE("fuzz: task items in a model come back, with its text, blocks and styles on whole words") {
  for (uint32_t seed = 1; seed <= kModelSeeds; seed++) {
    const Model model = withTaskItems(makeModel(seed, false), seed);
    const std::u16string markdown = serialize(model.text, model.ranges, model.blocks);
    const ParseResult parsed = parse(markdown);
    INFO("seed " << seed << ", markdown " << show(markdown));
    REQUIRE(show(parsed.plainText) == show(model.text));
    REQUIRE(describe(parsed.blockRanges) == describe(model.blocks));
    REQUIRE(stylesPerCharacter(parsed.plainText, parsed.formattingRanges) ==
            stylesPerCharacter(model.text, model.ranges));
  }
}

TEST_CASE("fuzz: task items survive styles anywhere, which never change the text or blocks and never add a style") {
  uint32_t skipped = 0;
  for (uint32_t seed = 1; seed <= kModelSeeds; seed++) {
    const Model model = withTaskItems(makeModel(seed, true), seed);
    const std::u16string markdown = serialize(model.text, model.ranges, model.blocks);
    if (markdown.find(u"****") != std::u16string::npos) {
      skipped++;
      continue;
    }
    const ParseResult parsed = parse(markdown);
    INFO("seed " << seed << ", markdown " << show(markdown));
    REQUIRE(show(parsed.plainText) == show(model.text));
    REQUIRE(describe(parsed.blockRanges) == describe(model.blocks));
    REQUIRE(addsNoStyle(model.text, model.ranges, parsed.formattingRanges));
  }
  CHECK(skipped < kModelSeeds / 10);
}

TEST_CASE("fuzz: admonitions in a model come back, with its text, blocks and styles on whole words") {
  for (uint32_t seed = 1; seed <= kModelSeeds; seed++) {
    const Model model = withAdmonitions(makeModel(seed, false), seed);
    const std::u16string markdown = serialize(model.text, model.ranges, model.blocks);
    const ParseResult parsed = parse(markdown);
    INFO("seed " << seed << ", markdown " << show(markdown));
    REQUIRE(show(parsed.plainText) == show(model.text));
    REQUIRE(describe(parsed.blockRanges) == describe(model.blocks));
    REQUIRE(stylesPerCharacter(parsed.plainText, parsed.formattingRanges) ==
            stylesPerCharacter(model.text, model.ranges));
  }
}

TEST_CASE("fuzz: admonitions survive styles anywhere, which never change the text or blocks and never add a style") {
  uint32_t skipped = 0;
  for (uint32_t seed = 1; seed <= kModelSeeds; seed++) {
    const Model model = withAdmonitions(makeModel(seed, true), seed);
    const std::u16string markdown = serialize(model.text, model.ranges, model.blocks);
    if (markdown.find(u"****") != std::u16string::npos) {
      skipped++;
      continue;
    }
    const ParseResult parsed = parse(markdown);
    INFO("seed " << seed << ", markdown " << show(markdown));
    REQUIRE(show(parsed.plainText) == show(model.text));
    REQUIRE(describe(parsed.blockRanges) == describe(model.blocks));
    REQUIRE(addsNoStyle(model.text, model.ranges, parsed.formattingRanges));
  }
  CHECK(skipped < kModelSeeds / 10);
}

TEST_CASE("fuzz: admonitions beside code blocks, task items and tables come back with the model's text and blocks") {
  for (uint32_t seed = 1; seed <= kModelSeeds; seed++) {
    Model model =
        withTables(withTaskItems(withCodeBlocks(withAdmonitions(makeModel(seed, false), seed), seed), seed), seed);
    normalizeListMetadata(model.blocks);
    const std::u16string markdown = serialize(model.text, model.ranges, model.blocks);
    const ParseResult parsed = parse(markdown);
    INFO("seed " << seed << ", markdown " << show(markdown));
    REQUIRE(show(parsed.plainText) == show(model.text));
    REQUIRE(describe(parsed.blockRanges) == describe(model.blocks));
  }
}

TEST_CASE("fuzz: tables in a model come back, with its text, blocks and styles on whole words") {
  for (uint32_t seed = 1; seed <= kModelSeeds; seed++) {
    const Model model = withTables(makeModel(seed, false), seed);
    const std::u16string markdown = serialize(model.text, model.ranges, model.blocks);
    const ParseResult parsed = parse(markdown);
    INFO("seed " << seed << ", markdown " << show(markdown));
    REQUIRE(show(parsed.plainText) == show(model.text));
    REQUIRE(describe(parsed.blockRanges) == describe(model.blocks));
    REQUIRE(stylesPerCharacter(parsed.plainText, parsed.formattingRanges) ==
            stylesPerCharacter(model.text, model.ranges));
  }
}

TEST_CASE("fuzz: tables survive styles anywhere, which never change the text or blocks and never add a style") {
  uint32_t skipped = 0;
  for (uint32_t seed = 1; seed <= kModelSeeds; seed++) {
    const Model model = withTables(makeModel(seed, true), seed);
    const std::u16string markdown = serialize(model.text, model.ranges, model.blocks);
    if (markdown.find(u"****") != std::u16string::npos) {
      skipped++;
      continue;
    }
    const ParseResult parsed = parse(markdown);
    INFO("seed " << seed << ", markdown " << show(markdown));
    REQUIRE(show(parsed.plainText) == show(model.text));
    REQUIRE(describe(parsed.blockRanges) == describe(model.blocks));
    REQUIRE(addsNoStyle(model.text, model.ranges, parsed.formattingRanges));
  }
  CHECK(skipped < kModelSeeds / 10);
}

namespace {

// Pieces of markdown, including all that it reads as syntax.
const std::u16string kSyntaxPieces[] = {u"*",
                                        u"**",
                                        u"_",
                                        u"~~",
                                        u"||",
                                        u"[",
                                        u"](u)",
                                        u"](<a b>)",
                                        u"]",
                                        u"#",
                                        u"## ",
                                        u"- ",
                                        u"+ ",
                                        u"1. ",
                                        u"10. ",
                                        u"2) ",
                                        u"> ",
                                        u"\n",
                                        u"\n\n",
                                        u"  ",
                                        u"\t",
                                        u"a",
                                        u"bc",
                                        u"x y",
                                        u" ",
                                        u"\\",
                                        u"&",
                                        u"&amp;",
                                        u"`",
                                        u"<",
                                        u"!",
                                        u"日本",
                                        u"\U0001F600",
                                        u".",
                                        u",",
                                        u"\"",
                                        u"(",
                                        u")",
                                        u"=",
                                        u"---",
                                        u"0",
                                        u"9. ",
                                        u"   - ",
                                        u"    - ",
                                        u" ",
                                        u"　",
                                        u"「",
                                        u"」",
                                        u"$",
                                        u"$$",
                                        u"<b>",
                                        u"```\n",
                                        u"| a | b |\n| - | - |\n"};

// The text without the spaces and tabs that end its lines.
std::u16string withoutTrailingBlanks(std::u16string text) {
  std::u16string out;
  for (size_t i = 0; i < text.size(); i++) {
    size_t end = i;
    while (end < text.size() && text[end] != u'\n') {
      end++;
    }
    size_t keep = end;
    while (keep > i && (text[keep - 1] == u' ' || text[keep - 1] == u'\t')) {
      keep--;
    }
    out.append(text, i, keep - i);
    if (end < text.size()) {
      out.push_back(u'\n');
    }
    i = end;
  }
  return out;
}

std::u16string randomMarkdown(uint32_t seed) {
  Rng rng(seed);
  std::u16string markdown;
  for (size_t n = 1 + rng.pick(18); n > 0; n--) {
    markdown += kSyntaxPieces[rng.pick(std::size(kSyntaxPieces))];
  }
  return markdown;
}

const std::u16string kImagePieces[] = {u"![",         u"![a](u)", u"![a b](<u v>)", u"![](u)",         u"![*a*](u)",
                                       u"](u \"t\")", u"\uFFFC",  u"![a][r]",       u"\n\n[r]: u\n\n", u"!"};

const std::u16string kCodePieces[] = {u"```\n",   u"\n```\n", u"~~~\n", u"```js\n", u"````\n", u"\n  ```\n",
                                      u"> ```\n", u"- ```\n", u"\n> ",  u"\n  ",    u"\n\t",   u"`"};

std::u16string randomCodeMarkdown(uint32_t seed) {
  Rng rng(seed);
  std::u16string markdown;
  for (size_t n = 1 + rng.pick(18); n > 0; n--) {
    markdown += rng.chance(0.3) ? kCodePieces[rng.pick(std::size(kCodePieces))]
                                : kSyntaxPieces[rng.pick(std::size(kSyntaxPieces))];
  }
  return markdown;
}

const std::u16string kTablePieces[] = {u"| ",  u" | ", u" |",     u" |\n", u"\n|-|-|\n", u"\n| :-- | --: |\n",
                                       u"|-|", u"\\|", u"\n> | ", u"\n| ", u"\n- | a |", u"\t"};

std::u16string randomTableMarkdown(uint32_t seed) {
  Rng rng(seed);
  std::u16string markdown;
  for (size_t n = 1 + rng.pick(18); n > 0; n--) {
    markdown += rng.chance(0.4) ? kTablePieces[rng.pick(std::size(kTablePieces))]
                                : kSyntaxPieces[rng.pick(std::size(kSyntaxPieces))];
  }
  return markdown;
}

const std::u16string kTaskPieces[] = {u"- [ ] ", u"- [x] ",  u"* [X] ",     u"1. [ ] ", u"[ ] ",
                                      u"[x]",    u"\n- [ ]", u"\n  - [x] ", u"\n"};

std::u16string randomTaskMarkdown(uint32_t seed) {
  Rng rng(seed);
  std::u16string markdown;
  for (size_t n = 1 + rng.pick(18); n > 0; n--) {
    markdown += rng.chance(0.3) ? kTaskPieces[rng.pick(std::size(kTaskPieces))]
                                : kSyntaxPieces[rng.pick(std::size(kSyntaxPieces))];
  }
  return markdown;
}

const std::u16string kAdmonitionPieces[] = {
    u"> [!NOTE]\n", u"> [!TIP]\n> ", u"\n> [!WARNING]\n> ", u"[!NOTE]",       u"> [!note]  \n", u"\n> ",
    u"\n>\n",       u"\n\n> ",       u">> [!TIP]\n",        u"- > [!NOTE]\n", u"[!CAUTION]\n"};

std::u16string randomAdmonitionMarkdown(uint32_t seed) {
  Rng rng(seed);
  std::u16string markdown;
  for (size_t n = 1 + rng.pick(18); n > 0; n--) {
    markdown += rng.chance(0.3) ? kAdmonitionPieces[rng.pick(std::size(kAdmonitionPieces))]
                                : kSyntaxPieces[rng.pick(std::size(kSyntaxPieces))];
  }
  return markdown;
}

std::u16string randomImageMarkdown(uint32_t seed) {
  Rng rng(seed);
  std::u16string markdown;
  for (size_t n = 1 + rng.pick(18); n > 0; n--) {
    markdown += rng.chance(0.3) ? kImagePieces[rng.pick(std::size(kImagePieces))]
                                : kSyntaxPieces[rng.pick(std::size(kSyntaxPieces))];
  }
  return markdown;
}

} // namespace

namespace {

// The non-empty lines without trailing spaces: what no import loses.
std::u16string comparable(const std::u16string &text) {
  const std::u16string lines = withoutTrailingBlanks(text);
  std::u16string out;
  for (size_t i = 0; i < lines.size();) {
    size_t end = lines.find(u'\n', i);
    end = end == std::u16string::npos ? lines.size() : end;
    if (end > i) {
      out.append(lines, i, end - i);
      out.push_back(u'\n');
    }
    i = end + 1;
  }
  return out;
}

// Round trips until the markdown no longer changes, returning how many changed
// it; npos if more than `limit` do.
size_t tripsToFixedPoint(std::u16string &markdown, size_t limit, const ParseOptions &options = {}) {
  for (size_t trips = 0; trips <= limit; trips++) {
    const std::u16string next = roundTrip(markdown, options);
    if (next == markdown) {
      return trips;
    }
    markdown = next;
  }
  return std::u16string::npos;
}

} // namespace

// Only canonical markdown settles in one round trip (see
// known-limitations.json); any markdown settles within three.
TEST_CASE("fuzz: any markdown settles within three round trips and keeps its text") {
  size_t notFixedAfterOne = 0;
  for (uint32_t seed = 1; seed <= kMarkdownSeeds; seed++) {
    const std::u16string markdown = randomMarkdown(seed);
    std::u16string settled = roundTrip(markdown);
    const std::u16string once = settled;
    INFO("seed " << seed << ", markdown " << show(markdown) << ", once " << show(once));
    // The first trip is already in `settled`, so two more may change it.
    const size_t trips = tripsToFixedPoint(settled, 2);
    REQUIRE(trips != std::u16string::npos);
    notFixedAfterOne += trips > 0 ? 1 : 0;
    REQUIRE(show(comparable(parse(settled).plainText)) == show(comparable(parse(markdown).plainText)));
  }
  // Most settle at once; this guards against the rate creeping up unnoticed.
  CHECK(notFixedAfterOne < kMarkdownSeeds / 20);
}

TEST_CASE("fuzz: any markdown with code blocks settles within three round trips and keeps its text") {
  size_t notFixedAfterOne = 0;
  for (uint32_t seed = 1; seed <= kMarkdownSeeds; seed++) {
    const std::u16string markdown = randomCodeMarkdown(seed);
    std::u16string settled = roundTrip(markdown);
    const std::u16string once = settled;
    INFO("seed " << seed << ", markdown " << show(markdown) << ", once " << show(once));
    const size_t trips = tripsToFixedPoint(settled, 2);
    REQUIRE(trips != std::u16string::npos);
    notFixedAfterOne += trips > 0 ? 1 : 0;
    REQUIRE(show(comparable(parse(settled).plainText)) == show(comparable(parse(markdown).plainText)));
  }
  CHECK(notFixedAfterOne < kMarkdownSeeds / 20);
}

TEST_CASE("fuzz: any markdown with tables settles within three round trips and keeps its text") {
  for (uint32_t seed = 1; seed <= kMarkdownSeeds; seed++) {
    const std::u16string markdown = randomTableMarkdown(seed);
    INFO("seed " << seed << ", markdown " << show(markdown));
    std::u16string settled = roundTrip(markdown);
    INFO("once " << show(settled));
    const size_t trips = tripsToFixedPoint(settled, 2);
    REQUIRE(trips != std::u16string::npos);
    INFO("settled " << show(settled));
    REQUIRE(show(comparable(parse(settled).plainText)) == show(comparable(parse(markdown).plainText)));
  }
}

TEST_CASE("fuzz: any markdown with task items settles within three round trips and keeps its text") {
  size_t notFixedAfterOne = 0;
  for (uint32_t seed = 1; seed <= kMarkdownSeeds; seed++) {
    const std::u16string markdown = randomTaskMarkdown(seed);
    std::u16string settled = roundTrip(markdown);
    const std::u16string once = settled;
    INFO("seed " << seed << ", markdown " << show(markdown) << ", once " << show(once));
    const size_t trips = tripsToFixedPoint(settled, 2);
    REQUIRE(trips != std::u16string::npos);
    notFixedAfterOne += trips > 0 ? 1 : 0;
    REQUIRE(show(comparable(parse(settled).plainText)) == show(comparable(parse(markdown).plainText)));
  }
  CHECK(notFixedAfterOne < kMarkdownSeeds / 20);
}

TEST_CASE("fuzz: any markdown with admonitions settles within three round trips and keeps its text") {
  size_t notFixedAfterOne = 0;
  for (uint32_t seed = 1; seed <= kMarkdownSeeds; seed++) {
    const std::u16string markdown = randomAdmonitionMarkdown(seed);
    std::u16string settled = roundTrip(markdown);
    const std::u16string once = settled;
    INFO("seed " << seed << ", markdown " << show(markdown) << ", once " << show(once));
    const size_t trips = tripsToFixedPoint(settled, 2);
    REQUIRE(trips != std::u16string::npos);
    notFixedAfterOne += trips > 0 ? 1 : 0;
    REQUIRE(show(comparable(parse(settled).plainText)) == show(comparable(parse(markdown).plainText)));
  }
  CHECK(notFixedAfterOne < kMarkdownSeeds / 20);
}

TEST_CASE("fuzz: any markdown with images settles within three round trips and keeps its text and images") {
  size_t notFixedAfterOne = 0;
  for (uint32_t seed = 1; seed <= kMarkdownSeeds; seed++) {
    const std::u16string markdown = randomImageMarkdown(seed);
    std::u16string settled = roundTrip(markdown, kWithImages);
    const std::u16string once = settled;
    INFO("seed " << seed << ", markdown " << show(markdown) << ", once " << show(once));
    const size_t trips = tripsToFixedPoint(settled, 2, kWithImages);
    REQUIRE(trips != std::u16string::npos);
    notFixedAfterOne += trips > 0 ? 1 : 0;
    const ParseResult first = parse(markdown, kWithImages);
    const ParseResult last = parse(settled, kWithImages);
    REQUIRE(show(comparable(last.plainText)) == show(comparable(first.plainText)));
    const std::vector<FormattingRange> expected = imagesOf(first.formattingRanges);
    const std::vector<FormattingRange> actual = imagesOf(last.formattingRanges);
    REQUIRE(actual.size() == expected.size());
    for (size_t i = 0; i < actual.size(); i++) {
      REQUIRE(show(actual[i].url) == show(expected[i].url));
      REQUIRE(show(actual[i].alt) == show(expected[i].alt));
    }
  }
  CHECK(notFixedAfterOne < kMarkdownSeeds / 20);
}
