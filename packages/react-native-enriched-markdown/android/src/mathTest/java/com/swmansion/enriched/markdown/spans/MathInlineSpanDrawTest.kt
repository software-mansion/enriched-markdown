package com.swmansion.enriched.markdown.spans

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RenderNode
import android.text.SpannableStringBuilder
import android.text.Spanned
import com.swmansion.enriched.markdown.math.MathDisplayLists
import io.ratex.DisplayItem
import io.ratex.DisplayList
import io.ratex.RaTeXColor
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

// An inline formula is measured from its metrics alone and drawn when its line is, clipped to its box and
// with the text paint's alpha over it as a whole. RaTeX's native engine does not load on the JVM, so a
// stand-in parser returns a formula of black rectangles: 2 em wide, 0.75 em above the baseline and 0.25
// below, so 80 by 40 px at 40 px, 30 of them above the baseline. These canvases draw in software.
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [30])
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class MathInlineSpanDrawTest {
  private val context: Context = RuntimeEnvironment.getApplication()
  private lateinit var realParser: (String, Boolean, Int) -> DisplayList
  private var items: List<DisplayItem> = emptyList()

  @Before
  fun useStandInParser() {
    MathDisplayLists.clearForTesting()
    realParser = MathDisplayLists.parser
    MathDisplayLists.parser = { _, _, _ -> DisplayList(width = 2.0, height = 0.75, depth = 0.25, items = items) }
  }

  @After
  fun restoreParser() {
    MathDisplayLists.parser = realParser
    MathDisplayLists.clearForTesting()
  }

  @Test
  fun measuringAFormulaDrawsNothingAndDrawingItDrawsItOnce() {
    var walks = 0
    val rect = DisplayItem.Rect(0.0, 0.0, 1.0, 0.5, BLACK)
    items =
      object : AbstractList<DisplayItem>() {
        override val size = 1

        override fun get(index: Int) = rect

        override fun iterator(): Iterator<DisplayItem> {
          walks++
          return super.iterator()
        }
      }
    // Parsed first: the cache walks a formula's items once to size it.
    MathDisplayLists.get("x", displayMode = false, color = Color.BLACK)
    walks = 0
    val span = span()
    val text = text(span)

    assertEquals(80, span.getSize(Paint(), text, 0, 1, Paint.FontMetricsInt()))
    assertEquals("measuring walks no item", 0, walks)

    span.draw(Canvas(blank()), text, 0, 1, X.toFloat(), 0, BASELINE, 100, Paint())
    assertEquals(1, walks)
  }

  @Test
  fun onAHardwareCanvasAFormulaIsRecordedOnceAndReplayed() {
    var walks = 0
    val rect = DisplayItem.Rect(0.0, 0.0, 1.0, 0.5, BLACK)
    items =
      object : AbstractList<DisplayItem>() {
        override val size = 1

        override fun get(index: Int) = rect

        override fun iterator(): Iterator<DisplayItem> {
          walks++
          return super.iterator()
        }
      }
    MathDisplayLists.get("x", displayMode = false, color = Color.BLACK)
    walks = 0
    val span = span()
    val text = text(span)
    span.getSize(Paint(), text, 0, 1, Paint.FontMetricsInt())

    // A text view's recording, as on every invalidation: the second replays the first's.
    repeat(2) {
      val node = RenderNode("text")
      val canvas = node.beginRecording(200, 100)
      assertTrue(canvas.isHardwareAccelerated)
      span.draw(canvas, text, 0, 1, X.toFloat(), 0, BASELINE, 100, Paint())
      node.endRecording()
    }
    assertEquals(1, walks)
  }

  @Test
  fun aFormulaIsDrawnInTheBoxItWasMeasuredWith() {
    // A rectangle larger than the formula on every side: what is drawn is the box alone.
    items = listOf(DisplayItem.Rect(-1.0, -1.0, 4.0, 3.0, BLACK))
    val bitmap = blank()
    val span = span()
    val text = text(span)
    val metrics = Paint.FontMetricsInt()
    val width = span.getSize(Paint(), text, 0, 1, metrics)

    span.draw(Canvas(bitmap), text, 0, 1, X.toFloat(), 0, BASELINE, 100, Paint())

    val top = BASELINE + metrics.ascent
    val bottom = BASELINE + metrics.descent
    val inkedRows = (0 until 100).filter { y -> (0 until 200).any { bitmap.isInked(it, y) } }
    val inkedColumns = (0 until 200).filter { x -> (0 until 100).any { bitmap.isInked(x, it) } }
    assertEquals(top until bottom, inkedRows.first()..inkedRows.last())
    assertEquals(X until X + width, inkedColumns.first()..inkedColumns.last())
  }

  @Test
  fun theTextPaintsAlphaAppliesToTheFormulaAsAWhole() {
    // Two rectangles overlapping in the middle: a translucent formula is as light there as elsewhere.
    items = listOf(DisplayItem.Rect(0.0, 0.0, 1.25, 1.0, BLACK), DisplayItem.Rect(0.75, 0.0, 1.25, 1.0, BLACK))
    val bitmap = blank()
    val span = span()
    val text = text(span)
    span.getSize(Paint(), text, 0, 1, Paint.FontMetricsInt())
    val paint = Paint().apply { alpha = 128 }

    span.draw(Canvas(bitmap), text, 0, 1, X.toFloat(), 0, BASELINE, 100, paint)

    val row = BASELINE - 20
    val alone = Color.alpha(bitmap.getPixel(X + 10, row))
    val overlap = Color.alpha(bitmap.getPixel(X + 40, row))
    assertEquals(128, alone)
    assertEquals(alone, overlap)
  }

  @Test
  fun drawingLeavesTheCanvasAndThePaintAsTheyWere() {
    items = listOf(DisplayItem.Rect(0.0, 0.0, 1.0, 0.5, BLACK))
    val canvas = Canvas(blank())
    val span = span()
    val text = text(span)
    span.getSize(Paint(), text, 0, 1, Paint.FontMetricsInt())
    val paint = Paint().apply { color = 0x80336699.toInt() }
    val saves = canvas.saveCount

    span.draw(canvas, text, 0, 1, X.toFloat(), 0, BASELINE, 100, paint)

    assertEquals(saves, canvas.saveCount)
    assertEquals(0x80336699.toInt(), paint.color)
  }

  private fun span() = MathInlineSpan(context, "x", fontSize = 40f, textColor = Color.BLACK)

  private fun text(span: MathInlineSpan) = SpannableStringBuilder("￼").apply { setSpan(span, 0, 1, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE) }

  private fun blank() = Bitmap.createBitmap(200, 100, Bitmap.Config.ARGB_8888)

  private fun Bitmap.isInked(
    x: Int,
    y: Int,
  ) = Color.alpha(getPixel(x, y)) > 0

  private companion object {
    val BLACK = RaTeXColor(0f, 0f, 0f, 1f)
    const val X = 50
    const val BASELINE = 60
  }
}
