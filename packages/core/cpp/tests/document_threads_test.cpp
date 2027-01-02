/*
 * Blocks, copies of their list and updates may be read on other threads for as long as they are held, while the
 * document goes on. One thread streams and edits a text; others read what it handed out, and read it again later.
 * Under the thread sanitizer a write to a node that was handed out is an error.
 * See scripts/test-core-parser.sh.
 */
#include "BlockDocument.hpp"
#include <atomic>
#include <chrono>
#include <cstdlib>
#include <iostream>
#include <mutex>
#include <thread>

namespace {

using Markdown::BlockDocument;
using Markdown::DocumentBlock;
using Markdown::DocumentUpdate;
using Markdown::MarkdownASTNode;

struct State {
  std::vector<DocumentBlock> blocks;
  DocumentUpdate update;
};

// Something that depends on all of a tree.
size_t sum(const MarkdownASTNode &node) {
  size_t total = static_cast<size_t>(node.type) + node.attributes.size();
  for (const auto &[key, value] : node.attributes)
    total += std::hash<std::string>()(key + value);
  total = total * 31 + std::hash<std::string>()(node.content);
  for (const auto &child : node.children)
    total = total * 31 + sum(*child);
  return total;
}

size_t sum(const State &state) {
  size_t total = state.blocks.size();
  for (const DocumentBlock &block : state.blocks)
    total = total * 31 + sum(*block.node) + block.id + block.version;
  for (const auto &run : state.update.grown.added)
    total += std::hash<std::string>()(run.text);
  if (state.update.grown.paragraph)
    total += sum(*state.update.grown.paragraph);
  return total;
}

} // namespace

int main() {
  std::string text = "# Head\n\nSee [a] and **bold** text.\n\n| a | b |\n|---|---|\n";
  for (int i = 0; i < 12; i++)
    text += "| row " + std::to_string(i) + " | [a] |\n";
  text += "\n";
  for (int i = 0; i < 12; i++)
    text += "- item " + std::to_string(i) + " with `code`\n";
  // Makes the list loose, and so all of its items new ones.
  text += "\n- the last\n\n```js\n";
  for (int i = 0; i < 60; i++)
    text += "const value" + std::to_string(i) + " = 1;\n";
  text += "```\n\n[a]: https://e.com\n\nEnd";

  std::mutex mutex;
  std::shared_ptr<const State> latest;
  std::atomic<bool> isDone{false};
  std::atomic<size_t> reads{0}, failures{0};
  auto read = [&] {
    std::vector<std::pair<std::shared_ptr<const State>, size_t>> held;
    while (!isDone) {
      std::shared_ptr<const State> state;
      {
        std::lock_guard<std::mutex> lock(mutex);
        state = latest;
      }
      if (!state)
        continue;
      if (held.size() == 30)
        held.erase(held.begin());
      held.emplace_back(state, sum(*state));
      const auto &[old, before] = held[reads++ % held.size()];
      if (sum(*old) != before)
        failures++;
    }
    for (const auto &[old, before] : held)
      if (sum(*old) != before)
        failures++;
  };
  std::vector<std::thread> readers;
  for (int i = 0; i < 3; i++)
    readers.emplace_back(read);

  for (int round = 0; round < 6; round++) {
    BlockDocument document{Markdown::DocumentOptions{}};
    auto show = [&](DocumentUpdate update) {
      auto state = std::make_shared<const State>(State{document.blocks(), std::move(update)});
      std::lock_guard<std::mutex> lock(mutex);
      latest = std::move(state);
    };
    for (size_t at = 0; at < text.size(); at += 11) {
      document.append(text.substr(at, 11));
      show(document.update());
    }
    for (size_t at = text.size(); at > 100; at -= 97)
      show(document.replace(at - 50, "edited\n" + text.substr(at - 40), false));
    show(document.finish());
  }
  // On a busy machine the readers may not have had their turn.
  const auto limit = std::chrono::steady_clock::now() + std::chrono::seconds(30);
  while (reads < 100 && std::chrono::steady_clock::now() < limit)
    std::this_thread::sleep_for(std::chrono::milliseconds(1));
  isDone = true;
  for (std::thread &reader : readers)
    reader.join();
  if (reads < 100) {
    std::cerr << "FAIL: only " << reads << " states read within 30 seconds\n";
    return 1;
  }
  if (failures != 0) {
    std::cerr << "FAIL: " << failures << " of " << reads << " states that were handed out changed\n";
    return 1;
  }
  std::cout << "    " << reads << " states read on other threads\n";
  return 0;
}
