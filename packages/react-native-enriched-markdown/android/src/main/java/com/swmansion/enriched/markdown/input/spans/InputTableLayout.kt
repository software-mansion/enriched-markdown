package com.swmansion.enriched.markdown.input.spans

import com.swmansion.enriched.markdown.input.model.InputFormatterStyle
import com.swmansion.enriched.markdown.input.model.TableAlignment
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.roundToInt

class InputTableLayout(
  val style: InputFormatterStyle,
  private val density: Float,
  widestCells: FloatArray,
  availableWidth: Int,
  val isRtl: Boolean,
) {
  val border: Int = (style.tableBorderWidth * density).roundToInt()
  val paddingHorizontal: Int = (style.tableCellPaddingHorizontal * density).roundToInt()
  val paddingVertical: Int = (style.tableCellPaddingVertical * density).roundToInt()

  // A tab moves to the first stop past the text before it, so two cells never touch.
  private val cellGap = maxOf(border + 2 * paddingHorizontal, 1)
  private val columnWidths =
    IntArray(widestCells.size) { maxOf(ceil(widestCells[it]).toInt(), (MIN_COLUMN_WIDTH_DP * density).roundToInt()) }
  private val columnEdges =
    IntArray(columnWidths.size + 1).also { edges ->
      for (column in columnWidths.indices) edges[column + 1] = edges[column] + cellGap + columnWidths[column]
    }

  val columns: Int get() = columnWidths.size
  val width: Int = columnEdges.last() + border
  val wraps: Boolean = availableWidth in 1 until width

  fun columnWidth(column: Int): Int = columnWidths[column]

  fun columnEdge(column: Int): Int = columnEdges[column]

  fun contentStart(column: Int): Int = columnEdges[column] + border + paddingHorizontal

  fun movesText(alignment: TableAlignment): Boolean =
    !wraps && (alignment == TableAlignment.CENTER || alignment == if (isRtl) TableAlignment.LEFT else TableAlignment.RIGHT)

  fun textStart(
    column: Int,
    textWidth: Float,
    alignment: TableAlignment,
  ): Int {
    if (!movesText(alignment)) return contentStart(column)
    val spare = (columnWidths[column] - textWidth).coerceAtLeast(0f)
    return contentStart(column) + floor(if (alignment == TableAlignment.CENTER) spare / 2f else spare).toInt()
  }

  fun columnAt(
    x: Float,
    layoutWidth: Int,
  ): Int? {
    if (wraps) return null
    val offset = if (isRtl) layoutWidth - x else x
    var column = 0
    while (column < columns - 1 && offset >= columnEdges[column + 1]) column++
    return column
  }

  fun sameAs(other: InputTableLayout): Boolean =
    style == other.style && density == other.density && wraps == other.wraps && isRtl == other.isRtl &&
      columnWidths.contentEquals(other.columnWidths)

  private companion object {
    const val MIN_COLUMN_WIDTH_DP = 24f
  }
}
