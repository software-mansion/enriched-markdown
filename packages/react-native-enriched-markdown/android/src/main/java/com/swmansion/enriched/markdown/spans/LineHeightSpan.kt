package com.swmansion.enriched.markdown.spans

import android.graphics.Paint
import kotlin.math.ceil
import kotlin.math.floor
import android.text.style.LineHeightSpan as AndroidLineHeightSpan

class LineHeightSpan(
  height: Float,
  private val exact: Boolean = false,
) : AndroidLineHeightSpan {
  // Lines are a whole number of pixels tall. Round up, but not past a whole pixel that the height,
  // converted from floating point dp, only exceeds by rounding error (as React Native does).
  private val lineHeight: Int = ceil(height - PIXEL_SIZE_TOLERANCE).toInt()

  /**
   * Distributes the leading evenly above and below the line to reach
   * lineHeight.
   *
   * By default lineHeight is a floor. When the line's natural content is
   * already at least as tall as lineHeight (leading <= 0), we keep the natural
   * metrics and return early. Forcing the smaller lineHeight by shrinking
   * ascent/descent clips tall glyphs (e.g. stacked combining marks) and drags
   * the whole line up (issue #643); letting the line grow to fit its content
   * avoids that. Normally-sized lines have positive leading and are unaffected.
   *
   * [exact] (`lineHeightMode: 'exact'`) applies negative leading too, as React
   * Native's CustomLineHeightSpan does, so every line is lineHeight tall and
   * taller glyphs overflow it. A lineHeight of 0 is unset in both modes.
   */
  override fun chooseHeight(
    text: CharSequence?,
    start: Int,
    end: Int,
    spanstartv: Int,
    v: Int,
    fm: Paint.FontMetricsInt?,
  ) {
    if (fm == null || lineHeight <= 0) return

    val leading = lineHeight - ((-fm.ascent) + fm.descent)
    if (leading <= 0 && !exact) return
    fm.ascent -= ceil(leading / 2.0f).toInt()
    fm.descent += floor(leading / 2.0f).toInt()
  }

  private companion object {
    const val PIXEL_SIZE_TOLERANCE = 0.001f
  }
}
