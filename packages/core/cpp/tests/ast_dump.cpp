/*
 * Dumps the serialized AST of each input file, under every flag variant, so a
 * change in the vendored parser or in MD4CParser shows up as a golden diff.
 * See scripts/test-core-parser.sh.
 */
#include "ASTSerializer.hpp"
#include "MD4CParser.hpp"
#include "StreamingParse.hpp"
#include <fstream>
#include <iostream>
#include <sstream>
#include <string>
#include <utility>
#include <vector>

namespace {

std::string basename(const std::string &path) {
  const auto slash = path.find_last_of('/');
  return slash == std::string::npos ? path : path.substr(slash + 1);
}

Markdown::Md4cFlags allDisabled() {
  Markdown::Md4cFlags flags{};
  flags.latexMath = false;
  flags.permissiveAutolinks = false;
  flags.admonitions = false;
  return flags;
}

Markdown::Md4cFlags allEnabled() {
  Markdown::Md4cFlags flags{};
  flags.underline = true;
  flags.latexMath = true;
  flags.superscript = true;
  flags.subscript = true;
  flags.highlight = true;
  flags.permissiveAutolinks = true;
  flags.hardSoftBreaks = true;
  flags.preserveBlankLines = true;
  flags.admonitions = true;
  return flags;
}

struct Variant {
  const char *name;
  Markdown::Md4cFlags flags;
  bool isGFM;
};

struct StreamingVariant {
  const char *name;
  Markdown::Md4cFlags flags;
  Markdown::StreamingFilterOptions blocks;
};

Markdown::StreamingFilterOptions hidden(bool tables, bool codeBlocks, bool media) {
  const auto mode = [](bool hide) {
    return hide ? Markdown::StreamingBlockMode::Hidden : Markdown::StreamingBlockMode::Progressive;
  };
  Markdown::StreamingFilterOptions blocks;
  blocks.tableMode = mode(tables);
  blocks.codeBlockMode = mode(codeBlocks);
  blocks.mediaMode = mode(media);
  return blocks;
}

bool readFile(const char *path, std::string &text) {
  std::ifstream file(path, std::ios::binary);
  if (!file) {
    std::cerr << "cannot open " << path << "\n";
    return false;
  }
  std::stringstream buffer;
  buffer << file.rdbuf();
  text = buffer.str();
  return true;
}

std::string unfinishedDocument(std::string file) {
  if (!file.empty() && file.back() == '\n') {
    file.pop_back();
  }
  return file;
}

int dumpStreaming(int argc, char **argv) {
  const std::vector<StreamingVariant> variants = {
      {"progressive", Markdown::Md4cFlags{}, hidden(false, false, false)},
      {"hidden-tables", Markdown::Md4cFlags{}, hidden(true, false, false)},
      {"hidden-code-blocks", Markdown::Md4cFlags{}, hidden(false, true, false)},
      {"hidden-media", Markdown::Md4cFlags{}, hidden(false, false, true)},
      {"extensions-off", allDisabled(), hidden(false, false, false)},
      {"extensions-on", allEnabled(), hidden(false, false, false)},
  };

  for (int i = 2; i < argc; i++) {
    std::string file;
    if (!readFile(argv[i], file)) {
      return 2;
    }
    const std::string markdown = unfinishedDocument(std::move(file));

    for (const StreamingVariant &variant : variants) {
      Markdown::StreamingOptions options;
      options.blocks = variant.blocks;
      options.flags = variant.flags;
      std::cout << "=== " << basename(argv[i]) << " [" << variant.name << "] ===\n"
                << Markdown::parseStreamingMarkdownToJson(markdown, options) << "\n";
    }
  }
  return 0;
}

} // namespace

int main(int argc, char **argv) {
  if (argc > 1 && std::string(argv[1]) == "--streaming") {
    return dumpStreaming(argc, argv);
  }

  const std::vector<Variant> variants = {
      {"defaults-gfm", Markdown::Md4cFlags{}, true},     {"defaults-commonmark", Markdown::Md4cFlags{}, false},
      {"extensions-off-gfm", allDisabled(), true},       {"extensions-on-gfm", allEnabled(), true},
      {"extensions-on-commonmark", allEnabled(), false},
  };

  Markdown::MD4CParser parser;
  for (int i = 1; i < argc; i++) {
    std::string markdown;
    if (!readFile(argv[i], markdown)) {
      return 2;
    }

    for (const Variant &variant : variants) {
      const auto root = parser.parse(markdown, variant.flags, variant.isGFM);
      std::cout << "=== " << basename(argv[i]) << " [" << variant.name << "] ===\n"
                << (root ? Markdown::ASTSerializer::serialize(*root) : std::string("<null>")) << "\n";
    }
  }
  return 0;
}
