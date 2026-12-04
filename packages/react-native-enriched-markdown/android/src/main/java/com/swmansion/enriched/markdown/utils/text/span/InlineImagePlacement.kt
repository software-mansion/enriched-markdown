package com.swmansion.enriched.markdown.utils.text.span

import android.graphics.Paint
import android.graphics.Rect
import kotlin.math.ceil
import kotlin.math.floor

/** The inline image's top relative to the baseline: centered on the cap height, as iOS places inline attachments. */
internal fun inlineImageTop(
  paint: Paint,
  capBounds: Rect,
  imageHeight: Int,
): Float {
  paint.getTextBounds("H", 0, 1, capBounds)
  return -(capBounds.height() + imageHeight) / 2f
}

/** The line grows to fit a tall image, as iOS grows it for an attachment. */
internal fun growLineToFitInlineImage(
  paint: Paint,
  fm: Paint.FontMetricsInt,
  capBounds: Rect,
  imageHeight: Int,
) {
  paint.getFontMetricsInt(fm)
  val imageTop = inlineImageTop(paint, capBounds, imageHeight)
  fm.ascent = minOf(fm.ascent, floor(imageTop).toInt())
  fm.top = minOf(fm.top, fm.ascent)
  fm.descent = maxOf(fm.descent, ceil(imageTop + imageHeight).toInt())
  fm.bottom = maxOf(fm.bottom, fm.descent)
}
