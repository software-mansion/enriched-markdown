package com.swmansion.enriched.markdown.renderer

import android.text.SpannableStringBuilder
import com.swmansion.enriched.markdown.parser.MarkdownASTNode
import com.swmansion.enriched.markdown.spans.LinkFontSpan
import com.swmansion.enriched.markdown.spans.LinkSpan
import com.swmansion.enriched.markdown.utils.text.span.SPAN_FLAGS_EXCLUSIVE_EXCLUSIVE

class LinkRenderer(
  private val config: RendererConfig,
) : NodeRenderer {
  override fun render(
    node: MarkdownASTNode,
    builder: SpannableStringBuilder,
    onLinkPress: ((String) -> Unit)?,
    onLinkLongPress: ((String) -> Unit)?,
    factory: RendererFactory,
  ) {
    val url = node.getAttribute("url") ?: return

    factory.renderWithSpan(builder, { factory.renderChildren(node, builder, onLinkPress, onLinkLongPress) }) { start, end, blockStyle ->
      val link = LinkSpan(url, onLinkPress, onLinkLongPress, factory.styleCache, blockStyle, factory.context)
      if (factory.styleCache.linkFontFamily.isNotEmpty()) {
        builder.setSpan(LinkFontSpan(link), start, end, SPAN_FLAGS_EXCLUSIVE_EXCLUSIVE)
      }
      builder.setSpan(link, start, end, SPAN_FLAGS_EXCLUSIVE_EXCLUSIVE)
    }
  }
}
