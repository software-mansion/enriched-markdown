#include "doctest/doctest.h"

#include "HighlightGrammars.hpp"
#include "HighlightPredicates.hpp"

#include <cstring>
#include <sstream>
#include <string>
#include <vector>

extern "C" const TSLanguage *tree_sitter_python(void);

namespace {
std::vector<std::string> captures(const char *querySource, const std::string &code) {
  uint32_t errorOffset = 0;
  TSQueryError error = TSQueryErrorNone;
  TSQuery *query = ts_query_new(tree_sitter_python(), querySource, static_cast<uint32_t>(std::strlen(querySource)),
                                &errorOffset, &error);
  REQUIRE(query != nullptr);
  const auto predicates = Markdown::highlight::parseQueryPredicates(query);

  TSParser *parser = ts_parser_new();
  ts_parser_set_language(parser, tree_sitter_python());
  TSTree *tree = ts_parser_parse_string(parser, nullptr, code.c_str(), static_cast<uint32_t>(code.size()));
  TSQueryCursor *cursor = ts_query_cursor_new();
  ts_query_cursor_exec(cursor, query, ts_tree_root_node(tree));

  std::vector<std::string> out;
  TSQueryMatch match;
  uint32_t index = 0;
  while (ts_query_cursor_next_capture(cursor, &match, &index)) {
    if (!Markdown::highlight::satisfiesPredicates(predicates[match.pattern_index].text, match, code)) {
      ts_query_cursor_remove_match(cursor, match.id);
      continue;
    }
    const TSQueryCapture &capture = match.captures[index];
    uint32_t length = 0;
    const char *name = ts_query_capture_name_for_id(query, capture.index, &length);
    const uint32_t start = ts_node_start_byte(capture.node);
    out.push_back(std::string(name, length) + "=" + code.substr(start, ts_node_end_byte(capture.node) - start));
  }

  ts_query_cursor_delete(cursor);
  ts_tree_delete(tree);
  ts_parser_delete(parser);
  ts_query_delete(query);
  return out;
}

using List = std::vector<std::string>;
} // namespace

TEST_CASE("#match?, #eq? and #any-of? need every node of the capture to pass") {
  CHECK(captures(R"(((identifier) @id (#match? @id "^B")))", "foo = Bar") == List{"id=Bar"});
  CHECK(captures(R"(((identifier) @id (#eq? @id "foo")))", "foo = Bar") == List{"id=foo"});
  CHECK(captures(R"(((identifier) @id (#any-of? @id "foo" "baz")))", "foo = Bar") == List{"id=foo"});
  CHECK(captures(R"(((comment)+ @c (#match? @c "^# a")))", "# a\n# a\n").size() == 2);
  CHECK(captures(R"(((comment)+ @c (#match? @c "^# a")))", "# a\n# b\n").empty());
  CHECK(captures(R"(((identifier) @id (#is-not? local) (#set! key "v")))", "foo") == List{"id=foo"});
}

TEST_CASE("a pattern with an unsupported predicate is disabled") {
  for (const char *predicate : {R"((#match? @bad "^a{2}"))", R"((#not-match? @bad "^b"))", R"((#lua-match? @bad "^a"))",
                                R"((#any-of? @bad @plain))", R"((#eq? @bad @bad))"}) {
    CAPTURE(predicate);
    const std::string query = std::string("(identifier) @plain\n((identifier) @bad ") + predicate + ")";
    CHECK(captures(query.c_str(), "aa") == List{"plain=aa"});
  }
}

TEST_CASE("#is-not? local and #set! local.scope-inherits are read") {
  uint32_t errorOffset = 0;
  TSQueryError error = TSQueryErrorNone;
  const char *source =
      R"(((identifier) @a (#is-not? local)) ((block) @b (#set! local.scope-inherits false)) (identifier) @c)";
  TSQuery *query =
      ts_query_new(tree_sitter_python(), source, static_cast<uint32_t>(std::strlen(source)), &errorOffset, &error);
  REQUIRE(query != nullptr);
  const auto predicates = Markdown::highlight::parseQueryPredicates(query);
  CHECK(predicates[0].notLocal);
  CHECK_FALSE(predicates[1].scopeInherits);
  CHECK_FALSE(predicates[2].notLocal);
  CHECK(predicates[2].scopeInherits);
  ts_query_delete(query);
}

TEST_CASE("every vendored locals and highlights query compiles with supported predicates") {
  std::stringstream languages(HIGHLIGHT_LANGUAGES);
  size_t count = 0;
  for (std::string id; std::getline(languages, id, ',');) {
    CAPTURE(id);
    const Markdown::GrammarEntry *grammar = Markdown::findGrammar(id.c_str());
    REQUIRE(grammar != nullptr);
    const std::string source = std::string(grammar->localsQuery) + grammar->highlightsQuery;
    uint32_t errorOffset = 0;
    TSQueryError error = TSQueryErrorNone;
    TSQuery *query =
        ts_query_new(grammar->language(), source.c_str(), static_cast<uint32_t>(source.size()), &errorOffset, &error);
    CAPTURE(source.substr(errorOffset, 80));
    REQUIRE(query != nullptr);
    for (uint32_t pattern = 0; pattern < ts_query_pattern_count(query); ++pattern) {
      Markdown::highlight::PatternPredicates predicates;
      CAPTURE(source.substr(ts_query_start_byte_for_pattern(query, pattern), 120));
      CHECK(Markdown::highlight::parsePredicates(query, pattern, predicates));
    }
    ts_query_delete(query);
    ++count;
  }
  CHECK(count > 1);
}
