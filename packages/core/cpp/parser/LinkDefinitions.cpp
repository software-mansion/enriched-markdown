#include "LinkDefinitions.hpp"
#include "TextScan.hpp"
#include <algorithm>
#include <cctype>

namespace Markdown {

namespace {

constexpr size_t npos = std::string_view::npos;

size_t runLength(std::string_view text, size_t from) {
  size_t end = from;
  while (end < text.size() && text[end] == text[from])
    end++;
  return end - from;
}

bool isFenceChar(char ch) {
  return ch == '`' || ch == '~';
}

// The first `]` from `from` on that is not escaped.
size_t labelEnd(std::string_view line, size_t from) {
  for (size_t i = from; i < line.size(); i++) {
    if (line[i] == '\\')
      i++;
    else if (line[i] == ']')
      return i;
  }
  return npos;
}

// A label needs something that is no space, and Unicode knows more spaces than this file: with one of these
// it has it.
bool hasLetter(std::string_view label) {
  return std::any_of(label.begin(), label.end(), [](char ch) {
    unsigned char c = static_cast<unsigned char>(ch);
    return c < 0x80 ? std::isalnum(c) != 0 : (c >= 0xCE && c <= 0xDF) || (c >= 0xE4 && c <= 0xF4);
  });
}

// What follows the colon of `[label]:`.
enum class Address {
  Plain,
  Open, // it, or its title, may go on, also on the next line
  Odd,  // it takes a parser to read
  None, // text comes behind it that is no title: then md4c takes the line for no definition, whatever follows
};

Address readAddress(std::string_view rest) {
  for (char ch : rest)
    if (static_cast<unsigned char>(ch) < 0x20 && ch != '\t' && ch != '\r')
      return Address::Odd;
  rest.remove_prefix(std::min(rest.find_first_not_of(" \t\r"), rest.size()));
  if (rest.empty())
    return Address::Open;
  if (rest[0] == '<')
    return Address::Odd; // may hold spaces
  size_t end = std::min(rest.find_first_of(" \t\r"), rest.size());
  const Address address = rest.substr(0, end).find_first_of("()<>\\") == npos ? Address::Plain : Address::Odd;
  rest.remove_prefix(end);
  rest.remove_prefix(std::min(rest.find_first_not_of(" \t\r"), rest.size()));
  if (rest.empty())
    return address;

  const char quote = rest[0];
  if (quote != '"' && quote != '\'' && quote != '(')
    return Address::None;
  if (rest.find('\\') != npos)
    return Address::Odd;
  size_t closing = rest.find(quote == '(' ? ')' : quote, 1);
  if (closing == npos)
    return Address::Open;
  if (!isBlankFrom(rest, closing + 1))
    return Address::None;
  return quote == '(' ? Address::Odd : address;
}

bool isPlainLabel(std::string_view label) {
  // md4c refuses labels of 1,000 characters: this stays well below.
  return label.size() <= 900 && hasLetter(label) && label.find_first_of("[\\") == npos;
}

} // namespace

LinkDefinitionScan::Line LinkDefinitionScan::read(std::string_view line, bool ended) {
  size_t indent = std::min<size_t>(line.find_first_not_of(' '), 3);
  if (fence_ != 0) {
    if (indent < line.size() && line[indent] == fence_) {
      size_t run = runLength(line, indent);
      if (run >= fenceLength_ && isBlankFrom(line, indent + run))
        fence_ = 0;
    }
    return Line::Other;
  }

  bool mayDefine = mayDefine_, afterDefinition = afterDefinition_;
  mayDefine_ = afterDefinition_ = false;
  if (isBlank(line)) {
    labelIsOpen_ = mayBeInTable_ = false;
    return Line::Other;
  }
  if (afterDefinition) {
    char first = line[line.find_first_not_of(" \t\r\f\v")];
    if (first == '"' || first == '\'' || first == '(')
      return Line::Unclear;
    // With this line, the one before is the head of a table.
    if (line.find_first_not_of("|:- \t\r") == npos && line.find_first_of("|:") != npos)
      return ended ? Line::Unclear : Line::Unfinished;
  }

  if (isFenceChar(line[0]) && runLength(line, 0) >= 3) {
    size_t run = runLength(line, 0);
    // In a table it is a cell.
    if (mayBeInTable_) {
      followsFences_ = false;
    } else if (followsFences_ && (line[0] == '~' || line.find('`', run) == npos)) {
      fence_ = line[0];
      fenceLength_ = run;
      return Line::Other;
    }
  }
  // md4c takes HTML behind any number of spaces.
  std::string_view body = line.substr(line.find_first_not_of(" \t\r\f\v"));
  if (startsWith(body, "<") || startsWith(body, "$$"))
    followsFences_ = false;
  mayBeInTable_ = mayBeInTable_ || line.find('|') != npos;

  // What may be a definition, and is no plain one, is only decided when its line has ended.
  const Line unclear = ended ? Line::Unclear : Line::Undecided;
  if (labelIsOpen_) {
    size_t close = labelEnd(line, 0);
    if (close != npos) {
      labelIsOpen_ = false;
      if (close + 1 < line.size() && line[close + 1] == ':' && readAddress(line.substr(close + 2)) != Address::None)
        return unclear;
    }
  }

  // A definition may stand in quotes and list items. And md4c drops backticks or tildes at the start of a line
  // when they come behind an item whose code has not closed.
  const std::string_view markers = followsFences_ ? ">-+*.)" : ">-+*.)`~";
  size_t start = 0;
  while (start < line.size() && (isWhitespace(line[start]) || std::isdigit(static_cast<unsigned char>(line[start])) ||
                                 markers.find(line[start]) != npos))
    start++;
  if (start == line.size())
    return Line::Other;
  if (start > 0 && isFenceChar(line[start]) && runLength(line, start) >= 3)
    followsFences_ = false;
  // And behind the box of a task.
  if (start > 0 && start + 3 < line.size() && line[start] == '[' && line[start + 2] == ']' &&
      std::string_view(" xX").find(line[start + 1]) != npos && isWhitespace(line[start + 3]))
    start = std::min(line.find_first_not_of(" \t\r\f\v", start + 3), line.size() - 1);
  if (line[start] != '[')
    return Line::Other;
  size_t close = labelEnd(line, start + 1);
  if (close == npos) {
    labelIsOpen_ = true;
    return Line::Other;
  }
  if (close + 1 == line.size() || line[close + 1] != ':')
    return Line::Other;
  const Address address = readAddress(line.substr(close + 2));
  if (address == Address::None)
    return Line::Other;
  if (!mayDefine || start != 0 || address == Address::Odd || !isPlainLabel(line.substr(1, close - 1)))
    return unclear;
  if (!ended)
    return Line::Unfinished;
  if (address == Address::Open)
    return Line::Unclear;
  mayDefine_ = afterDefinition_ = true;
  return Line::Definition;
}

} // namespace Markdown
