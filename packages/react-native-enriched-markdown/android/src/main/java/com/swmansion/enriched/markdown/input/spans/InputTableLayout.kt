package com.swmansion.enriched.markdown.input.spans

import com.swmansion.enriched.markdown.input.model.InputFormatterStyle
import kotlin.math.ceil
import kotlin.math.roundToInt

class InputTableLayout(
  val style: InputFormatterStyle,
  private val density: Float,
  widestCells: FloatArray,
  availableWidth: Int,
) {
  val border: Int = (style.tableBorderWidth * density).roundToInt()
  val paddingHorizontal: Int = (style.tableCellPaddingHorizontal * density).roundToInt()
  val paddingVertical: Int = (style.tableCellPaddingVertical * density).roundToInt()

  private val columnWidths =
    IntArray(widestCells.size) { maxOf(ceil(widestCells[it]).toInt(), (MIN_COLUMN_WIDTH_DP * density).roundToInt()) }
  private val columnEdges =
    IntArray(columnWidths.size + 1).also { edges ->
      for (column in columnWidths.indices) {
        edges[column + 1] = edges[column] + border + 2 * paddingHorizontal + columnWidths[column]
      }
    }

  val columns: Int get() = columnWidths.size
  val width: Int = columnEdges.last() + border
  val wraps: Boolean = availableWidth in 1 until width

  fun columnWidth(column: Int): Int = columnWidths[column]

  fun columnEdge(column: Int): Int = columnEdges[column]

  fun contentStart(column: Int): Int = columnEdges[column] + border + paddingHorizontal

  fun columnAt(offset: Float): Int {
    var column = 0
    while (column < columns - 1 && offset >= columnEdges[column + 1]) column++
    return column
  }

  fun sameAs(other: InputTableLayout): Boolean =
    style == other.style && density == other.density && wraps == other.wraps && columnWidths.contentEquals(other.columnWidths)

  private companion object {
    const val MIN_COLUMN_WIDTH_DP = 24f
  }
}
