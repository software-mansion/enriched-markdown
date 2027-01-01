package com.swmansion.enriched.markdown.spans

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.text.style.ReplacementSpan
import com.swmansion.enriched.markdown.accessibility.AccessibilityLabels
import com.swmansion.enriched.markdown.accessibility.SpokenSpan
import com.swmansion.enriched.markdown.math.LatexErrorReporter
import com.swmansion.enriched.markdown.math.MathBitmaps
import com.swmansion.enriched.markdown.math.MathDisplayLists
import com.swmansion.enriched.markdown.math.mathLabel
import com.swmansion.enriched.markdown.spoiler.colorWithAlpha
import io.ratex.RaTeXFontLoader
import io.ratex.RaTeXRenderer
import kotlin.math.ceil
import kotlin.math.roundToInt

class MathInlineSpan(
  private val context: Context,
  internal val latex: String,
  internal val fontSize: Float,
  internal val textColor: Int,
  private val onLatexError: LatexErrorReporter? = null,
) : ReplacementSpan(),
  SpokenSpan {
  // Measuring needs only the formula's metrics. Its bitmap used to be drawn then, in software and again
  // for every new span: most of the time a text with math took to measure on the main thread. It is now
  // drawn when the formula first is, and shared with other spans showing it (see [MathBitmaps]).
  private var renderer: RaTeXRenderer? = null
  private var cachedBitmap: Bitmap? = null

  // The bitmap's size: the formula's width cut to a whole pixel, and its height rounded up.
  private var cachedWidth = 0
  private var cachedHeight = 0
  private var mathAscent = 0f
  private var renderFailed = false

  private var fallbackText: String? = null

  override fun accessibilityLabel(labels: AccessibilityLabels): String = labels.mathLabel(latex)

  private fun prepareResources() {
    if (renderer != null || renderFailed) return

    try {
      val displayList = MathDisplayLists.get(latex, displayMode = false, color = textColor)
      val prepared = RaTeXRenderer(displayList, fontSize) { RaTeXFontLoader.getTypeface(it) }

      cachedWidth = prepared.widthPx.toInt().coerceAtLeast(1)
      cachedHeight = ceil(prepared.totalHeightPx).toInt().coerceAtLeast(1)
      mathAscent = prepared.heightPx
      renderer = prepared
    } catch (e: Exception) {
      renderFailed = true
      fallbackText = "\$" + latex + "\$"
      onLatexError?.report(latex, e.message, false)
    }
  }

  // A formula that fails to draw is reported and left blank: its line was already measured with it.
  private fun bitmap(): Bitmap? {
    cachedBitmap?.let { return it }
    val prepared = renderer ?: return null
    return try {
      MathBitmaps
        .get(context, latex, fontSize, textColor) {
          Bitmap.createBitmap(cachedWidth, cachedHeight, Bitmap.Config.ARGB_8888).also { prepared.draw(Canvas(it)) }
        }.also { cachedBitmap = it }
    } catch (e: Exception) {
      renderer = null
      renderFailed = true
      onLatexError?.report(latex, e.message, false)
      null
    }
  }

  override fun getSize(
    paint: Paint,
    text: CharSequence?,
    start: Int,
    end: Int,
    fm: Paint.FontMetricsInt?,
  ): Int {
    prepareResources()

    val fallback = fallbackText
    if (fallback != null) {
      cachedWidth = ceil(paint.measureText(fallback)).toInt().coerceAtLeast(1)
      fm?.apply {
        val paintFm = paint.fontMetricsInt
        ascent = paintFm.ascent
        top = paintFm.top
        descent = paintFm.descent
        bottom = paintFm.bottom
      }
      return cachedWidth
    }

    fm?.apply {
      val ascentPx = ceil(mathAscent).toInt()
      ascent = -ascentPx
      top = ascent
      descent = cachedHeight - ascentPx
      bottom = descent
    }

    return cachedWidth
  }

  override fun draw(
    canvas: Canvas,
    text: CharSequence?,
    start: Int,
    end: Int,
    x: Float,
    top: Int,
    y: Int,
    bottom: Int,
    paint: Paint,
  ) {
    // The platform gives a replacement span a paint without the spoiler's transparency applied,
    // so concealment is read from the text instead.
    val visibility = objectVisibility(text, start, end)
    if (visibility <= 0f) return

    prepareResources()

    val bitmap = bitmap()
    if (bitmap != null) {
      val bitmapY = y - ceil(mathAscent)
      // The bitmap is already in the formula's color, alpha included. The paint's color is the view's
      // default text color or a surrounding span's, not the formula's, so only the visibility applies.
      val originalAlpha = paint.alpha
      paint.alpha = (255 * visibility).roundToInt()
      canvas.drawBitmap(bitmap, x, bitmapY, paint)
      paint.alpha = originalAlpha
      return
    }

    fallbackText?.let { fallback ->
      val originalColor = paint.color
      paint.color = colorWithAlpha(textColor, visibility)
      canvas.drawText(fallback, x, y.toFloat(), paint)
      paint.color = originalColor
    }
  }
}
