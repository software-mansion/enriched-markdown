#include "CodeBlockHighlighter.hpp"

// Stub compiled when the syntax highlighting module is disabled. The real
// implementation defines the same symbol under ENRICHED_MARKDOWN_CODE_HIGHLIGHT,
// so exactly one definition exists in any build configuration.

#if !defined(ENRICHED_MARKDOWN_CODE_HIGHLIGHT)

namespace Markdown {

std::vector<HighlightToken> highlightCode(const std::string & /*code*/, const std::string & /*language*/) {
  return {};
}

void prepareHighlighting(const std::string & /*language*/) {}

size_t highlightQueriesCompiled() {
  return 0;
}

} // namespace Markdown

#else

#include <atomic>

#include "CodeBlockLanguages.hpp"
#include "HighlightGrammars.hpp"
#include "HighlightPredicates.hpp"

#include <tree_sitter/api.h>

#include <algorithm>
#include <chrono>
#include <cstring>
#include <future>
#include <memory>
#include <mutex>
#include <optional>
#include <string_view>
#include <unordered_map>

namespace Markdown {

namespace {

// tree-sitter highlight capture names, flattened to their leading dotted
// prefix. The longest matching prefix wins, so "variable.member" resolves to
// Property while a bare "variable" resolves to Variable. Names with no entry
// (for example "spell", "none") are skipped and leave their bytes uncolored.
struct CaptureMapping {
  const char *prefix;
  HighlightTokenType type;
};

constexpr CaptureMapping kCaptureMappings[] = {
    {"keyword", HighlightTokenType::Keyword},
    {"operator", HighlightTokenType::Operator},
    {"punctuation", HighlightTokenType::Punctuation},
    {"string", HighlightTokenType::String},
    {"escape", HighlightTokenType::String},
    {"character", HighlightTokenType::String},
    {"number", HighlightTokenType::Number},
    {"float", HighlightTokenType::Number},
    {"boolean", HighlightTokenType::Constant},
    {"constant", HighlightTokenType::Constant},
    {"comment", HighlightTokenType::Comment},
    {"function", HighlightTokenType::Function},
    {"method", HighlightTokenType::Function},
    {"constructor", HighlightTokenType::Type},
    {"type", HighlightTokenType::Type},
    {"module", HighlightTokenType::Type},
    {"namespace", HighlightTokenType::Type},
    {"variable", HighlightTokenType::Variable},
    {"parameter", HighlightTokenType::Variable},
    {"variable.member", HighlightTokenType::Property},
    {"property", HighlightTokenType::Property},
    {"field", HighlightTokenType::Property},
    {"tag", HighlightTokenType::Tag},
    {"attribute", HighlightTokenType::Attribute},
    {"embedded", HighlightTokenType::Embedded},
    {"injection", HighlightTokenType::Embedded},
};

// A capture name matches a prefix only on dotted boundaries so "type" never
// swallows "typename"-style names. Returns false when nothing maps.
bool mapCaptureName(const char *name, uint32_t length, HighlightTokenType &out) {
  size_t best = 0;
  bool found = false;
  for (const CaptureMapping &m : kCaptureMappings) {
    size_t plen = std::strlen(m.prefix);
    if (plen > length || plen < best) {
      continue;
    }
    if (std::strncmp(name, m.prefix, plen) != 0) {
      continue;
    }
    if (plen != length && name[plen] != '.') {
      continue;
    }
    best = plen;
    out = m.type;
    found = true;
  }
  return found;
}

constexpr uint32_t kNoCapture = UINT32_MAX;

// locals.scm + highlights.scm as one query, locals first, as in tree-sitter-highlight.
struct HighlightQuery {
  std::unique_ptr<TSQuery, decltype(&ts_query_delete)> query{nullptr, ts_query_delete};
  std::vector<highlight::PatternPredicates> predicates;        // indexed by pattern
  std::vector<std::optional<HighlightTokenType>> captureTypes; // indexed by capture id
  uint32_t localsPatternCount = 0;
  uint32_t scopeCapture = kNoCapture;
  uint32_t definitionCapture = kNoCapture;
  uint32_t referenceCapture = kNoCapture;
};

// Compiles locals.scm + highlights.scm for the language; nullptr when the query
// does not compile.
std::unique_ptr<HighlightQuery> compileQuery(const GrammarEntry &grammar, const TSLanguage *language) {
  // nullptr in a registry generated before locals existed.
  const char *locals = grammar.localsQuery != nullptr ? grammar.localsQuery : "";
  const std::string source = std::string(locals) + grammar.highlightsQuery;
  uint32_t errorOffset = 0;
  TSQueryError errorType = TSQueryErrorNone;
  std::unique_ptr<HighlightQuery> compiled;
  TSQuery *query =
      ts_query_new(language, source.c_str(), static_cast<uint32_t>(source.size()), &errorOffset, &errorType);
  if (query != nullptr) {
    compiled = std::make_unique<HighlightQuery>();
    compiled->query.reset(query);
    compiled->predicates = highlight::parseQueryPredicates(query);
    const uint32_t localsLength = static_cast<uint32_t>(std::strlen(locals));
    while (compiled->localsPatternCount < ts_query_pattern_count(query) &&
           ts_query_start_byte_for_pattern(query, compiled->localsPatternCount) < localsLength) {
      ++compiled->localsPatternCount;
    }
    for (uint32_t id = 0; id < ts_query_capture_count(query); ++id) {
      uint32_t length = 0;
      const char *name = ts_query_capture_name_for_id(query, id, &length);
      const std::string_view view(name, length);
      HighlightTokenType type;
      compiled->captureTypes.push_back(mapCaptureName(name, length, type) ? std::optional(type) : std::nullopt);
      if (view == "local.scope") {
        compiled->scopeCapture = id;
      } else if (view == "local.definition") {
        compiled->definitionCapture = id;
      } else if (view == "local.reference") {
        compiled->referenceCapture = id;
      }
    }
  }
  return compiled;
}

// Compiled queries are immutable after creation and reused across calls, from
// any thread. A nullptr marks a query that failed to compile (or ran out of
// memory compiling) so it is not retried. A compile takes up to tens of
// milliseconds, so it runs outside the lock: a compile running off the main
// thread (prepareHighlighting) does not hold up the main thread highlighting
// another language, and a thread asking for a language another one is
// compiling waits for that compile rather than running its own.
std::atomic<size_t> queriesCompiled{0};

const HighlightQuery *queryForGrammar(const GrammarEntry &grammar, const TSLanguage *language) {
  using Compiled = std::shared_ptr<const HighlightQuery>;
  // Never destroyed: a compile can still be running on another thread when the process exits. Entries
  // are never erased, so the queries handed out stay valid.
  static std::mutex &mutex = *new std::mutex;
  static auto &cache = *new std::unordered_map<const TSLanguage *, std::shared_future<Compiled>>;

  std::optional<std::promise<Compiled>> promise;
  std::shared_future<Compiled> compiled;
  {
    std::lock_guard<std::mutex> lock(mutex);
    auto it = cache.find(language);
    if (it != cache.end()) {
      compiled = it->second;
    } else {
      promise.emplace();
      compiled = promise->get_future().share();
      cache.emplace(language, compiled);
    }
  }
  if (promise) {
    queriesCompiled.fetch_add(1, std::memory_order_relaxed);
    Compiled query;
    try {
      query = compileQuery(grammar, language);
    } catch (...) {}
    promise->set_value(std::move(query));
  }
  return compiled.get().get();
}

// Precomputes, for every byte offset that starts a code point, the number of
// UTF-16 code units preceding it. Token boundaries always land on code-point
// boundaries, so mapping a byte offset is a single lookup. Astral code points
// (4-byte UTF-8) contribute a surrogate pair (+2).
std::vector<uint32_t> buildUtf16PrefixMap(const std::string &code) {
  const size_t n = code.size();
  std::vector<uint32_t> prefix(n + 1, 0);
  uint32_t units = 0;
  size_t i = 0;
  while (i < n) {
    unsigned char c = static_cast<unsigned char>(code[i]);
    size_t len;
    uint32_t width;
    if (c < 0x80) {
      len = 1;
      width = 1;
    } else if ((c >> 5) == 0x6) {
      len = 2;
      width = 1;
    } else if ((c >> 4) == 0xE) {
      len = 3;
      width = 1;
    } else if ((c >> 3) == 0x1E) {
      len = 4;
      width = 2;
    } else {
      len = 1;
      width = 1;
    }
    units += width;
    for (size_t k = 1; k <= len && i + k <= n; ++k) {
      prefix[i + k] = units;
    }
    i += len;
  }
  return prefix;
}

using ParserPtr = std::unique_ptr<TSParser, decltype(&ts_parser_delete)>;
using TreePtr = std::unique_ptr<TSTree, decltype(&ts_tree_delete)>;
using CursorPtr = std::unique_ptr<TSQueryCursor, decltype(&ts_query_cursor_delete)>;
using Clock = std::chrono::steady_clock;

template <typename State> bool pastDeadline(State *state) {
  return Clock::now() >= *static_cast<const Clock::time_point *>(state->payload);
}

const char *readSource(void *payload, uint32_t byte, TSPoint, uint32_t *length) {
  const std::string_view &source = *static_cast<const std::string_view *>(payload);
  if (byte >= source.size()) {
    *length = 0;
    return "";
  }
  *length = static_cast<uint32_t>(source.size() - byte);
  return source.data() + byte;
}

} // namespace

// Resolves the language to a compiled grammar, parses the code, runs the
// grammar's highlight query, resolves overlapping captures (innermost span
// wins per byte), and returns coalesced foreground-only tokens with UTF-16
// offsets. Any failure along the way degrades to an empty vector (plain
// rendering).
std::vector<HighlightToken> highlightCode(const std::string &code, const std::string &language) {
  try {
    if (code.empty()) {
      return {};
    }

    std::string grammarId = canonicalGrammarId(language);
    if (grammarId.empty()) {
      return {};
    }
    const GrammarEntry *grammar = findGrammar(grammarId.c_str());
    if (grammar == nullptr) {
      return {};
    }

    if (code.size() > kMaxHighlightBytes) {
      return {};
    }
    size_t lines = 1;
    for (char c : code) {
      if (c == '\n' && ++lines > kMaxHighlightLines) {
        return {};
      }
    }

    ParserPtr parser(ts_parser_new(), ts_parser_delete);
    if (!parser) {
      return {};
    }
    const TSLanguage *tsLanguage = grammar->language();
    if (tsLanguage == nullptr || !ts_parser_set_language(parser.get(), tsLanguage)) {
      return {};
    }

    const HighlightQuery *highlightQuery = queryForGrammar(*grammar, tsLanguage);
    if (highlightQuery == nullptr) {
      return {};
    }
    const HighlightQuery &q = *highlightQuery;

    std::string_view source(code);
    Clock::time_point deadline = Clock::now() + kHighlightTimeBudget;
    TreePtr tree(ts_parser_parse_with_options(parser.get(), nullptr,
                                              TSInput{&source, readSource, TSInputEncodingUTF8, nullptr},
                                              TSParseOptions{&deadline, pastDeadline<TSParseState>}),
                 ts_tree_delete);
    if (!tree) {
      return {};
    }

    CursorPtr cursor(ts_query_cursor_new(), ts_query_cursor_delete);
    if (!cursor) {
      return {};
    }
    const TSQueryCursorOptions cursorOptions{&deadline, pastDeadline<TSQueryCursorState>};
    ts_query_cursor_exec_with_options(cursor.get(), q.query.get(), ts_tree_root_node(tree.get()), &cursorOptions);

    struct Capture {
      TSNode node;
      uint32_t id;
      uint32_t pattern;
    };
    std::vector<Capture> all;
    TSQueryMatch match;
    uint32_t index = 0;
    uint32_t captureCount = 0;
    while (ts_query_cursor_next_capture(cursor.get(), &match, &index)) {
      if (++captureCount % 64 == 0 && Clock::now() >= deadline) {
        return {};
      }
      if (!highlight::satisfiesPredicates(q.predicates[match.pattern_index].text, match, code)) {
        ts_query_cursor_remove_match(cursor.get(), match.id);
        continue;
      }
      all.push_back({match.captures[index].node, match.captures[index].index, match.pattern_index});
    }
    if (Clock::now() >= deadline) {
      return {};
    }

    // Per node, as in tree-sitter-highlight: locals track scopes and definitions,
    // the last highlight wins, and a local skips #is-not? local patterns.
    struct Scope {
      uint32_t end;
      bool inherits;
      std::unordered_map<std::string_view, std::optional<HighlightTokenType>> definitions;
    };
    std::vector<Scope> scopes{{UINT32_MAX, false, {}}};
    struct Span {
      uint32_t start;
      uint32_t end;
      HighlightTokenType type;
    };
    std::vector<Span> captures;

    for (size_t i = 0; i < all.size();) {
      const TSNode node = all[i].node;
      size_t last = i + 1;
      while (last < all.size() && ts_node_eq(all[last].node, node)) {
        ++last;
      }
      const uint32_t start = ts_node_start_byte(node);
      const uint32_t end = ts_node_end_byte(node);
      const std::string_view name = source.substr(start, end - start);
      // Ends are exclusive, so a scope ending at `start` is already over
      // (tree-sitter-highlight uses `>` and keeps it one byte too long).
      while (start >= scopes.back().end) {
        scopes.pop_back();
      }

      std::optional<HighlightTokenType> *definition = nullptr;
      std::optional<HighlightTokenType> referenceType;
      for (; i < last && all[i].pattern < q.localsPatternCount; ++i) {
        if (all[i].id == q.scopeCapture) {
          definition = nullptr;
          scopes.push_back({end, q.predicates[all[i].pattern].scopeInherits, {}});
        } else if (all[i].id == q.definitionCapture) {
          referenceType.reset();
          definition = &(scopes.back().definitions[name] = std::nullopt);
        } else if (all[i].id == q.referenceCapture && definition == nullptr) {
          for (auto scope = scopes.rbegin(); scope != scopes.rend(); ++scope) {
            auto found = scope->definitions.find(name);
            if (found != scope->definitions.end()) {
              referenceType = found->second;
              break;
            }
            if (!scope->inherits) {
              break;
            }
          }
        }
      }
      if (i == last) {
        continue;
      }

      // Unlike tree-sitter-highlight, an unmapped name (@spell) never wins.
      const bool isLocal = definition != nullptr || referenceType.has_value();
      std::optional<HighlightTokenType> type = q.captureTypes[all[i].id];
      for (++i; i < last; ++i) {
        if (q.captureTypes[all[i].id] && !(isLocal && q.predicates[all[i].pattern].notLocal)) {
          type = q.captureTypes[all[i].id];
        }
      }
      if (definition != nullptr) {
        *definition = type;
      }
      const std::optional<HighlightTokenType> painted = referenceType ? referenceType : type;
      if (painted && end > start && end <= code.size()) {
        captures.push_back({start, end, *painted});
      }
    }
    if (captures.empty()) {
      return {};
    }

    std::stable_sort(captures.begin(), captures.end(),
                     [](const Span &a, const Span &b) { return (a.end - a.start) > (b.end - b.start); });

    std::vector<int8_t> byteType(code.size(), -1);
    // Innermost wins: paint widest spans first so tighter ones overwrite.
    for (const Span &span : captures) {
      for (uint32_t b = span.start; b < span.end; ++b) {
        byteType[b] = static_cast<int8_t>(span.type);
      }
    }

    std::vector<uint32_t> u16 = buildUtf16PrefixMap(code);
    std::vector<HighlightToken> tokens;
    size_t b = 0;
    const size_t n = code.size();
    while (b < n) {
      if (byteType[b] < 0) {
        ++b;
        continue;
      }
      int8_t type = byteType[b];
      size_t runStart = b;
      while (b < n && byteType[b] == type) {
        ++b;
      }
      tokens.push_back({u16[runStart], u16[b], static_cast<HighlightTokenType>(type)});
    }
    return tokens;
  } catch (...) {
    return {};
  }
}

void prepareHighlighting(const std::string &language) {
  try {
    const std::string grammarId = canonicalGrammarId(language);
    if (grammarId.empty()) {
      return;
    }
    const GrammarEntry *grammar = findGrammar(grammarId.c_str());
    const TSLanguage *tsLanguage = grammar != nullptr ? grammar->language() : nullptr;
    if (tsLanguage != nullptr) {
      queryForGrammar(*grammar, tsLanguage);
    }
  } catch (...) {}
}

size_t highlightQueriesCompiled() {
  return queriesCompiled.load(std::memory_order_relaxed);
}

} // namespace Markdown

#endif
