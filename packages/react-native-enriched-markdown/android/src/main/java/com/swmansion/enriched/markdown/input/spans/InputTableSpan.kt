package com.swmansion.enriched.markdown.input.spans

import android.graphics.Canvas
import android.graphics.Paint
import android.text.Spanned
import android.text.TextUtils
import android.text.style.LineBackgroundSpan
import com.swmansion.enriched.markdown.input.formatting.MarkdownSpan

class InputTableSpan(
  val table: InputTableLayout,
) : LineBackgroundSpan,
  MarkdownSpan {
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
      val fromX = if (table.isRtl) right - to else left + from
      val toX = if (table.isRtl) right - from else left + to
      gridPaint.color = color
      canvas.drawRect(fromX.toFloat(), fillTop.toFloat(), toX.toFloat(), fillBottom.toFloat(), gridPaint)
    }

    val isHeader = TextUtils.indexOf(text, '\n', text.getSpanStart(this), start) < 0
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
    if (start == 0 || text[start - 1] == '\n') fill(0, boxWidth, top, top + border, color)
    if (end >= text.getSpanEnd(this)) fill(0, boxWidth, bottom - border, bottom, color)
  }

  private companion object {
    val gridPaint = Paint()
  }
}
