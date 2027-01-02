#include "Utf8Pieces.hpp"
#include <cstdint>
#include <cstring>

namespace Markdown {

namespace {

const char *const kReplacement = "\xEF\xBF\xBD";

// Where ASCII ends from `from` on, or a little before: eight bytes are looked at at once.
size_t skipAscii(std::string_view text, size_t from) {
  uint64_t eight;
  while (from + sizeof(eight) <= text.size()) {
    std::memcpy(&eight, text.data() + from, sizeof(eight));
    if ((eight & 0x8080808080808080u) != 0)
      break;
    from += sizeof(eight);
  }
  return from;
}

struct Character {
  size_t length;  // of the bytes that can be one, at least 1
  bool isWhole;   // they are
  bool mayFollow; // they are the start of one, and the text ends there
};

// The character `text` starts with.
Character readCharacter(std::string_view text) {
  auto byte = [&](size_t i) { return static_cast<unsigned char>(text[i]); };
  unsigned char lead = byte(0);
  if (lead < 0x80)
    return {1, true, false};
  if (lead < 0xC2 || lead > 0xF4)
    return {1, false, false};
  size_t length = lead < 0xE0 ? 2 : lead < 0xF0 ? 3 : 4;
  for (size_t i = 1; i < length; i++) {
    if (i == text.size())
      return {i, false, true};
    // The second byte rules out what has a shorter form, surrogates, and what is past the last character.
    unsigned char low = i > 1 ? 0x80 : lead == 0xE0 ? 0xA0 : lead == 0xF0 ? 0x90 : 0x80;
    unsigned char high = i > 1 ? 0xBF : lead == 0xED ? 0x9F : lead == 0xF4 ? 0x8F : 0xBF;
    if (byte(i) < low || byte(i) > high)
      return {i, false, false};
  }
  return {length, true, false};
}

} // namespace

void Utf8Pieces::add(std::string_view bytes, std::string &out) {
  std::string joined;
  if (!held_.empty()) {
    joined = std::move(held_).append(bytes);
    held_.clear();
    bytes = joined;
  }
  size_t good = 0; // not copied yet
  for (size_t i = skipAscii(bytes, 0); i < bytes.size();) {
    if (static_cast<unsigned char>(bytes[i]) < 0x80) {
      i = skipAscii(bytes, i + 1);
      continue;
    }
    Character character = readCharacter(bytes.substr(i));
    if (!character.isWhole) {
      out.append(bytes, good, i - good);
      good = i + character.length;
      if (character.mayFollow)
        held_ = bytes.substr(i);
      else
        out.append(kReplacement);
    }
    i += character.length;
  }
  if (good < bytes.size())
    out.append(bytes, good);
}

void Utf8Pieces::end(std::string &out) {
  if (!held_.empty())
    out.append(kReplacement);
  held_.clear();
}

} // namespace Markdown
