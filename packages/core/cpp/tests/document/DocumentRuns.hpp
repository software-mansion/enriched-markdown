#pragma once

#include "DocumentChecks.hpp"
#include "RandomDocuments.hpp"

namespace documents {

struct Totals {
  size_t documents = 0, steps = 0, final = 0, grown = 0, finalItems = 0, sameItems = 0, moved = 0;

  void add(const CheckedDocument &checked, size_t stepCount) {
    documents++;
    steps += stepCount;
    final += checked.finalSum;
    grown += checked.grownCount;
    finalItems += checked.finalItemsCount;
    sameItems += checked.sameItemsCount;
    moved += checked.movedCount;
  }
  std::string describe() const {
    return std::to_string(documents) + " documents, " + std::to_string(steps) + " steps, " + std::to_string(final) +
           " final blocks compared, grown " + std::to_string(grown) + ", final items " + std::to_string(finalItems) +
           ", same items " + std::to_string(sameItems) + ", moved " + std::to_string(moved);
  }
};

inline std::string describe(const DocumentOptions &options) {
  auto hidden = [](Markdown::StreamingBlockMode mode) { return mode == Markdown::StreamingBlockMode::Hidden; };
  const auto &flags = options.flags;
  std::string out;
  for (auto [name, on] :
       std::initializer_list<std::pair<const char *, bool>>{{"hidden tables", hidden(options.blocks.tableMode)},
                                                            {"hidden code", hidden(options.blocks.codeBlockMode)},
                                                            {"hidden media", hidden(options.blocks.mediaMode)},
                                                            {"no tables", !options.blocks.tables},
                                                            {"underline", flags.underline},
                                                            {"latexMath", flags.latexMath},
                                                            {"superscript", flags.superscript},
                                                            {"subscript", flags.subscript},
                                                            {"strikethrough", flags.strikethrough},
                                                            {"highlight", flags.highlight},
                                                            {"permissiveAutolinks", flags.permissiveAutolinks},
                                                            {"hardSoftBreaks", flags.hardSoftBreaks},
                                                            {"preserveBlankLines", flags.preserveBlankLines},
                                                            {"admonitions", flags.admonitions}})
    if (on)
      out += std::string(out.empty() ? "" : ", ") + name;
  return out;
}

// A made-up document, or one of `files` in part with something made up around it.
inline std::string documentFor(RandomDocuments &random, const std::vector<std::string> &files) {
  std::string text = random.text();
  if (files.empty() || random.below(3) != 0)
    return text;
  const std::string &file = files[random.below(files.size())];
  size_t start = file.size() > 1500 ? random.below(file.size() - 1000) : 0;
  return (random.below(2) == 0 ? text : "") + file.substr(start, 300 + random.below(1500));
}

// Streams a document in random pieces, checks every step, and the end. Returns what is wrong, or nothing.
inline std::string runStream(const MakeParser &make, unsigned seed, const std::vector<std::string> &files,
                             Totals &totals, const Spoil &spoil = nullptr) {
  RandomDocuments random(seed);
  std::string text = documentFor(random, files);
  DocumentOptions options = random.options();
  CheckedDocument checked(make, options, spoil);
  size_t steps = 0;
  std::string wrong;
  for (const std::string &piece : random.pieces(text)) {
    steps++;
    wrong = checked.append(piece);
    if (wrong.empty() && random.below(40) == 0)
      wrong = checked.finish(); // and then goes on
    if (!wrong.empty())
      break;
  }
  if (wrong.empty())
    wrong = checked.finish();
  if (wrong.empty())
    wrong = checked.checkHeld();
  totals.add(checked, steps + 1);
  if (wrong.empty())
    return wrong;
  return wrong + "\n--- options: " + describe(options) + "\n--- text so far\n" + checked.document().text() + "\n---";
}

struct Edit {
  std::string added;
  size_t keepBytes = std::string::npos; // npos: appended
  bool ended = false;

  std::string apply(CheckedDocument &checked) const {
    return keepBytes == std::string::npos ? checked.append(added) : checked.replace(keepBytes, added, ended);
  }
  std::string describe() const {
    std::string what = keepBytes == std::string::npos ? "append" : "after " + std::to_string(keepBytes) + " bytes";
    return what + " [" + added + "]" + (ended ? " ended" : "") + "\n";
  }
};

// Streams a document that is edited in between: letters changed, text taken back, put in and appended.
inline std::string runEdits(const MakeParser &make, unsigned seed, const std::vector<std::string> &files,
                            Totals &totals, const Spoil &spoil = nullptr, std::vector<Edit> *made = nullptr) {
  RandomDocuments random(seed ^ 0x5eed);
  std::string text = documentFor(random, files);
  DocumentOptions options = random.options();
  CheckedDocument checked(make, options, spoil);
  size_t given = 0;
  std::string wrong;
  std::vector<Edit> edits;
  auto next = [&](size_t most) {
    std::string piece = text.substr(std::min(given, text.size()), 1 + random.below(most));
    given += piece.size();
    return piece;
  };
  while (edits.size() < 30 && wrong.empty()) {
    const std::string &now = checked.document().text();
    Edit edit;
    size_t what = random.below(8);
    if (what < 3) {
      edit.added = next(200);
    } else {
      size_t back = random.below(random.below(3) != 0 ? 60 : 1500);
      edit.keepBytes = now.size() - std::min(now.size(), back);
      edit.ended = random.below(5) == 0;
      std::string rest = now.substr(edit.keepBytes);
      if (what < 5 && !rest.empty())
        rest[0] = " a*`#-|\n[]:1"[random.below(12)];
      else if (what == 5)
        rest.clear();
      else if (what == 6)
        rest = random.pick({"\n\nin between\n\n", " x ", "\n- item\n", "\n\n| a |\n|---|\n", "```\n", "\n\n"}) + rest;
      else if (random.below(2) == 0)
        rest = next(100);
      else
        rest = next(100) + rest;
      edit.added = std::move(rest);
      // Many blocks in front, and the end another one.
      if (random.below(150) == 0) {
        edit = {"", 0, false};
        for (size_t i = random.below(100); i > 0; i--)
          edit.added += "new " + std::to_string(i) + "\n\n";
        edit.added += now.substr(0, now.size() - std::min(now.size(), back)) + "another end";
      }
    }
    wrong = edit.apply(checked);
    edits.push_back(std::move(edit));
  }
  if (wrong.empty())
    wrong = checked.finish();
  if (wrong.empty())
    wrong = checked.checkHeld();
  totals.add(checked, edits.size() + 1);
  if (wrong.empty())
    return wrong;
  std::string log;
  for (const Edit &edit : edits)
    log += edit.describe();
  if (made != nullptr)
    *made = std::move(edits);
  return wrong + "\n--- options: " + describe(options) + "\n" + log + "---";
}

} // namespace documents
