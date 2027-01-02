#include "Md4cDocumentParser.hpp"
#include "MD4CParser.hpp"
#include "TextScan.hpp"
#include <algorithm>
#include <cstdint>
#include <cstring>

namespace Markdown {

namespace {

constexpr size_t npos = std::string::npos;
constexpr size_t largestForLinks = 64 * 1024; // a larger text may not have more links for md4c

// The most that the links of `text` can refer to: what md4c counts of `definitions` for each of them. It stops to
// resolve links when that comes to 16 times the size of what it parses, or to 1 MB. So a part of a text needs to
// be as large as half of that asks for. Half, since what is shown can be shorter than the source. The product can be
// more than the 32 bits of a size on some phones.
uint64_t sizeForLinks(size_t linkEnds, std::string_view definitions) {
  size_t longest = 0;
  for (size_t at = 0; at < definitions.size();) {
    size_t end = std::min(definitions.find('\n', at), definitions.size());
    longest = std::max(longest, end - at);
    at = end + 1;
  }
  return static_cast<uint64_t>(linkEnds) * longest / 8;
}

size_t countLinkEnds(std::string_view text) {
  return static_cast<size_t>(std::count(text.begin(), text.end(), ']'));
}

bool takeProbe(std::vector<std::shared_ptr<MarkdownASTNode>> &nodes, const std::string &probe) {
  if (nodes.empty())
    return false;
  const MarkdownASTNode &last = *nodes.back();
  if (last.type != NodeType::Paragraph || last.children.size() != 1 || last.children[0]->content != probe)
    return false;
  nodes.pop_back();
  return true;
}

// Whether `text` has a carriage return with no line feed behind it. For md4c it ends a line by itself. At the very
// end a line feed may follow.
bool hasLoneReturn(std::string_view text) {
  size_t at = text.find('\r');
  while (at != npos && at + 1 < text.size() && text[at + 1] == '\n')
    at = text.find('\r', at + 1);
  return at != npos && at + 1 != text.size();
}

// Whether `text` may have two blank lines in a row, also in quotes and lists: markers alone count as blank.
bool mayHaveTwoBlankLines(std::string_view text) {
  if (hasLoneReturn(text))
    return true;
  for (size_t at = text.find('\n'); at != npos; at = text.find('\n', at)) {
    size_t breaks = 0;
    for (; at < text.size() && std::string_view("\n \t\r\f\v>-+*.)0123456789").find(text[at]) != npos; at++)
      if (text[at] == '\n' && ++breaks == 3)
        return true;
  }
  return false;
}

// Whether an item that follows could belong to the last block. A list whose only item is a video comes as the
// video alone.
bool mayEndWithList(const std::vector<std::shared_ptr<MarkdownASTNode>> &nodes) {
  for (size_t i = nodes.size(); i-- > 0;) {
    NodeType type = nodes[i]->type;
    if (type != NodeType::BlankLine)
      return type == NodeType::UnorderedList || type == NodeType::OrderedList || type == NodeType::Video;
  }
  return false;
}

// Whether something of `source` is missing in what is shown of it. What repair adds at the end is not.
bool isHeldBack(std::string_view source, std::string_view shown) {
  size_t end = source.find_last_not_of(" \t\r\n");
  return end != npos && !startsWith(shown, source.substr(0, end + 1));
}

} // namespace

// ---- the session

void Md4cDocumentParser::append(std::string_view text) {
  source_.append(text);
}

void Md4cDocumentParser::reset() {
  const size_t parsedBytes = parsedBytes_;
  *this = Md4cDocumentParser(options_);
  parsedBytes_ = parsedBytes;
}

ParsedBlocks Md4cDocumentParser::update() {
  ParsedBlocks result;
  const std::optional<size_t> first = settle(result.nodes);
  if (!first)
    return blocksOfWhole(false);
  result.first = *first;

  std::string open = openText(unfinishedDefinition_);
  StreamingSnapshot shown = streamingSnapshot(open, options_);
  result.finalCount = place_.blocks;
  result.endsInOpenCode = shown.endsInsideOpenCodeFence;
  result.holdsBack = unfinishedDefinition_ != npos || isUndecided_ || isHeldBack(open, shown.markdown);
  Nodes nodes = openBlocks(std::move(shown.markdown), result.holdsBack);
  result.finalItems = nodes.empty() ? 0 : keptItems_.size();
  result.nodes.insert(result.nodes.end(), nodes.begin(), nodes.end());
  return result;
}

ParsedBlocks Md4cDocumentParser::finish() {
  // A text that came in one go is parsed once.
  if (place_.seen == 0)
    return blocksOfWhole(true);
  ParsedBlocks result;
  const std::optional<size_t> first = settle(result.nodes);
  // The last line may be a definition after all.
  if (!first || unfinishedDefinition_ != npos || isUndecided_) {
    isStale_ = true;
    return blocksOfWhole(true);
  }
  result.first = *first;
  Nodes nodes = openBlocks(openText(npos), false);
  result.nodes.insert(result.nodes.end(), nodes.begin(), nodes.end());
  result.finalCount = result.first + result.nodes.size();
  return result;
}

ParsedBlocks Md4cDocumentParser::replace(size_t keepBytes, std::string_view text, bool ended) {
  while (!places_.empty() && places_.back().seen > keepBytes)
    places_.pop_back();
  place_ = places_.empty() ? Place() : places_.back();
  if (place_.openStart == place_.blockStart)
    dropKept();
  if (keepBytes < linkEndsSeen_) {
    linkEnds_ -= countLinkEnds(std::string_view(source_).substr(keepBytes, linkEndsSeen_ - keepBytes));
    linkEndsSeen_ = keepBytes;
  }
  keptItems_.resize(place_.keptItems);
  keptCode_.resize(place_.keptCode);
  found_.resize(place_.definitions);
  scanned_ = place_.blockStart;
  startBlock();
  isWhole_ = false;
  source_.resize(std::min(keepBytes, source_.size()));
  source_.append(text);
  return ended ? finish() : update();
}

// ---- what is final

// A paragraph put behind `text` to see whether everything in it is closed: only then it comes back as a block of
// its own (as in DocumentStore). Longer than all the x that `text` can show, also those that are written as a
// reference: `&#120;`.
std::string Md4cDocumentParser::probeFor(std::string_view text) {
  auto canBeX = [](char ch) { return ch == 'x' || ch == '&'; };
  return std::string(static_cast<size_t>(std::count_if(text.begin(), text.end(), canBeX)) + 1, 'x');
}

// Goes on settling the text, and adds the blocks that became final to `final`. Returns the index of the first
// one; 0 also when a new definition made all of them be parsed again, and nothing when only a parse of the whole
// text is right.
std::optional<size_t> Md4cDocumentParser::settle(Nodes &final) {
  if (isWhole_)
    return std::nullopt;
  size_t first = place_.blocks;
  size_t from = place_.blockStart;
  bool isAfterBlank = place_.isAfterBlank;
  if (!readLines(final)) {
    parseWhole();
    return std::nullopt;
  }
  const bool hasNewDefinitions = found_ != definitions_ || isStale_;
  isStale_ = false;
  if (hasNewDefinitions) {
    definitions_ = found_;
    first = from = 0;
    isAfterBlank = false;
  }
  if (!definitions_.empty()) {
    linkEnds_ += countLinkEnds(std::string_view(source_).substr(linkEndsSeen_));
    linkEndsSeen_ = source_.size();
    if (sizeForLinks(linkEnds_, definitions_) >= std::min(scanned_, largestForLinks)) {
      isStale_ = true; // more text may allow them again
      return std::nullopt;
    }
  }
  // So far they were parsed without the definitions: where a block ends does not depend on them. Only when a link
  // crosses a superscript, md4c leaves a mark open that swallows the blocks behind it.
  if ((hasNewDefinitions || !definitions_.empty()) && place_.blockStart > from) {
    const std::string text = source_.substr(from, place_.blockStart - from), probe = probeFor(text);
    final = parse(text + probe + "\n", from, isAfterBlank, definitions_);
    if (!takeProbe(final, probe) || final.size() != place_.blocks - first) {
      isStale_ = true; // another definition may mend it
      return std::nullopt;
    }
  }
  keepParts();
  return first;
}

// Reads the lines that were not read yet: moves the start of the open block past every block that is closed,
// and collects the link definitions. False when the text has to be parsed whole.
bool Md4cDocumentParser::readLines(Nodes &final) {
  unfinishedDefinition_ = npos;
  isUndecided_ = false;
  while (scanned_ < source_.size()) {
    const size_t start = scanned_, lineEnd = source_.find('\n', start);
    const bool ended = lineEnd != npos;
    std::string_view line = std::string_view(source_).substr(start, ended ? lineEnd - start : npos);
    // A line that has not ended is read again with the next update.
    BlockScan unendedBlock = blockScan_;
    BlockScan::Line begins = (ended ? blockScan_ : unendedBlock).read(line, ended);
    if (start > place_.blockStart && (begins == BlockScan::Line::Block || begins == BlockScan::Line::List)) {
      endBlocks(start, begins == BlockScan::Line::List, final);
      if (ended && place_.blockStart == start)
        blockScan_.read(line, ended);
    }

    // Lines are told apart by line feeds here. A block with other breaks is not taken apart, and it may not hold
    // a definition.
    if (!isTorn_ && hasLoneReturn(line)) {
      isTorn_ = true;
      dropKept();
      place_.keepsMore = false;
      std::string_view before = std::string_view(source_).substr(place_.blockStart, start - place_.blockStart);
      if (before.find("]:") != npos)
        return false;
    }
    if (isTorn_) {
      if (line.find("]:") != npos)
        return false;
      if (!ended)
        break;
      scanned_ = lineEnd + 1;
      continue;
    }

    bool isItem = begins == BlockScan::Line::List ? start == place_.blockStart
                                                  : begins == BlockScan::Line::Item && !itemStarts_.empty();
    if (ended && isItem)
      itemStarts_.push_back(start);

    LinkDefinitionScan unendedDefinition = definitionScan_;
    LinkDefinitionScan::Line kind = (ended ? definitionScan_ : unendedDefinition).read(line, ended);
    if (kind == LinkDefinitionScan::Line::Unclear)
      return false;
    if (kind == LinkDefinitionScan::Line::Unfinished)
      unfinishedDefinition_ = start;
    isUndecided_ = kind == LinkDefinitionScan::Line::Undecided;
    if (kind == LinkDefinitionScan::Line::Definition)
      found_.append(line).push_back('\n');
    if (!ended)
      break;
    scanned_ = lineEnd + 1;
  }
  return true;
}

// The line at `end` begins a block, a list or another: if the parser agrees, the blocks before it are final.
void Md4cDocumentParser::endBlocks(size_t end, bool isList, Nodes &final) {
  // Lines and parser can disagree for long, and every try costs a parse of all open text. With twice as much for
  // each next one, all of them together cost no more than two parses of it.
  if (place_.refused != 0 && end - place_.blockStart < 2 * (place_.refused - place_.blockStart))
    return;
  place_.refused = end;
  // After an edit the lines of the open block are read again. What is kept of it did not end there before.
  if (end < place_.openStart)
    return;
  std::optional<Nodes> nodes = blocksUpTo(end);
  // Behind a list, the line could begin another item of it.
  if (!nodes || (isList && mayEndWithList(*nodes)))
    return;
  final.insert(final.end(), nodes->begin(), nodes->end());
  dropKept();
  Place next;
  next.blocks = place_.blocks + nodes->size();
  next.isAfterBlank = !nodes->empty() && nodes->back()->type == NodeType::BlankLine;
  place_ = next;
  place_.blockStart = place_.openStart = end;
  place_.definitions = found_.size();
  // The line was decided by its first character behind spaces and digits, and the one that follows that.
  savePlace(std::min(source_.find_first_not_of(" 0123456789", end), source_.size()) + 2);
  startBlock();
}

void Md4cDocumentParser::startBlock() {
  blockScan_ = BlockScan(options_.flags.latexMath);
  definitionScan_ = LinkDefinitionScan();
  itemStarts_.clear();
  isTorn_ = false;
}

// The blocks between the start of the open block and `end`; none when something is still open there.
std::optional<Md4cDocumentParser::Nodes> Md4cDocumentParser::blocksUpTo(size_t end) {
  const std::string open = openText(end), probe = probeFor(open);
  const size_t start = place_.openStart - prefix_.size();
  Nodes nodes = parse(open + probe + "\n", start, place_.isAfterBlank, {});
  if (!takeProbe(nodes, probe))
    return std::nullopt;
  // When a list item ends with code that has not closed, md4c drops backticks or tildes at the start of the next
  // line. Then a line with them belongs to what is before it.
  const char first = source_[end];
  if ((first == '`' || first == '~') &&
      parse(open + first + "\n", start, place_.isAfterBlank, {}).size() != nodes.size() + 1)
    return std::nullopt;
  if (joinKept(nodes))
    return nodes;
  const std::string block = source_.substr(place_.blockStart, end - place_.blockStart), blockProbe = probeFor(block);
  nodes = parse(block + blockProbe + "\n", place_.blockStart, place_.isAfterBlank, {});
  return takeProbe(nodes, blockProbe) ? std::optional<Nodes>(nodes) : std::nullopt;
}

// Parses `markdown`, which stands at `start` in the document, as md4c parses it there. `isAfterBlank`: the block
// before is a blank line (preserveBlankLines). md4c never makes a list behind one a loose list.
Md4cDocumentParser::Nodes Md4cDocumentParser::parse(const std::string &markdown, size_t start, bool isAfterBlank,
                                                    const std::string &definitions) {
  // After two blank lines in a list item, md4c takes the last byte of an offset for the type of a block. So
  // where the text stands, modulo 256, can decide whether the item goes on.
  std::string text;
  const std::string *all = &markdown;
  if (start % 256 != 0 || isAfterBlank || !definitions.empty()) {
    bool needsOffset = mayHaveTwoBlankLines(markdown);
    text = definitions;
    if (needsOffset || !definitions.empty()) {
      // A comment ends the definitions, takes as much room as it should and leaves nothing behind.
      const size_t shortest = std::strlen("<!---->\n") + isAfterBlank;
      size_t padding = needsOffset ? (start - text.size() - shortest) % 256 : 0;
      const size_t size = text.size() + shortest + padding + markdown.size();
      const uint64_t needed = definitions.empty() ? 0 : sizeForLinks(countLinkEnds(markdown), definitions);
      if (needed > size)
        padding += static_cast<size_t>((needed - size + 255) / 256 * 256);
      text.append("<!--").append(padding, ' ').append("-->\n");
    }
    text.append(isAfterBlank ? "\n" : "");
    if (!text.empty())
      all = &text.append(markdown);
  }
  parsedBytes_ += all->size();
  Nodes nodes = std::move(MD4CParser().parse(*all, options_.flags, options_.blocks.tables)->children);
  if (isAfterBlank && !nodes.empty() && nodes[0]->type == NodeType::BlankLine) {
    int count = std::stoi(nodes[0]->attributes["count"]) - 1;
    if (count == 0)
      nodes.erase(nodes.begin());
    else
      nodes[0]->setAttribute("count", std::to_string(count));
  }
  return nodes;
}

// ---- text that cannot be taken apart

void Md4cDocumentParser::parseWhole() {
  isWhole_ = true;
  isUndecided_ = false;
  place_ = Place();
  places_.clear();
  found_.clear();
  definitions_.clear();
  unfinishedDefinition_ = npos;
  dropKept();
}

ParsedBlocks Md4cDocumentParser::blocksOfWhole(bool ended) {
  ParsedBlocks result;
  if (ended) {
    result.nodes = parse(source_, 0, false, {});
    result.finalCount = result.nodes.size();
    return result;
  }
  StreamingSnapshot shown = streamingSnapshot(source_, options_);
  result.nodes = parse(shown.markdown, 0, false, {});
  result.endsInOpenCode = shown.endsInsideOpenCodeFence;
  result.holdsBack = isHeldBack(source_, shown.markdown);
  return result;
}

} // namespace Markdown
