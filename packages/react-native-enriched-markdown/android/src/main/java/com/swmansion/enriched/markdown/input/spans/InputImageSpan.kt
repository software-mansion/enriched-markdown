package com.swmansion.enriched.markdown.input.spans

import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.text.style.ReplacementSpan
import androidx.core.graphics.withTranslation
import com.swmansion.enriched.markdown.input.formatting.MarkdownSpan
import com.swmansion.enriched.markdown.spans.ImageLoadFailureDrawable
import com.swmansion.enriched.markdown.utils.text.span.growLineToFitInlineImage
import com.swmansion.enriched.markdown.utils.text.span.inlineImageTop

class InputImageSpan(
  val url: String,
  val sizePx: Int,
  private val density: Float,
  val image: InputImage?,
) : ReplacementSpan(),
  MarkdownSpan {
  override val identity get() = url to sizePx

  private val drawnCapBounds = Rect()
  private val bitmapBounds = RectF()
  private var failureDrawable: ImageLoadFailureDrawable? = null
  private var failureColor = 0

  override fun getSize(
    paint: Paint,
    text: CharSequence?,
    start: Int,
    end: Int,
    fm: Paint.FontMetricsInt?,
  ): Int {
    if (fm != null) {
      growLineToFitInlineImage(paint, fm, Rect(), sizePx)
    }
    return sizePx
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
    val boxTop = y + inlineImageTop(paint, drawnCapBounds, sizePx)
    val bitmap = image?.bitmap
    if (bitmap != null) {
      val left = x + (sizePx - bitmap.width) / 2f
      val bitmapTop = boxTop + (sizePx - bitmap.height) / 2f
      bitmapBounds.set(left, bitmapTop, left + bitmap.width, bitmapTop + bitmap.height)
      canvas.drawBitmap(bitmap, null, bitmapBounds, bitmapPaint)
    } else if (image?.hasFailed == true) {
      canvas.withTranslation(x, boxTop) { failureDrawable(paint.color).draw(this) }
    }
  }

  private fun failureDrawable(color: Int): ImageLoadFailureDrawable {
    failureDrawable?.takeIf { color == failureColor }?.let { return it }
    return ImageLoadFailureDrawable(
      altText = "",
      color = color,
      fontSize = 0f,
      borderRadius = 0f,
      isInline = true,
      density = density,
    ).also {
      it.setBounds(0, 0, sizePx, sizePx)
      failureDrawable = it
      failureColor = color
    }
  }

  private companion object {
    val bitmapPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
  }
}
