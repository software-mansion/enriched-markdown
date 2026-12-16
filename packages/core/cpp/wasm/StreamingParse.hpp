#pragma once

#include "../parser/DocumentStore.hpp"
#include "../parser/StreamingSession.hpp"
#include <memory>
#include <string>

namespace Markdown {

struct StreamingParse {
  std::shared_ptr<const ParsedDocument> document;
  size_t sharedBlocks = 0;
  std::string json;
};

StreamingParse parseStreaming(const std::string &markdown, const StreamingOptions &options,
                              const ParsedDocument *previous = nullptr);

std::string parseStreamingMarkdownToJson(const std::string &markdown, const StreamingOptions &options);

} // namespace Markdown
