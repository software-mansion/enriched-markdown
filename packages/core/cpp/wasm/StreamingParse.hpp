#pragma once

#include "../parser/StreamingSession.hpp"
#include <string>

namespace Markdown {

std::string parseStreamingMarkdownToJson(const std::string &markdown, const StreamingOptions &options);

} // namespace Markdown
