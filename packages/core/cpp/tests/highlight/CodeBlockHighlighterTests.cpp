#include "doctest/doctest.h"

#include "CodeBlockHighlighter.hpp"

#include <optional>
#include <string>

using Markdown::highlightCode;
using Markdown::HighlightTokenType;

namespace {
std::optional<HighlightTokenType> typeOf(const std::string &code, const std::string &language,
                                         const std::string &fragment, int occurrence = 1) {
  size_t at = std::string::npos;
  for (int i = 0; i < occurrence; ++i) {
    at = code.find(fragment, at == std::string::npos ? 0 : at + 1);
  }
  REQUIRE(at != std::string::npos);
  for (const auto &token : highlightCode(code, language)) {
    if (token.start <= at && at < token.end) {
      return token.type;
    }
  }
  return std::nullopt;
}
} // namespace

TEST_CASE("#match? applies a pattern only to matching nodes") {
  const std::string python = "MAX_RETRIES = 3\ndef greet(name: str):\n    return name";
  CHECK(typeOf(python, "python", "MAX_RETRIES") == HighlightTokenType::Constant);
  CHECK(typeOf(python, "python", "name", 1) == HighlightTokenType::Variable);
  CHECK(typeOf(python, "python", "name", 2) == HighlightTokenType::Variable);

  const std::string ts = "function f(a, b) { return a + b * 2; }";
  CHECK(typeOf(ts, "typescript", "f(") == HighlightTokenType::Function);
  CHECK(typeOf(ts, "typescript", "a +") == HighlightTokenType::Variable);
  CHECK(typeOf(ts, "typescript", "b *") == HighlightTokenType::Variable);

  const std::string bash = "echo -n hi";
  CHECK(typeOf(bash, "bash", "echo") == HighlightTokenType::Function);
  CHECK(typeOf(bash, "bash", "-n") == HighlightTokenType::Constant);
}

TEST_CASE("#eq? applies a pattern only to the named identifier") {
  const std::string js = "const greet = (name) => `Hi, ${name}`; console.log(require(\"x\"));";
  CHECK(typeOf(js, "javascript", "name", 1) == HighlightTokenType::Variable);
  CHECK(typeOf(js, "javascript", "name", 2) == HighlightTokenType::Variable);
  CHECK(typeOf(js, "javascript", "console") == HighlightTokenType::Variable);
  CHECK(typeOf(js, "javascript", "require") == HighlightTokenType::Function);
}

TEST_CASE("the last matching pattern wins for a node") {
  const std::string python = "class Client(Base): pass\nMAX = Client()";
  CHECK(typeOf(python, "python", "Client") == HighlightTokenType::Type);
  CHECK(typeOf(python, "python", "MAX") == HighlightTokenType::Constant);
}
