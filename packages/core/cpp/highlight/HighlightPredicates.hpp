#pragma once

#include <tree_sitter/api.h>

#include <algorithm>
#include <cstddef>
#include <cstdint>
#include <optional>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace Markdown::highlight {

// Matcher for #match? regexes, limited to the ASCII syntax the vendored
// queries use: leading ^, literals, \d, [...], ? * +, $ and (a|b).
class HighlightPattern {
public:
  static std::optional<HighlightPattern> compile(std::string_view source) {
    if (source.empty() || source[0] != '^') {
      return std::nullopt;
    }
    for (char c : source) {
      if (static_cast<unsigned char>(c) >= 0x80) {
        return std::nullopt;
      }
    }
    HighlightPattern pattern;
    for (size_t i = 1; i < source.size();) {
      Atom atom;
      const char c = source[i++];
      if (c == '$') {
        atom.end = true;
      } else if (c == '[' || c == '(') {
        const size_t close = source.find(c == '[' ? ']' : ')', i);
        if (close == std::string_view::npos || !(c == '[' ? parseSet(source.substr(i, close - i), atom)
                                                          : parseAlternatives(source.substr(i, close - i), atom))) {
          return std::nullopt;
        }
        i = close + 1;
      } else if (c == '\\') {
        if (i == source.size() || source[i++] != 'd') {
          return std::nullopt;
        }
        atom.ranges.emplace_back('0', '9');
      } else if (isSpecial(c)) {
        return std::nullopt;
      } else {
        atom.ranges.emplace_back(c, c);
      }

      if (i < source.size() && (source[i] == '?' || source[i] == '*' || source[i] == '+')) {
        if (atom.ranges.empty()) {
          return std::nullopt;
        }
        atom.min = source[i] == '+' ? 1 : 0;
        atom.max = source[i] == '?' ? 1 : SIZE_MAX;
        ++i;
      }
      pattern.atoms_.push_back(std::move(atom));
    }
    return pattern;
  }

  bool matches(std::string_view text) const {
    return matchFrom(0, text, 0);
  }

private:
  struct Atom {
    bool end = false;
    std::vector<std::pair<char, char>> ranges;
    std::vector<std::string> alternatives;
    size_t min = 1;
    size_t max = 1;
  };

  static bool isSpecial(char c) {
    return std::string_view("^$[]()|\\.?*+{}").find(c) != std::string_view::npos;
  }

  static bool parseSet(std::string_view body, Atom &atom) {
    for (size_t j = 0; j < body.size();) {
      if (body[j] == '\\') {
        if (j + 1 == body.size() || body[j + 1] != 'd') {
          return false;
        }
        atom.ranges.emplace_back('0', '9');
        j += 2;
      } else if ((body[j] == '^' && j == 0) || body[j] == '[') {
        return false;
      } else if (j + 2 < body.size() && body[j + 1] == '-') {
        if (body[j + 2] == '\\' || body[j + 2] < body[j]) {
          return false;
        }
        atom.ranges.emplace_back(body[j], body[j + 2]);
        j += 3;
      } else {
        atom.ranges.emplace_back(body[j], body[j]);
        ++j;
      }
    }
    return !atom.ranges.empty();
  }

  static bool parseAlternatives(std::string_view body, Atom &atom) {
    for (size_t start = 0;;) {
      const size_t bar = std::min(body.find('|', start), body.size());
      std::string_view alternative = body.substr(start, bar - start);
      if (std::any_of(alternative.begin(), alternative.end(), isSpecial)) {
        return false;
      }
      atom.alternatives.emplace_back(alternative);
      if (bar == body.size()) {
        return true;
      }
      start = bar + 1;
    }
  }

  bool matchFrom(size_t index, std::string_view text, size_t pos) const {
    if (index == atoms_.size()) {
      return true;
    }
    const Atom &atom = atoms_[index];
    if (atom.end) {
      return pos == text.size() && matchFrom(index + 1, text, pos);
    }
    if (!atom.alternatives.empty()) {
      for (const std::string &alternative : atom.alternatives) {
        if (text.substr(pos, alternative.size()) == alternative &&
            matchFrom(index + 1, text, pos + alternative.size())) {
          return true;
        }
      }
      return false;
    }
    auto inRanges = [&](char c) {
      return std::any_of(atom.ranges.begin(), atom.ranges.end(),
                         [c](const auto &range) { return range.first <= c && c <= range.second; });
    };
    size_t count = 0;
    while (count < atom.max && pos + count < text.size() && inRanges(text[pos + count])) {
      ++count;
    }
    for (size_t taken = count + 1; taken-- > atom.min;) {
      if (matchFrom(index + 1, text, pos + taken)) {
        return true;
      }
    }
    return false;
  }

