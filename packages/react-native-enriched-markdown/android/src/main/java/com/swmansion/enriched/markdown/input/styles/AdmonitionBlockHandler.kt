package com.swmansion.enriched.markdown.input.styles

import com.facebook.react.views.text.TextAttributes
import com.swmansion.enriched.markdown.input.model.AdmonitionKind
import com.swmansion.enriched.markdown.input.model.BlockRange
import com.swmansion.enriched.markdown.input.model.BlockType
import com.swmansion.enriched.markdown.input.model.InputFormatterStyle
import com.swmansion.enriched.markdown.input.spans.InputAdmonitionSpan
import kotlin.math.roundToInt

class AdmonitionBlockHandler(
  private val density: Float,
) : BlockHandler {
  override val blockType: BlockType = BlockType.ADMONITION

  override val continuesOnNewline: Boolean = true

  override val spanPriority: Int = 1

  override fun createSpans(
    blockRange: BlockRange,
    style: InputFormatterStyle,
    bodyTextAttributes: TextAttributes,
  ): List<Any> = createSpans(blockRange, style, bodyTextAttributes, startsRun = true, endsRun = true)

  override fun createSpans(
    blockRange: BlockRange,
    style: InputFormatterStyle,
    bodyTextAttributes: TextAttributes,
    startsRun: Boolean,
    endsRun: Boolean,
  ): List<Any> {
    val kind = AdmonitionKind.fromLevel(blockRange.level)
    return listOf(
      InputAdmonitionSpan(
        kind,
        style.admonitionStyle(kind),
        (style.blockquoteBorderWidth * density).roundToInt(),
        (style.blockquoteGapWidth * density).roundToInt(),
        style.blockquoteColor,
        style.admonitionTitle(kind),
        bodyTextAttributes.effectiveFontSize.toFloat(),
        startsRun,
      ),
    )
  }

  override fun spanClasses(): List<Class<*>> = listOf(InputAdmonitionSpan::class.java)
}
