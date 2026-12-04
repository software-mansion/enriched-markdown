#include "doctest/doctest.h"

#include "CodeBlockHighlighter.hpp"

#include <chrono>
#include <optional>
#include <string>
#include <thread>
#include <vector>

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

TEST_CASE("#is-not? local patterns skip local variables") {
  const std::string ruby = "full = name.strip; puts full";
  CHECK(typeOf(ruby, "ruby", "full", 1) == HighlightTokenType::Variable);
  CHECK(typeOf(ruby, "ruby", "full", 2) == HighlightTokenType::Variable);
  CHECK(typeOf(ruby, "ruby", "name") == HighlightTokenType::Function);

  const std::string js = "function load(require) { return require(\"x\"); }";
  CHECK(typeOf(js, "javascript", "require", 1) == HighlightTokenType::Variable);
  CHECK(typeOf(js, "javascript", "require", 2) == HighlightTokenType::Variable);
}

TEST_CASE("TypeScript and TSX inherit the JavaScript locals") {
  const std::string ts = "function f(require: string) { return require; }";
  CHECK(typeOf(ts, "typescript", "require", 2) == HighlightTokenType::Variable);
  CHECK(typeOf(ts, "tsx", "require", 2) == HighlightTokenType::Variable);
}

TEST_CASE("an unmapped capture name does not replace a mapped one") {
  CHECK(typeOf("fn f<'AB>() {}", "rust", "AB") == HighlightTokenType::Type);
}

TEST_CASE("a method scope does not see outer locals, a block does") {
  const std::string ruby = "x = 1\ndef m\n  x\nend\n[1].each { x }";
  CHECK(typeOf(ruby, "ruby", "x", 2) == HighlightTokenType::Function);
  CHECK(typeOf(ruby, "ruby", "x", 3) == HighlightTokenType::Variable);
}

TEST_CASE("a scope ends right before the code that follows it") {
  const std::string js = "function load(require) {}require(\"x\");";
  CHECK(typeOf(js, "javascript", "require", 1) == HighlightTokenType::Variable);
  CHECK(typeOf(js, "javascript", "require", 2) == HighlightTokenType::Function);
}

namespace {
bool sameTokens(const std::vector<Markdown::HighlightToken> &a, const std::vector<Markdown::HighlightToken> &b) {
  if (a.size() != b.size()) {
    return false;
  }
  for (size_t i = 0; i < a.size(); ++i) {
    if (a[i].start != b[i].start || a[i].end != b[i].end || a[i].type != b[i].type) {
      return false;
    }
  }
  return true;
}

double millisecondsToHighlight(const std::string &code, const std::string &language) {
  const auto start = std::chrono::steady_clock::now();
  highlightCode(code, language);
  return std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - start).count();
}
} // namespace

TEST_CASE("prepareHighlighting compiles the language so its first highlight does not") {
  // No earlier case highlights C++. Its query takes milliseconds to compile; a highlight of a few lines
  // with it compiled takes a small part of that.
  const auto start = std::chrono::steady_clock::now();
  Markdown::prepareHighlighting("cpp");
  const double prepare = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - start).count();
  const std::string cpp = "int main() {\n  return 0;\n}";
  CHECK(millisecondsToHighlight(cpp, "cpp") * 4 < prepare);
  CHECK(typeOf(cpp, "cpp", "return") == HighlightTokenType::Keyword);
}

TEST_CASE("prepareHighlighting takes a fence's name whose grammar has another one") {
  // `cs` reaches the `c-sharp` grammar; no earlier case highlights C#.
  const auto start = std::chrono::steady_clock::now();
  Markdown::prepareHighlighting("cs");
  const double prepare = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - start).count();
  const std::string cs = "class A {\n  int F() { return 1; }\n}";
  CHECK(millisecondsToHighlight(cs, "csharp") * 4 < prepare);
  CHECK_FALSE(highlightCode(cs, "csharp").empty());
}

TEST_CASE("prepareHighlighting ignores languages it does not know") {
  Markdown::prepareHighlighting("");
  Markdown::prepareHighlighting("not-a-language");
  CHECK(highlightCode("x = 1", "not-a-language").empty());
}

TEST_CASE("languages prepared and highlighted from several threads at once highlight as on one") {
  // Languages no earlier case highlights, so their queries compile here, several threads asking for
  // each at once.
  const std::vector<std::pair<std::string, std::string>> samples = {
      {"go", "func main() { x := 1 }"},
      {"java", "class A { int f() { return 1; } }"},
      {"c", "int f(void) { return 1; }"},
      {"css", "a { color: red; }"},
  };
  std::vector<std::vector<Markdown::HighlightToken>> results(samples.size() * 4);
  std::vector<std::thread> threads;
  for (size_t i = 0; i < results.size(); ++i) {
    threads.emplace_back([&, i] {
      const auto &sample = samples[i % samples.size()];
      if (i % 2 == 0) {
        Markdown::prepareHighlighting(sample.first);
      }
      results[i] = highlightCode(sample.second, sample.first);
    });
  }
  for (auto &thread : threads) {
    thread.join();
  }
  for (size_t i = 0; i < results.size(); ++i) {
    const auto &sample = samples[i % samples.size()];
    CHECK_FALSE(results[i].empty());
    CHECK(sameTokens(results[i], highlightCode(sample.second, sample.first)));
  }
}
