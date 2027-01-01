@file:OptIn(InternalPluginApi::class)

package com.swmansion.enriched.markdown.segments

import android.content.Context
import android.util.TypedValue
import com.swmansion.enriched.markdown.CodeBlockCopy
import com.swmansion.enriched.markdown.EnrichedMarkdownInternalText
import com.swmansion.enriched.markdown.plugin.InternalPluginApi
import com.swmansion.enriched.markdown.plugin.PluginEventSink
import com.swmansion.enriched.markdown.spans.registerWithSpans
import com.swmansion.enriched.markdown.spoiler.SpoilerOverlay
import com.swmansion.enriched.markdown.styles.StyleConfig
import com.swmansion.enriched.markdown.utils.text.interaction.TaskListHitTestResult
import com.swmansion.enriched.markdown.utils.text.view.SelectionMenuConfig
import com.swmansion.enriched.markdown.utils.text.view.applySelectionColor
import com.swmansion.enriched.markdown.utils.text.view.applySelectionHandleColor

@InternalPluginApi
data class SegmentViewConfig(
  val context: Context,
  val style: StyleConfig,
  val selectable: Boolean,
  val selectionColor: Int?,
  val selectionHandleColor: Int?,
  val selectionMenuConfig: SelectionMenuConfig,
  val enableTaskListItemToggle: Boolean,
  val spoilerOverlay: SpoilerOverlay,
  val onTaskListItemTap: ((view: EnrichedMarkdownInternalText, hit: TaskListHitTestResult) -> Unit)?,
  val onLinkPress: ((String) -> Unit)?,
  val onLinkLongPress: ((String) -> Unit)?,
  val onPluginEvent: PluginEventSink? = null,
  val onCodeBlockCopy: ((CodeBlockCopy) -> Unit)? = null,
)

@InternalPluginApi
object SegmentViewCreators {
  fun createTextView(
    segment: RenderedSegment.Text,
    config: SegmentViewConfig,
  ): EnrichedMarkdownInternalText =
    EnrichedMarkdownInternalText(config.context).apply {
      selectionMenuConfig = config.selectionMenuConfig
      setIsSelectable(config.selectable)
      setTextSize(TypedValue.COMPLEX_UNIT_PX, config.style.paragraphStyle.fontSize)
      setJustificationMode(segment.needsJustify)
      enableTaskListItemToggle = config.enableTaskListItemToggle
      spoilerOverlay = config.spoilerOverlay
      onTaskListItemTapCallback = { hit -> config.onTaskListItemTap?.invoke(this, hit) }
      onLinkPressCallback = config.onLinkPress
      onLinkLongPressCallback = config.onLinkLongPress
      lastElementMarginBottom = segment.lastElementMarginBottom
      applyStyledText(segment.styledText)
      registerWithSpans(segment.styledText)
      config.selectionColor?.let { applySelectionColor(it) }
      config.selectionHandleColor?.let { applySelectionHandleColor(it) }
    }

  fun updateTextView(
    view: EnrichedMarkdownInternalText,
    segment: RenderedSegment.Text,
  ) {
    view.lastElementMarginBottom = segment.lastElementMarginBottom
    view.applyStyledText(segment.styledText)
    view.registerWithSpans(segment.styledText)
  }

  fun createTableView(
    segment: RenderedSegment.Table,
    config: SegmentViewConfig,
  ): TableContainerView =
    TableContainerView(config.context, config.style).apply {
      selectionMenuConfig = config.selectionMenuConfig
      onLinkPress = config.onLinkPress
      onLinkLongPress = config.onLinkLongPress
      applyRenderedTable(segment.table)
    }

  fun updateTableView(
    view: TableContainerView,
    segment: RenderedSegment.Table,
  ) {
    view.applyRenderedTable(segment.table)
  }

  fun createCodeBlockView(
    segment: RenderedSegment.CodeBlock,
    config: SegmentViewConfig,
  ): CodeBlockContainerView =
    CodeBlockContainerView(config.context, config.style).apply {
      selectionMenuConfig = config.selectionMenuConfig
      onCodeBlockCopy = config.onCodeBlockCopy
      applyCodeBlockNode(segment.node, segment.text)
    }

  fun updateCodeBlockView(
    view: CodeBlockContainerView,
    segment: RenderedSegment.CodeBlock,
  ) {
    view.applyCodeBlockNode(segment.node, segment.text)
  }
}
