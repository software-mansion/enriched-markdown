package com.swmansion.enriched.markdown.input.styles

import com.facebook.react.views.text.TextAttributes
import com.swmansion.enriched.markdown.input.model.BlockRange
import com.swmansion.enriched.markdown.input.model.BlockType
import com.swmansion.enriched.markdown.input.model.InputFormatterStyle
import com.swmansion.enriched.markdown.input.spans.InputListItemSpacingSpan
import com.swmansion.enriched.markdown.input.spans.InputTaskListMarkerSpan

class TaskListBlockHandler(
  private val density: Float,
) : BlockHandler {
  override val blockType: BlockType = BlockType.TASK_LIST_ITEM

  override val continuesOnNewline: Boolean = true

  override val spanPriority: Int = 1

  override fun createSpans(
    blockRange: BlockRange,
    style: InputFormatterStyle,
    bodyTextAttributes: TextAttributes,
  ): List<Any> {
    val textSizePx = bodyTextAttributes.effectiveFontSize.toFloat()
    return listItemSpans(InputTaskListMarkerSpan(blockRange.level, blockRange.checked, style, density, textSizePx), style, density)
  }

  override fun spanClasses(): List<Class<*>> = listOf(InputTaskListMarkerSpan::class.java, InputListItemSpacingSpan::class.java)
}
