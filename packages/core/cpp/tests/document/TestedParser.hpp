#pragma once

#include "DocumentParser.hpp"
#include <memory>

namespace documents {

// The parser behind the documents of these tests. This is the only file of theirs, with the one that defines it,
// that another parser would change.
std::unique_ptr<Markdown::DocumentParser> makeParser(const Markdown::DocumentOptions &options);

} // namespace documents
