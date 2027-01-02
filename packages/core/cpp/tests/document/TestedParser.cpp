#include "TestedParser.hpp"

#include "Md4cDocumentParser.hpp"

std::unique_ptr<Markdown::DocumentParser> documents::makeParser(const Markdown::DocumentOptions &options) {
  return std::make_unique<Markdown::Md4cDocumentParser>(options);
}
