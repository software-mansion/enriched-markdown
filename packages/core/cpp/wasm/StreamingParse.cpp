#include "StreamingParse.hpp"
#include "ASTSerializer.hpp"

namespace Markdown {

std::string parseStreamingMarkdownToJson(const std::string &markdown, const StreamingOptions &options) {
  const StreamingSnapshot snapshot = streamingSnapshot(markdown, options);
  MD4CParser parser;
  const auto root = parser.parse(snapshot.markdown, options.flags, options.blocks.tables);
  std::string json = "{\"endsInsideOpenCodeFence\":";
  json += snapshot.endsInsideOpenCodeFence ? "true" : "false";
  json += ",\"showsOnlyFinishedBlocks\":";
  json += snapshot.showsOnlyFinishedBlocks ? "true" : "false";
  json += ",\"ast\":";
  json += ASTSerializer::serialize(*root);
  json += '}';
  return json;
}

} // namespace Markdown
