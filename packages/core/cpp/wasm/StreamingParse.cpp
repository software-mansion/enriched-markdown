#include "StreamingParse.hpp"
#include "ASTSerializer.hpp"

namespace Markdown {

StreamingParse parseStreaming(const std::string &markdown, const StreamingOptions &options,
                              const ParsedDocument *previous) {
  DocumentStore &store = DocumentStore::shared();
  const StreamingSnapshot snapshot = store.snapshot(markdown, options);
  StreamingParse result;
  result.document = store.parse(snapshot.markdown, options.flags, options.blocks.tables);
  result.sharedBlocks = previous ? sharedLeadingBlocks(*result.document, *previous) : 0;
  std::string &json = result.json;
  json = "{\"endsInsideOpenCodeFence\":";
  json += snapshot.endsInsideOpenCodeFence ? "true" : "false";
  json += ",\"showsOnlyFinishedBlocks\":";
  json += snapshot.showsOnlyFinishedBlocks ? "true" : "false";
  json += ",\"ast\":{\"type\":\"Document\"";
  const MarkdownASTNode *root = result.document->ast.get();
  if (root && result.sharedBlocks < root->children.size()) {
    json += ",\"children\":[";
    for (size_t i = result.sharedBlocks; i < root->children.size(); i++) {
      if (i > result.sharedBlocks)
        json += ',';
      json += ASTSerializer::serialize(*root->children[i]);
    }
    json += ']';
  }
  json += "}}";
  return result;
}

std::string parseStreamingMarkdownToJson(const std::string &markdown, const StreamingOptions &options) {
  return parseStreaming(markdown, options).json;
}

} // namespace Markdown
