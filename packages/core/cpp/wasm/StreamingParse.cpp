#include "StreamingParse.hpp"
#include "ASTSerializer.hpp"

namespace Markdown {

namespace {

std::string toJson(const StreamingSnapshot &snapshot, const MarkdownASTNode *root, size_t firstBlock) {
  std::string json = "{\"endsInsideOpenCodeFence\":";
  json += snapshot.endsInsideOpenCodeFence ? "true" : "false";
  json += ",\"showsOnlyFinishedBlocks\":";
  json += snapshot.showsOnlyFinishedBlocks ? "true" : "false";
  json += ",\"ast\":{\"type\":\"Document\"";
  if (root && firstBlock < root->children.size()) {
    json += ",\"children\":[";
    for (size_t i = firstBlock; i < root->children.size(); i++) {
      if (i > firstBlock)
        json += ',';
      json += ASTSerializer::serialize(*root->children[i]);
    }
    json += ']';
  }
  json += "}}";
  return json;
}

} // namespace

StreamingParse parseStreaming(const std::string &markdown, const StreamingOptions &options,
                              const ParsedDocument *previous) {
  DocumentStore &store = DocumentStore::shared();
  const StreamingSnapshot snapshot = store.snapshot(markdown, options);
  StreamingParse result;
  result.document = store.parse(snapshot.markdown, options.flags, options.blocks.tables);
  result.sharedBlocks = previous ? sharedLeadingBlocks(*result.document, *previous) : 0;
  result.json = toJson(snapshot, result.document->ast.get(), result.sharedBlocks);
  return result;
}

std::string parseStreamingMarkdownToJson(const std::string &markdown, const StreamingOptions &options) {
  const StreamingSnapshot snapshot = streamingSnapshot(markdown, options);
  return toJson(snapshot, MD4CParser().parse(snapshot.markdown, options.flags, options.blocks.tables).get(), 0);
}

} // namespace Markdown
