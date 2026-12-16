package com.swmansion.enriched.markdown.input.styles

import android.text.Spannable
import android.text.Spanned
import android.text.TextDirectionHeuristics
import android.text.TextPaint
import android.text.style.MetricAffectingSpan
import android.text.style.ReplacementSpan
import com.facebook.react.views.text.TextAttributes
import com.swmansion.enriched.markdown.input.editing.InputEditable
import com.swmansion.enriched.markdown.input.formatting.MarkdownSpan
import com.swmansion.enriched.markdown.input.model.BlockRange
import com.swmansion.enriched.markdown.input.model.BlockType
import com.swmansion.enriched.markdown.input.model.InputFormatterStyle
import com.swmansion.enriched.markdown.input.model.TABLE_CELL_SEPARATOR
import com.swmansion.enriched.markdown.input.model.TableAlignment
import com.swmansion.enriched.markdown.input.model.cellRanges
import com.swmansion.enriched.markdown.input.spans.InputTableHeaderSpan
import com.swmansion.enriched.markdown.input.spans.InputTableLayout
import com.swmansion.enriched.markdown.input.spans.InputTableRowSpan
import com.swmansion.enriched.markdown.input.spans.InputTableSpan
import com.swmansion.enriched.markdown.input.spans.InputTableTabSpan
import com.swmansion.enriched.markdown.input.spans.InputTableTabStopSpan
import java.util.Collections
import java.util.IdentityHashMap