  std::vector<Atom> atoms_;
};

// #match?, #eq? (stored as a one-value #any-of?) or #any-of?. Every node of
// the capture must pass.
struct TextPredicate {
  uint32_t captureId = 0;
  std::vector<std::string> values;
  std::optional<HighlightPattern> pattern;
};

struct PatternPredicates {
  std::vector<TextPredicate> text;
  // #is-not? local: tree-sitter-highlight skips the pattern for local variables.
  bool notLocal = false;
  // #set! local.scope-inherits on a @local.scope pattern.
  bool scopeInherits = true;
};

// False for a malformed or unsupported predicate. #is? and directives other
// than #set! local.scope-inherits are ignored, like in tree-sitter-highlight.
inline bool parsePredicates(const TSQuery *query, uint32_t pattern, PatternPredicates &out) {
  uint32_t stepCount = 0;
  const TSQueryPredicateStep *steps = ts_query_predicates_for_pattern(query, pattern, &stepCount);
  auto stringValue = [&](const TSQueryPredicateStep &step) {
    uint32_t length = 0;
    const char *value = ts_query_string_value_for_id(query, step.value_id, &length);
    return std::string(value, length);
  };

  for (uint32_t begin = 0; begin < stepCount;) {
    uint32_t end = begin;
    while (end < stepCount && steps[end].type != TSQueryPredicateStepTypeDone) {
      ++end;
    }
    const TSQueryPredicateStep *args = steps + begin + 1;
    const uint32_t argCount = end - begin - 1;
    const std::string op = steps[begin].type == TSQueryPredicateStepTypeString ? stringValue(steps[begin]) : "";
    begin = end + 1;

    if (op == "is?" || op == "is-not?" || (!op.empty() && op.back() == '!')) {
      std::vector<std::string> strings;
      for (uint32_t i = 0; i < argCount; ++i) {
        if (args[i].type == TSQueryPredicateStepTypeString) {
          strings.push_back(stringValue(args[i]));
        }
      }
      if (op == "is-not?" && !strings.empty() && strings[0] == "local") {
        out.notLocal = true;
      } else if (op == "set!" && !strings.empty() && strings[0] == "local.scope-inherits") {
        out.scopeInherits = strings.size() < 2 || strings[1] == "true";
      }
      continue;
    }
    if (op != "eq?" && op != "match?" && op != "any-of?") {
      return false;
    }
    if (argCount < 1 || args[0].type != TSQueryPredicateStepTypeCapture || (op != "any-of?" && argCount != 2)) {
      return false;
    }
    TextPredicate p;
    p.captureId = args[0].value_id;
    for (uint32_t i = 1; i < argCount; ++i) {
      if (args[i].type == TSQueryPredicateStepTypeCapture) {
        return false;
      }
      p.values.push_back(stringValue(args[i]));
    }
    if (op == "match?") {
      p.pattern = HighlightPattern::compile(p.values[0]);
      if (!p.pattern) {
        return false;
      }
    }
    out.text.push_back(std::move(p));
  }
  return true;
}

inline std::vector<PatternPredicates> parseQueryPredicates(TSQuery *query) {
  std::vector<PatternPredicates> predicates(ts_query_pattern_count(query));
  for (uint32_t pattern = 0; pattern < predicates.size(); ++pattern) {
    if (!parsePredicates(query, pattern, predicates[pattern])) {
      predicates[pattern] = {};
      ts_query_disable_pattern(query, pattern);
    }
  }
  return predicates;
}

inline bool satisfiesPredicates(const std::vector<TextPredicate> &predicates, const TSQueryMatch &match,
                                std::string_view code) {
  for (const TextPredicate &p : predicates) {
    for (uint16_t i = 0; i < match.capture_count; ++i) {
      const TSQueryCapture &capture = match.captures[i];
      if (capture.index != p.captureId) {
        continue;
      }
      const uint32_t start = ts_node_start_byte(capture.node);
      const std::string_view text = code.substr(start, ts_node_end_byte(capture.node) - start);
      const bool passes =
          p.pattern ? p.pattern->matches(text) : std::find(p.values.begin(), p.values.end(), text) != p.values.end();
      if (!passes) {
        return false;
      }
    }
  }
  return true;
}

} // namespace Markdown::highlight
