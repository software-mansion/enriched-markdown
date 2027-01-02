#pragma once

#include <string>
#include <string_view>

namespace Markdown {

// UTF-8 that arrives in pieces, which may end inside a character. What is given on are whole characters;
// bytes that are none become U+FFFD, one for each start of a character that was broken off (as browsers and
// Swift do it).
class Utf8Pieces {
public:
  // Adds to `out` what `bytes` completes.
  void add(std::string_view bytes, std::string &out);
  // Nothing follows: what was held back is broken off.
  void end(std::string &out);
  void clear() {
    held_.clear();
  }
  bool holdsBack() const {
    return !held_.empty();
  }

private:
  std::string held_; // the start of a character
};

} // namespace Markdown
