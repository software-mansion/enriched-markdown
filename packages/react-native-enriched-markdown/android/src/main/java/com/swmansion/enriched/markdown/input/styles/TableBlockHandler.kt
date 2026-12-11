package com.swmansion.enriched.markdown.input.styles

import android.text.Spannable
import android.text.Spanned
import android.text.TextDirectionHeuristics
import android.text.TextPaint
import android.text.style.MetricAffectingSpan
import android.text.style.ReplacementSpan
import com.facebook.react.views.text.TextAttributes
import com.swmansion.enriched.markdown.input.model.BlockRange
import com.swmansion.enriched.markdown.input.model.BlockType
import com.swmansion.enriched.markdown.input.model.InputFormatterStyle
import com.swmansion.enriched.markdown.input.model.TABLE_CELL_SEPARATOR
import com.swmansion.enriched.markdown.input.spans.InputTableLayout
import com.swmansion.enriched.markdown.input.spans.InputTableRowSpan
import com.swmansion.enriched.markdown.input.spans.InputTableTabSpan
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

  override fun spanClasses(): List<Class<*>> = listOf(InputTableRowSpan::class.java, InputTableTabSpan::class.java)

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

      stale.addAll(tableSpans(spannable, tableStart, tableEnd))
      for (placed in tableSpansFor(spannable, rows, style, paint, availableWidth, measuresAgain)) {
        val kept = placed.findIn(spannable)
        if (kept == null) missing.add(placed) else stale.remove(kept)
      }
    }

    for (span in stale) spannable.removeSpan(span)
    for (placed in missing) spannable.setSpan(placed.span, placed.start, placed.end, placed.flags)
  }

  private fun tableSpansFor(
    text: Spannable,
    rows: List<BlockRange>,
    style: InputFormatterStyle,
    paint: TextPaint,
    availableWidth: Int,
    measuresAgain: (BlockRange) -> Boolean,
  ): List<PlacedSpan> {
    val workPaint = TextPaint()
    val cellWidths =
      rows.mapIndexed { rowIndex, row ->
        val isHeader = rowIndex == 0
        val tabs = (row.start until row.end).filter { text[it] == TABLE_CELL_SEPARATOR }
        val measured =
          rowSpanOn(text, row)?.takeIf { !measuresAgain(row) && it.isHeader == isHeader && it.cellWidths.size == tabs.size + 1 }
        measured?.cellWidths ?: FloatArray(tabs.size + 1) { cell ->
          val cellStart = if (cell == 0) row.start else tabs[cell - 1] + 1
          val cellEnd = tabs.getOrElse(cell) { row.end }
          cellWidth(text, cellStart, cellEnd, paint, workPaint, isHeader)
        }
      }

    val widestCells = FloatArray(cellWidths.maxOf { it.size })
    for (row in cellWidths) {
      for ((cell, width) in row.withIndex()) widestCells[cell] = maxOf(widestCells[cell], width)
    }
    val table = InputTableLayout(style, density, widestCells, availableWidth)
    val barWidth = if (table.wraps) table.border else 0
    val priority = spanPriority shl Spanned.SPAN_PRIORITY_SHIFT

    val placed = mutableListOf<PlacedSpan>()
    for ((rowIndex, row) in rows.withIndex()) {
      val isRtl = TextDirectionHeuristics.FIRSTSTRONG_LTR.isRtl(text, row.start, row.length)
      val rowSpan = InputTableRowSpan(table, rowIndex == 0, rowIndex == rows.lastIndex, cellWidths[rowIndex], row.alignments, isRtl)
      val isAnchor = row.length == 0
      val rowEnd = if (isAnchor && row.start < text.length) row.start + 1 else row.end
      val rowFlags = if (isAnchor) Spannable.SPAN_INCLUSIVE_INCLUSIVE else Spannable.SPAN_EXCLUSIVE_EXCLUSIVE
      placed.add(PlacedSpan(rowSpan, row.start, rowEnd, rowFlags or priority))

      var tab = 0
      for (position in row.start until row.end) {
        if (text[position] != TABLE_CELL_SEPARATOR) continue
        val tabSpan = InputTableTabSpan(rowSpan.tabWidth(tab++), barWidth, style.tableBorderColor)
        placed.add(PlacedSpan(tabSpan, position, position + 1, Spannable.SPAN_EXCLUSIVE_EXCLUSIVE or priority))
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
      if (isHeader) InputTableRowSpan.applyHeaderFont(workPaint)
      var replacement: ReplacementSpan? = null
      for (span in text.getSpans(runStart, runEnd, MetricAffectingSpan::class.java)) {
        if (span is InputTableRowSpan || text.getSpanStart(span) >= runEnd || text.getSpanEnd(span) <= runStart) continue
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
  ): List<Any> = spanClasses().flatMap { text.getSpans(start, end, it).asList() }

  private fun rowSpanOn(
    text: Spanned,
    row: BlockRange,
  ): InputTableRowSpan? =
    text.getSpans(row.start, row.end, InputTableRowSpan::class.java).firstOrNull {
      text.getSpanStart(it) == row.start && text.getSpanEnd(it) == row.end
    }

  private fun BlockRange.continuesTableOf(previous: BlockRange): Boolean = type == BlockType.TABLE_ROW && start == previous.end + 1

  private class PlacedSpan(
    val span: Any,
    val start: Int,
    val end: Int,
    val flags: Int,
  ) {
    fun findIn(text: Spanned): Any? =
      text.getSpans(start, end, span.javaClass).firstOrNull { existing ->
        text.getSpanStart(existing) == start &&
          text.getSpanEnd(existing) == end &&
          text.getSpanFlags(existing) == flags &&
          when (span) {
            is InputTableRowSpan -> span.sameAs(existing as InputTableRowSpan)
            is InputTableTabSpan -> span.sameAs(existing as InputTableTabSpan)
            else -> false
          }
      }
  }
}
