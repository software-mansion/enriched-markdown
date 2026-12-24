#include "doctest/doctest.h"

#include "HighlightPredicates.hpp"

#include <string>

using Markdown::highlight::HighlightPattern;

namespace {
bool matches(const std::string &pattern, const std::string &text) {
  auto compiled = HighlightPattern::compile(pattern);
  REQUIRE(compiled.has_value());
  return compiled->matches(text);
}
} // namespace

TEST_CASE("HighlightPattern matches the regex subset of highlight queries") {
  CHECK(matches("^[A-Z]", "Foo"));
  CHECK_FALSE(matches("^[A-Z]", "foo"));
  CHECK(matches("^[A-Z][A-Z_]*$", "MAX_RETRIES"));
  CHECK_FALSE(matches("^[A-Z][A-Z_]*$", "MAX1"));
  CHECK(matches("^_*[A-Z][A-Z\\d_]+$", "__A1"));
  CHECK_FALSE(matches("^_*[A-Z][A-Z\\d_]+$", "_A"));
  CHECK(matches("^_?[A-Z]", "_X"));
  CHECK(matches("^--", "--color"));
  CHECK_FALSE(matches("^-", "a-b"));
  CHECK(matches("^(print|println)$", "println"));
  CHECK_FALSE(matches("^(print|println)$", "printf"));
  CHECK(matches("^__(FILE|LINE)__$", "__LINE__"));
  CHECK_FALSE(matches("^[A-Z]+$'", "ABC"));
  CHECK_FALSE(matches("^[A-Z]", "\xc3\x89"));
}

TEST_CASE("HighlightPattern rejects syntax outside the subset") {
  for (const char *source : {"a", "", "^.", "^a{2}", "^\\w", "^a\\.b", "^[^a]", "^[\\.]", "^(?i)a", "^(a(b))",
                             "^(a|b)*", "^a**", "^$*", "^[a", "^(a", "^\xc3\xa9+", "^[a-\xc3\xa9]"}) {
    CAPTURE(source);
    CHECK_FALSE(HighlightPattern::compile(source).has_value());
  }
}
