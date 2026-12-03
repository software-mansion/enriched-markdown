package com.swmansion.enriched.markdown.input.styles

import android.text.style.CharacterStyle
import com.swmansion.enriched.markdown.input.model.FormattingRange
import com.swmansion.enriched.markdown.input.model.InputFormatterStyle
import com.swmansion.enriched.markdown.input.model.StyleType
import com.swmansion.enriched.markdown.input.spans.InputImageLoader
import com.swmansion.enriched.markdown.input.spans.InputImageSpan

class ImageStyleHandler(
  private val density: Float,
  private val imageLoader: InputImageLoader?,
) : StyleHandler {
  override val styleType = StyleType.IMAGE
  override val mergingConfig = StyleMergingConfig()

  override fun createSpans(
    range: FormattingRange,
    style: InputFormatterStyle,
  ): List<CharacterStyle> {
    val url = range.url.orEmpty()
    val sizePx = (style.inlineImageSize * density).toInt().coerceAtLeast(1)
    return listOf(InputImageSpan(url, sizePx, density, imageLoader?.image(url, sizePx)))
  }

  override fun spanClasses(): List<Class<out CharacterStyle>> = listOf(InputImageSpan::class.java)
}
