/*
 * The long run of the document's checks (tests/document/): random documents, random options, random pieces
 * and random edits.
 *
 *   document-fuzz <first seed> <count> [file...]
 *
 * With files, documents are cut out of them as well. Prints what fails, with its seed.
 */
#include "DocumentRuns.hpp"
#include "TestedParser.hpp"
#include <charconv>
#include <cstring>
#include <fstream>
#include <iostream>
#include <iterator>

namespace {

bool readNumber(const char *text, unsigned &number) {
  const char *end = text + std::strlen(text);
  auto [read, error] = std::from_chars(text, end, number);
  return error == std::errc() && read == end;
}

} // namespace

int main(int argc, char **argv) {
  unsigned first = 0, count = 0;
  if (argc < 3 || !readNumber(argv[1], first) || !readNumber(argv[2], count) || count == 0) {
    std::cerr << "usage: document-fuzz <first seed> <count> [file...]\n";
    return 2;
  }
  std::vector<std::string> files;
  for (int i = 3; i < argc; i++) {
    std::ifstream file(argv[i], std::ios::binary);
    files.emplace_back(std::istreambuf_iterator<char>(file), std::istreambuf_iterator<char>());
    // A folder opens, and then cannot be read.
    if (!file.is_open() || file.bad() || files.back().empty()) {
      std::cerr << "cannot read " << argv[i] << ", or nothing is in it\n";
      return 2;
    }
  }
  documents::Totals totals;
  size_t failures = 0;
  for (unsigned seed = first; seed - first < count && failures < 20; seed++) {
    for (bool edits : {false, true}) {
      std::string wrong = edits ? documents::runEdits(documents::makeParser, seed, files, totals)
                                : documents::runStream(documents::makeParser, seed, files, totals);
      if (wrong.empty())
        continue;
      failures++;
      std::cout << "FAIL: seed " << seed << (edits ? " edits: " : " stream: ") << wrong << "\n\n";
    }
  }
  std::cout << "seeds " << first << " to " << first + count - 1 << ": " << totals.describe() << ", " << failures
            << " failures\n";
  return failures == 0 ? 0 : 1;
}
