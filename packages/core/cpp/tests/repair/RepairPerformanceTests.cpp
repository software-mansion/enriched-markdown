// Guards against the two ways this module could get slow again: a scan that
// is quadratic in line length (streamed paragraphs are unwrapped, so line
// length grows with the paragraph), and a gross per-call regression. Timing
// assertions only run in optimised builds; a Debug build checks that the
// code runs, not how fast.
#include <algorithm>
#include <chrono>
#include <limits>
#include <string>

#include "MarkdownRepair.hpp"
#include "RepairInternal.hpp"
#include "doctest/doctest.h"

using namespace Markdown;

namespace {

// A paragraph with no parentheses or angle brackets, so every `_` used to
// walk back to the line start.
std::string paragraphOfUnderscores(size_t chars) {
  std::string p;
  while (p.size() < chars) {
    p += "some_variable_name and _emphasis_ text ";
  }
  return p;
}

// A paragraph dense in complete links and bare bracket spans, so the
// text-only link handler has to classify every `[` before the open one.
std::string paragraphOfBrackets(size_t chars) {
  std::string p;
  while (p.size() < chars) {
    p += "see [this](http://x.y/z) and [that] or [other](u) ";
  }
  return p;
}

std::string document(size_t paragraphs, size_t charsPerParagraph,
                     std::string (*paragraph)(size_t) = paragraphOfUnderscores, std::string_view tail = "and _open") {
  std::string doc;
  for (size_t i = 0; i < paragraphs; ++i) {
    doc += paragraph(charsPerParagraph) + "\n\n";
  }
  return doc + std::string(tail);
}

// The fastest of several calls: a busy machine only ever adds time, so one
// descheduled call cannot fail a comparison the way an average can.
double millisecondsPerCall(const std::string &doc, int samples, const RepairOptions &options = {}) {
  size_t sink = 0;
  double fastest = std::numeric_limits<double>::infinity();
  for (int i = 0; i < samples; ++i) {
    const auto start = std::chrono::steady_clock::now();
    sink += repairInlineMarkdown(doc, options).size();
    const auto end = std::chrono::steady_clock::now();
    fastest = std::min(fastest, std::chrono::duration<double, std::milli>(end - start).count());
  }
  CHECK(sink > 0);
  return fastest;
}

} // namespace

TEST_CASE("repair cost is linear in line length") {
  const std::string shortLines = document(8, 4000);
  const std::string longLines = document(8, 16000); // 4x the line length
  const double shortMs = millisecondsPerCall(shortLines, 9);
  const double longMs = millisecondsPerCall(longLines, 9);
  MESSAGE("8 x 4000: " << shortMs << " ms, 8 x 16000: " << longMs << " ms");
#ifdef NDEBUG
  // Linear scaling gives ~4x; a scan quadratic in line length gives ~16x.
  CHECK(longMs < 8 * shortMs);
#endif
}

// The underscore case never reaches the text-only link path (no brackets,
// default link mode), so that path gets its own case: every `[` before the
// unmatched one is classified, and classifying one must not cost the
// distance to the line start.
TEST_CASE("text-only link repair is linear in line length") {
  RepairOptions textOnly;
  textOnly.linkMode = LinkMode::TextOnly;
  const std::string shortLines = document(8, 4000, paragraphOfBrackets, "and [open");
  const std::string longLines = document(8, 16000, paragraphOfBrackets, "and [open");
  const double shortMs = millisecondsPerCall(shortLines, 9, textOnly);
  const double longMs = millisecondsPerCall(longLines, 9, textOnly);
  MESSAGE("8 x 4000: " << shortMs << " ms, 8 x 16000: " << longMs << " ms");
#ifdef NDEBUG
  CHECK(longMs < 8 * shortMs);
#endif
}

TEST_CASE("repair of a 64 KB document stays within budget") {
  const std::string doc = document(8, 8000);
  const double ms = millisecondsPerCall(doc, 9);
  MESSAGE("64 KB: " << ms << " ms");
#ifdef NDEBUG
  // ~1 ms on a laptop; the budget is deliberately loose so CI noise cannot
  // fail it, while a quadratic regression (20 ms and up) still does.
  CHECK(ms < 10.0);
#endif
}