class TableBlockHandler(
  private val density: Float,
) : BlockHandler {
  override val blockType: BlockType = BlockType.TABLE_ROW

  override val spanPriority: Int = 1

  override fun createSpans(
    blockRange: BlockRange,
    style: InputFormatterStyle,
    bodyTextAttributes: TextAttributes,
  ): List<Any> = emptyList()

  override fun spanClasses(): List<Class<*>> =
    listOf(
      InputTableSpan::class.java,
      InputTableRowSpan::class.java,
      InputTableHeaderSpan::class.java,
      InputTableTabStopSpan::class.java,
      InputTableTabSpan::class.java,
    )

  fun stampTables(
    spannable: Spannable,
    blockRanges: List<BlockRange>,
    scopeStart: Int,
    scopeEnd: Int,
    style: InputFormatterStyle,
    paint: TextPaint,
    availableWidth: Int,
    measuresAgain: (BlockRange) -> Boolean,
  ) {
    val stale: MutableSet<Any> = Collections.newSetFromMap(IdentityHashMap())
    val missing = mutableListOf<PlacedSpan>()
    val edited = mutableListOf<BlockRange>()
    stale.addAll(tableSpans(spannable, scopeStart, scopeEnd))

    var index = 0
    while (index < blockRanges.size) {
      val first = index++
      if (blockRanges[first].type != BlockType.TABLE_ROW) continue
      while (index < blockRanges.size && blockRanges[index].continuesTableOf(blockRanges[index - 1])) index++
      val rows = blockRanges.subList(first, index)
      val tableStart = rows.first().start
      val tableEnd = rows.last().end
      if (tableEnd < scopeStart || tableStart > scopeEnd || tableStart < 0 || tableEnd > spannable.length) continue

      edited.addAll(rows.filter(measuresAgain))
      val current = tableSpans(spannable, tableStart, tableEnd)
      stale.addAll(current)
      val currentByStart = current.groupBy { spannable.getSpanStart(it) }
      val measured = { row: BlockRange ->
        currentByStart[row.start]?.firstNotNullOfOrNull { it as? InputTableRowSpan }?.takeIf {
          !measuresAgain(row) && spannable.getSpanEnd(it) == row.end
        }
      }
      for (placed in tableSpansFor(spannable, rows, style, paint, availableWidth, measured)) {
        val kept = currentByStart[placed.start]?.firstOrNull { it in stale && placed.isOn(spannable, it) }
        if (kept == null) missing.add(placed) else stale.remove(kept)
      }
    }
    val before = stale.map { PlacedSpan(it, spannable.getSpanStart(it), spannable.getSpanEnd(it)) }
    for (span in stale) spannable.removeSpan(span)
    for (placed in missing) spannable.setSpan(placed.span, placed.start, placed.end, placed.flags)
    layOutAgain(spannable, before, missing, edited)
  }

  private fun tableSpansFor(
    text: Spannable,
    rows: List<BlockRange>,
    style: InputFormatterStyle,
    paint: TextPaint,
    availableWidth: Int,
    measured: (BlockRange) -> InputTableRowSpan?,
  ): List<PlacedSpan> {
    val workPaint = TextPaint()
    val cellWidths =
      rows.mapIndexed { rowIndex, row ->
        val isHeader = rowIndex == 0
        measured(row)?.takeIf { it.isHeader == isHeader }?.cellWidths
          ?: cellRanges(text, row.start, row.end).map { cellWidth(text, it.start, it.end, paint, workPaint, isHeader) }.toFloatArray()
      }

    val widestCells = FloatArray(cellWidths.maxOf { it.size })
    for (row in cellWidths) {
      for ((cell, width) in row.withIndex()) widestCells[cell] = maxOf(widestCells[cell], width)
    }
    val tableStart = rows.first().start
    val tableEnd = rows.last().end
    val isRtl = TextDirectionHeuristics.FIRSTSTRONG_LTR.isRtl(text, tableStart, tableEnd - tableStart)
    val table = InputTableLayout(style, density, widestCells, availableWidth, isRtl)
    val alignments = List(table.columns) { TableAlignment.fromCode(rows.first().alignments.getOrNull(it)) }
    val sharesStop = alignments.map { !table.movesText(it) && !table.movesText(alignments[0]) }

    val placed = mutableListOf<PlacedSpan>()

    fun place(
      span: Any,
      start: Int,
      end: Int,
    ) {
      val isAnchor = start == end
      val spanEnd = if (isAnchor && start < text.length) start + 1 else end
      val flags = if (isAnchor) Spannable.SPAN_INCLUSIVE_INCLUSIVE else Spannable.SPAN_EXCLUSIVE_EXCLUSIVE
      placed.add(PlacedSpan(span, start, spanEnd, flags or (spanPriority shl Spanned.SPAN_PRIORITY_SHIFT)))
    }

    place(InputTableSpan(table), tableStart, tableEnd)
    place(InputTableHeaderSpan(style.tableHeaderTextColor), tableStart, rows.first().end)
    if (!table.wraps) {
      for (column in 1 until table.columns) {
        if (sharesStop[column]) place(InputTableTabStopSpan(table.contentStart(column) - table.contentStart(0)), tableStart, tableEnd)
      }
    }
    for ((rowIndex, row) in rows.withIndex()) {
      val widths = cellWidths[rowIndex]
      val leadingMargin = table.textStart(0, widths[0], alignments[0])
      val paddingBelow = table.paddingVertical + if (rowIndex == rows.lastIndex) table.border else 0
      val rowSpan = InputTableRowSpan(leadingMargin, table.border + table.paddingVertical, paddingBelow, rowIndex == 0, widths)
      place(rowSpan, row.start, row.end)
      if (table.wraps) {
        for (position in row.start until row.end) {
          if (text[position] != TABLE_CELL_SEPARATOR) continue
          place(InputTableTabSpan(table.border + 2 * table.paddingHorizontal, table.border, style.tableBorderColor), position, position + 1)
        }
      } else {
        for (column in 1 until widths.size) {
          if (sharesStop[column]) continue
          place(InputTableTabStopSpan(table.textStart(column, widths[column], alignments[column]) - leadingMargin), row.start, row.end)
        }
      }
    }
    return placed
  }

  private fun cellWidth(
    text: Spanned,
    start: Int,
    end: Int,
    paint: TextPaint,
    workPaint: TextPaint,
    isHeader: Boolean,
  ): Float {
    var width = 0f
    var runStart = start
    while (runStart < end) {
      val runEnd = text.nextSpanTransition(runStart, end, MetricAffectingSpan::class.java)
      workPaint.set(paint)
      if (isHeader) InputTableHeaderSpan.applyFont(workPaint)
      var replacement: ReplacementSpan? = null
      for (span in text.getSpans(runStart, runEnd, MetricAffectingSpan::class.java)) {
        if (span is InputTableHeaderSpan || text.getSpanStart(span) >= runEnd || text.getSpanEnd(span) <= runStart) continue
        if (span is ReplacementSpan) replacement = span else span.updateMeasureState(workPaint)
      }
      width += replacement?.getSize(workPaint, text, runStart, runEnd, null)?.toFloat() ?: workPaint.measureText(text, runStart, runEnd)
      runStart = runEnd
    }
    return width
  }

  private fun tableSpans(
    text: Spanned,
    start: Int,
    end: Int,
  ): List<Any> = text.getSpans(start, end, MarkdownSpan::class.java).filter { span -> spanClasses().any { it.isInstance(span) } }

  // DynamicLayout lays a line out again for an UpdateLayout span only, which the spans of a row are not.
  private fun layOutAgain(
    text: Spannable,
    before: List<PlacedSpan>,
    after: List<PlacedSpan>,
    edited: List<BlockRange>,
  ) {
    val keysBefore = before.mapTo(HashSet()) { it.layoutKey }
    val keysAfter = after.mapTo(HashSet()) { it.layoutKey }
    val changed = before.filter { it.layoutKey !in keysAfter } + after.filter { it.layoutKey !in keysBefore }
    if (changed.isEmpty() && edited.isEmpty()) return
    val start = (changed.map { it.start } + edited.map { it.start }).min()
    val end = (changed.map { it.end } + edited.map { it.end }).max()
    (text as? InputEditable)?.layOutAgain(start, end)
  }

  private fun BlockRange.continuesTableOf(previous: BlockRange): Boolean = type == BlockType.TABLE_ROW && start == previous.end + 1

  private class PlacedSpan(
    val span: Any,
    val start: Int,
    val end: Int,
    val flags: Int = 0,
  ) {
    val layoutKey: List<Any?> =
      when (span) {
        is InputTableSpan -> listOf(start, span.table.isRtl)
        is InputTableRowSpan -> listOf(start, span.leadingMargin, span.paddingAbove, span.paddingBelow)
        is InputTableTabStopSpan -> listOf(start, span.tabStop, null)
        else -> emptyList()
      }

    fun isOn(
      text: Spanned,
      existing: Any,
    ): Boolean =
      text.getSpanEnd(existing) == end &&
        text.getSpanFlags(existing) == flags &&
        when (span) {
          is InputTableSpan -> existing is InputTableSpan && existing.table.sameAs(span.table)
          is InputTableRowSpan -> existing is InputTableRowSpan && existing.sameAs(span)
          is InputTableHeaderSpan -> existing is InputTableHeaderSpan && existing.textColor == span.textColor
          is InputTableTabStopSpan -> existing is InputTableTabStopSpan && existing.tabStop == span.tabStop
          is InputTableTabSpan -> existing is InputTableTabSpan && existing.sameAs(span)
          else -> false
        }
  }
}
