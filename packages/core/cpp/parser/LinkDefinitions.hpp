#pragma once

#include <cstddef>
#include <string_view>

namespace Markdown {

// Finds the link reference definitions (`[label]: url "title"`) of a text, line by line. A definition changes
// what blocks before and after it are, so a text can only be parsed in parts when each part is given the
// definitions of all of them. That is done for plain ones: alone on a line, at the start of a block, with
// nothing in them that takes a parser to read. Everything else that could be one is Unclear, but not
// what surely is none: `[^1]: A note of some words.`
class LinkDefinitionScan {
public:
  enum class Line {
    Other,
    Definition,
    Unfinished, // so far a definition, but the line has not ended: its address may go on
    Undecided,  // the same for one that is not plain
    Unclear,
  };

  // Made for a text that begins a block at the top level, with nothing open before it: the parser said so.
  LinkDefinitionScan() = default;

  // `line` without its line break, and with no carriage return but at its end; `ended` when it had one. Only after
  // an ended line may more be read.
  Line read(std::string_view line, bool ended);

private:
  bool mayDefine_ = true;        // only lines at the start of a paragraph can be definitions
  bool afterDefinition_ = false; // its title may still come
  bool labelIsOpen_ = false;     // a label began that did not close on its line
  // The fence of the code the lines are in, 0 outside. Only a fence at the very start of a line is followed,
  // and none where it may not be one (after HTML, math or a fence inside something else).
  char fence_ = 0;
  size_t fenceLength_ = 0;
  bool followsFences_ = true;
  bool mayBeInTable_ = false;
};

} // namespace Markdown
