package com.swmansion.enriched.markdown.input.spans

import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Typeface
import android.text.Layout
import android.text.Spanned
import android.text.TextPaint
import android.text.style.LeadingMarginSpan
import android.text.style.LineBackgroundSpan
import android.text.style.LineHeightSpan
import android.text.style.MetricAffectingSpan
import com.swmansion.enriched.markdown.input.formatting.MarkdownSpan
import com.swmansion.enriched.markdown.input.model.TableAlignment
import kotlin.math.floor

class InputTableRowSpan(
  val table: InputTableLayout,
  val isHeader: Boolean,
  val isLastRow: Boolean,
  val cellWidths: FloatArray,
  private val alignments: String,
  val isRtl: Boolean,
) : MetricAffectingSpan(),
  LeadingMarginSpan,
  LineHeightSpan,
  LineBackgroundSpan,
  MarkdownSpan {
  private val leadingMargin: Int
  private val tabWidths = IntArray(maxOf(cellWidths.size - 1, 0))

  init {
    if (table.wraps) {
      leadingMargin = table.border + table.paddingHorizontal
      tabWidths.fill(table.border + 2 * table.paddingHorizontal)
    } else {
      leadingMargin = table.contentStart(0) + floor(alignmentOffset(0)).toInt()
      var x = leadingMargin.toFloat()
      for (cell in tabWidths.indices) {
        x += cellWidths[cell]
        val nextCellStart = table.contentStart(cell + 1) + alignmentOffset(cell + 1)
        tabWidths[cell] = floor(nextCellStart - x).toInt().coerceAtLeast(0)
        x += tabWidths[cell]
      }
    }
  }

  fun tabWidth(index: Int): Int = tabWidths[index]

  fun columnAt(
    x: Float,
    layoutWidth: Int,
  ): Int? = if (table.wraps) null else table.columnAt(if (isRtl) layoutWidth - x else x)

  fun sameAs(other: InputTableRowSpan): Boolean =
    table.sameAs(other.table) &&
      isHeader == other.isHeader &&
      isLastRow == other.isLastRow &&
      isRtl == other.isRtl &&
      alignments == other.alignments &&
      cellWidths.contentEquals(other.cellWidths)

  override fun updateDrawState(tp: TextPaint) {
    if (!isHeader) return
    applyHeaderFont(tp)
    table.style.tableHeaderTextColor?.let { tp.color = it }
  }

  override fun updateMeasureState(tp: TextPaint) {
    if (isHeader) applyHeaderFont(tp)
  }

  override fun getLeadingMargin(first: Boolean): Int = leadingMargin

  override fun drawLeadingMargin(
    canvas: Canvas,
    paint: Paint,
    x: Int,
    dir: Int,
    top: Int,
    baseline: Int,
    bottom: Int,
    text: CharSequence?,
    start: Int,
    end: Int,
    first: Boolean,
    layout: Layout?,
  ) = Unit

  override fun chooseHeight(
    text: CharSequence?,
    start: Int,
    end: Int,
    spanstartv: Int,
    lineHeight: Int,
    fm: Paint.FontMetricsInt?,
  ) {
    if (fm == null || text !is Spanned) return
    if (start == text.getSpanStart(this)) {
      val above = table.border + table.paddingVertical
      fm.ascent -= above
      fm.top -= above
    }
    if (end >= text.getSpanEnd(this)) {
      val below = table.paddingVertical + if (isLastRow) table.border else 0
      fm.descent += below
      fm.bottom += below
    }
  }

  override fun drawBackground(
    canvas: Canvas,
    paint: Paint,
    left: Int,
    right: Int,
    top: Int,
    baseline: Int,
    bottom: Int,
    text: CharSequence,
    start: Int,
    end: Int,
    lineNumber: Int,
  ) {
    if (text !is Spanned) return
    val boxWidth = if (table.wraps) right - left else table.width
    val border = table.border

    fun fill(
      from: Int,
      to: Int,
      fillTop: Int,
      fillBottom: Int,
      color: Int,
    ) {
      val fromX = if (isRtl) right - to else left + from
      val toX = if (isRtl) right - from else left + to
      gridPaint.color = color
      canvas.drawRect(fromX.toFloat(), fillTop.toFloat(), toX.toFloat(), fillBottom.toFloat(), gridPaint)
    }

    if (isHeader) fill(0, boxWidth, top, bottom, table.style.tableHeaderBackgroundColor)
    if (border <= 0) return

    val color = table.style.tableBorderColor
    if (table.wraps) {
      fill(0, border, top, bottom, color)
      fill(boxWidth - border, boxWidth, top, bottom, color)
    } else {
      for (column in 0..table.columns) {
        val edge = table.columnEdge(column)
        fill(edge, edge + border, top, bottom, color)
      }
    }
    if (start == text.getSpanStart(this)) fill(0, boxWidth, top, top + border, color)
    if (isLastRow && end >= text.getSpanEnd(this)) fill(0, boxWidth, bottom - border, bottom, color)
  }

  private fun alignmentOffset(cell: Int): Float {
    val spare = (table.columnWidth(cell) - cellWidths[cell]).coerceAtLeast(0f)
    return when (TableAlignment.fromCode(alignments.getOrNull(cell))) {
      TableAlignment.CENTER -> spare / 2f
      TableAlignment.RIGHT -> spare
      else -> 0f
    }
  }

  companion object {
    private val gridPaint = Paint()

    fun applyHeaderFont(paint: Paint) {
      val italic = (paint.typeface?.style ?: 0) and Typeface.ITALIC
      paint.typeface = Typeface.create(paint.typeface, italic or Typeface.BOLD)
    }
  }
}
