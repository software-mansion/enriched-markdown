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
#include <cstdlib>
#include <fstream>
#include <iostream>
#include <iterator>

int main(int argc, char **argv) {
  if (argc < 3) {
    std::cerr << "usage: document-fuzz <first seed> <count> [file...]\n";
    return 2;
  }
  unsigned first = static_cast<unsigned>(std::atoi(argv[1]));
  unsigned count = static_cast<unsigned>(std::atoi(argv[2]));
  std::vector<std::string> files;
  for (int i = 3; i < argc; i++) {
    std::ifstream file(argv[i]);
    files.emplace_back(std::istreambuf_iterator<char>(file), std::istreambuf_iterator<char>());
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
