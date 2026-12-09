// Web entry for code highlighting, linked with the native highlighter as an
// emscripten main module. Grammars are side modules registered at runtime, so
// this registry replaces the generated static one.

#include "CodeBlockHighlighter.hpp"
#include "HighlightGrammars.hpp"

#include <dlfcn.h>
#include <emscripten.h>

#include <string>
#include <unordered_map>
#include <vector>

namespace {

struct RegisteredGrammar {
  std::string id;
  Markdown::GrammarEntry entry;
};

std::unordered_map<std::string, RegisteredGrammar> &registry() {
  static std::unordered_map<std::string, RegisteredGrammar> grammars;
  return grammars;
}

} // namespace

namespace Markdown {

const GrammarEntry *findGrammar(const char *canonicalId) {
  if (canonicalId == nullptr) {
    return nullptr;
  }
  auto it = registry().find(canonicalId);
  return it == registry().end() ? nullptr : &it->second.entry;
}

} // namespace Markdown

extern "C" {

// Registers the grammar a loaded side module exports as
// enrm_grammar_{language,query,locals}. Returns 1 on success.
EMSCRIPTEN_KEEPALIVE int registerGrammar(const char *id, const char *path) {
  void *handle = dlopen(path, RTLD_NOW | RTLD_LOCAL);
  if (handle == nullptr) {
    return 0;
  }
  using LanguageFn = const TSLanguage *(*)(void);
  using QueryFn = const char *(*)(void);
  auto language = reinterpret_cast<LanguageFn>(dlsym(handle, "enrm_grammar_language"));
  auto query = reinterpret_cast<QueryFn>(dlsym(handle, "enrm_grammar_query"));
  auto locals = reinterpret_cast<QueryFn>(dlsym(handle, "enrm_grammar_locals"));
  if (language == nullptr || query == nullptr || locals == nullptr) {
    return 0;
  }
  RegisteredGrammar &grammar = registry()[id];
  grammar.id = id;
  grammar.entry = {grammar.id.c_str(), language, query(), locals()};
  return 1;
}

EMSCRIPTEN_KEEPALIVE uint32_t maxHighlightBytes() {
  return static_cast<uint32_t>(Markdown::kMaxHighlightBytes);
}

// Highlights `code` and returns the token count followed by (start, end, type)
// triplets in UTF-16 units, valid until the next call.
EMSCRIPTEN_KEEPALIVE const uint32_t *highlight(const char *code, const char *language) {
  static std::vector<uint32_t> out;
  out.assign(1, 0);
  for (const Markdown::HighlightToken &token : Markdown::highlightCode(code, language)) {
    out.push_back(token.start);
    out.push_back(token.end);
    out.push_back(static_cast<uint32_t>(token.type));
  }
  out[0] = static_cast<uint32_t>(out.size() / 3);
  return out.data();
}

} // extern "C"
