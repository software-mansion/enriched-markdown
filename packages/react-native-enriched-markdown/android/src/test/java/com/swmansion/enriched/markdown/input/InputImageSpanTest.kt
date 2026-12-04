package com.swmansion.enriched.markdown.input

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Rect
import android.text.TextPaint
import com.swmansion.enriched.markdown.input.model.IMAGE_PLACEHOLDER
import com.swmansion.enriched.markdown.input.spans.InputImage
import com.swmansion.enriched.markdown.input.spans.InputImageSpan
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [30])
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class InputImageSpanTest {
  private val text = IMAGE_PLACEHOLDER.toString()
  private val paint = TextPaint().apply { textSize = TEXT_SIZE }

  private fun span(image: InputImage?) = InputImageSpan("u", BOX_SIZE, 1f, image)

  private fun loadedImage(
    width: Int,
    height: Int,
  ) = InputImage("u").apply {
    finishLoading(Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888).apply { eraseColor(Color.RED) })
  }

  private fun paintedBounds(span: InputImageSpan): Rect {
    val metrics = Paint.FontMetricsInt()
    val width = span.getSize(paint, text, 0, 1, metrics)
    val lineHeight = metrics.descent - metrics.ascent
    val line = Bitmap.createBitmap(width + 2 * MARGIN, lineHeight + 2 * MARGIN, Bitmap.Config.ARGB_8888)
    val baseline = MARGIN - metrics.ascent
    span.draw(Canvas(line), text, 0, 1, MARGIN.toFloat(), MARGIN, baseline, MARGIN + lineHeight, paint)

    val painted = Rect()
    for (y in 0 until line.height) {
      for (x in 0 until line.width) {
        if (Color.alpha(line.getPixel(x, y)) != 0) painted.union(x - MARGIN, y - MARGIN, x - MARGIN + 1, y - MARGIN + 1)
      }
    }
    return painted
  }

  private fun lineHeight(span: InputImageSpan): Int {
    val metrics = Paint.FontMetricsInt()
    span.getSize(paint, text, 0, 1, metrics)
    return metrics.descent - metrics.ascent
  }

  @Test
  fun reservesASquareBoxTheLineHasRoomFor() {
    val span = span(null)

    assertEquals(BOX_SIZE, span.getSize(paint, text, 0, 1, null))
    assertTrue(lineHeight(span) >= BOX_SIZE)
    assertTrue(paintedBounds(span).isEmpty)
  }

  @Test
  fun drawsAWideImageAcrossTheBoxCenteredVertically() {
    val span = span(loadedImage(BOX_SIZE, BOX_SIZE / 2))

    val painted = paintedBounds(span)

    assertEquals(0 to BOX_SIZE, painted.left to painted.right)
    assertEquals(BOX_SIZE / 2, painted.height())
    assertTrue(painted.top >= BOX_SIZE / 4 - 1 && painted.bottom <= lineHeight(span))
  }

  @Test
  fun drawsATallImageCenteredHorizontally() {
    val span = span(loadedImage(BOX_SIZE / 2, BOX_SIZE))

    val painted = paintedBounds(span)

    assertEquals(BOX_SIZE / 4 to BOX_SIZE * 3 / 4, painted.left to painted.right)
    assertEquals(BOX_SIZE, painted.height())
    assertTrue(painted.top >= 0 && painted.bottom <= lineHeight(span))
  }

  @Test
  fun drawsAFailedImageInsideTheSameBox() {
    val span = span(InputImage("u").apply { finishLoading(null) })

    val painted = paintedBounds(span)

    assertEquals(BOX_SIZE, span.getSize(paint, text, 0, 1, null))
    assertEquals(BOX_SIZE to BOX_SIZE, painted.width() to painted.height())
    assertTrue(painted.left == 0 && painted.top >= 0 && painted.bottom <= lineHeight(span))
  }

  companion object {
    private const val BOX_SIZE = 40
    private const val TEXT_SIZE = 16f
    private const val MARGIN = 8
  }
}
