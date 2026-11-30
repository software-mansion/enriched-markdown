#include "doctest/doctest.h"

#include "HighlightPredicates.hpp"

#include <algorithm>
#include <filesystem>
#include <fstream>
#include <set>
#include <sstream>
#include <string>
#include <vector>

using Markdown::highlight::HighlightPattern;

namespace {
using Predicate = std::vector<std::string>; // operator, then @captures and "strings

bool matches(const std::string &pattern, const std::string &text) {
  auto compiled = HighlightPattern::compile(pattern);
  REQUIRE(compiled.has_value());
  return compiled->matches(text);
}

// Predicates in a .scm file, skipping comments, strings unescaped like tree-sitter.
std::vector<Predicate> predicates(const std::string &scm) {
  std::vector<Predicate> out;
  bool open = false;
  for (size_t i = 0; i < scm.size(); ++i) {
    const char c = scm[i];
    if (c == ';') {
      i = scm.find('\n', i);
      if (i == std::string::npos) {
        break;
      }
    } else if (c == '"') {
      std::string value = "\"";
      for (++i; i < scm.size() && scm[i] != '"'; ++i) {
        if (scm[i] == '\\' && i + 1 < scm.size()) {
          const char next = scm[++i];
          value += next == 'n' ? '\n' : next == 'r' ? '\r' : next == 't' ? '\t' : next == '0' ? '\0' : next;
        } else {
          value += scm[i];
        }
      }
      if (open) {
        out.back().push_back(value);
      }
    } else if (c == ')') {
      open = false;
    } else if (c == '#' || (c == '@' && open)) {
      const size_t end = std::min(scm.find_first_of(" \t\n)", i), scm.size());
      if (c == '#') {
        out.push_back({scm.substr(i, end - i)});
        open = true;
      } else {
        out.back().push_back(scm.substr(i, end - i));
      }
      i = end - 1;
    }
  }
  return out;
}

std::string problem(const Predicate &p) {
  static const std::set<std::string> textPredicates = {"#eq?",     "#not-eq?",    "#any-eq?",    "#any-not-eq?",
                                                       "#match?",  "#not-match?", "#any-match?", "#any-not-match?",
                                                       "#any-of?", "#not-any-of?"};
  if (textPredicates.count(p[0]) == 0) {
    return "";
  }
  if (p[0] != "#eq?" && p[0] != "#match?" && p[0] != "#any-of?") {
    return "unsupported form";
  }
  if (p[0] == "#eq?" && p.size() > 2 && p[2][0] == '@') {
    return "#eq? between two captures";
  }
  if (p[0] == "#match?" && (p.size() < 3 || !HighlightPattern::compile(p[2].substr(1)))) {
    return "unsupported regex";
  }
  return "";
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

TEST_CASE("every text predicate in the vendored grammars is supported") {
  const auto sample = predicates(
      "; ((a) @a (#match? @a \"(?i)x\"))\n((a) @a (#lua-match? @a \"%u\"))\n"
      "((a) @a (#not-match? @a \"^y\\\\d\"))\n((a) @a (#eq? @a @b))");
  CHECK(sample ==
        std::vector<Predicate>{{"#lua-match?", "@a", "\"%u"}, {"#not-match?", "@a", "\"^y\\d"}, {"#eq?", "@a", "@b"}});
  CHECK(problem(sample[0]).empty());
  CHECK(problem(sample[1]) == "unsupported form");
  CHECK(problem(sample[2]) == "#eq? between two captures");

  size_t count = 0;
  for (const auto &entry : std::filesystem::directory_iterator(HIGHLIGHT_GRAMMARS_DIR)) {
    std::ifstream file(entry.path() / "highlights.scm");
    if (!file) {
      continue;
    }
    std::stringstream scm;
    scm << file.rdbuf();
    for (const Predicate &p : predicates(scm.str())) {
      CAPTURE(entry.path().filename().string());
      CAPTURE(p[0]);
      CAPTURE(p.size() > 2 ? p[2] : "");
      CHECK(problem(p).empty());
      ++count;
    }
  }
  CHECK(count > 0);
}
