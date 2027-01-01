package com.swmansion.enriched.markdown.input.spans

import android.graphics.Canvas
import android.graphics.Paint
import android.text.Layout
import android.text.Spanned
import android.text.style.LeadingMarginSpan
import android.text.style.LineHeightSpan
import com.swmansion.enriched.markdown.input.formatting.MarkdownSpan

class InputTableRowSpan(
  val leadingMargin: Int,
  val paddingAbove: Int,
  val paddingBelow: Int,
  val isHeader: Boolean,
  val cellWidths: FloatArray,
) : LeadingMarginSpan,
  LineHeightSpan,
  MarkdownSpan {
  fun sameAs(other: InputTableRowSpan): Boolean =
    leadingMargin == other.leadingMargin &&
      paddingAbove == other.paddingAbove &&
      paddingBelow == other.paddingBelow &&
      isHeader == other.isHeader &&
      cellWidths.contentEquals(other.cellWidths)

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
      fm.ascent -= paddingAbove
      fm.top -= paddingAbove
    }
    if (end >= text.getSpanEnd(this)) {
      fm.descent += paddingBelow
      fm.bottom += paddingBelow
    }
  }
}
