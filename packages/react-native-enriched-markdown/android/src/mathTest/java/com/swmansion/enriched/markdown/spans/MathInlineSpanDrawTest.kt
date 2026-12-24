package com.swmansion.enriched.markdown.spans

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.text.SpannableStringBuilder
import android.text.Spanned
import com.swmansion.enriched.markdown.math.LatexErrorReporter
import com.swmansion.enriched.markdown.math.MathBitmaps
import com.swmansion.enriched.markdown.math.MathDisplayLists
import io.ratex.DisplayItem
import io.ratex.DisplayList
import io.ratex.RaTeXColor
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

// An inline formula is measured from its metrics alone. It is drawn into its bitmap when first drawn, once
// for all the spans showing it, and the bitmap is drawn in its box with the streaming fade's alpha over it
// as a whole, not the text paint's. RaTeX's native engine does not load on the JVM, so a stand-in parser
// returns a formula of black rectangles: 2 em wide, 0.75 em above the baseline and 0.25 below, so 80 px
// wide at 40 px.
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [30])
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class MathInlineSpanDrawTest {
  private val context: Context = RuntimeEnvironment.getApplication()
  private lateinit var realParser: (String, Boolean, Int) -> DisplayList
  private var items: List<DisplayItem> = emptyList()

  // How many times the formula's items were walked, as drawing it does: see [countWalks].
  private var walks = 0
  private var failWalks = false

  // One rectangle, counting the walks over it, or failing them as a formula RaTeX cannot draw.
  private fun countWalks() {
    val rect = DisplayItem.Rect(0.0, 0.0, 1.0, 0.5, BLACK)
    items =
      object : AbstractList<DisplayItem>() {
        override val size = 1

        override fun get(index: Int) = rect

        override fun iterator(): Iterator<DisplayItem> {
          if (failWalks) throw IllegalStateException("Cannot draw")
          walks++
          return super.iterator()
        }
      }
  }

  @Before
  fun useStandInParser() {
    MathDisplayLists.clearForTesting()
    MathBitmaps.clearForTesting()
    realParser = MathDisplayLists.parser
    MathDisplayLists.parser = { _, _, _ -> DisplayList(width = 2.0, height = 0.75, depth = 0.25, items = items) }
  }

  @After
  fun restoreParser() {
    // The caches walk a formula's items to size it as they drop it.
    failWalks = false
    MathDisplayLists.parser = realParser
    MathDisplayLists.clearForTesting()
    MathBitmaps.clearForTesting()
  }

  @Test
  fun measuringAFormulaDrawsNothingAndDrawingItDrawsItOnce() {
    countWalks()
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
  fun spansShowingTheSameFormulaShareItsDrawingAndOthersDoNot() {
    countWalks()
    MathDisplayLists.get("x", displayMode = false, color = Color.BLACK)
    MathDisplayLists.get("x", displayMode = false, color = Color.RED)
    walks = 0

    // A text rendered again, as on every chunk of a streamed answer: new spans, drawn twice each.
    repeat(2) {
      val span = span()
      repeat(2) { draw(span) }
    }
    assertEquals(1, walks)

    // Another size or color is drawn for itself.
    draw(MathInlineSpan(context, "x", fontSize = 20f, textColor = Color.BLACK))
    draw(MathInlineSpan(context, "x", fontSize = 40f, textColor = Color.RED))
    assertEquals(3, walks)
  }

  @Test
  fun aFormulaThatFailsToDrawIsReportedOnceAndLeftBlankInItsBox() {
    countWalks()
    MathDisplayLists.get("x", displayMode = false, color = Color.BLACK)
    val reports = mutableListOf<String>()
    val reporter = LatexErrorReporter { source, _, _ -> reports.add(source) }
    val span = MathInlineSpan(context, "x", fontSize = 40f, textColor = Color.BLACK, onLatexError = reporter)
    val text = text(span)
    val before = Paint.FontMetricsInt()
    val width = span.getSize(Paint(), text, 0, 1, before)
    failWalks = true
    val bitmap = blank()

    repeat(2) { span.draw(Canvas(bitmap), text, 0, 1, X.toFloat(), 0, BASELINE, 100, Paint()) }

    assertEquals(listOf("x"), reports)
    assertEquals(0, (0 until 100).sumOf { y -> (0 until 200).count { bitmap.isInked(it, y) } })
    // Its line keeps the box it was laid out with.
    val after = Paint.FontMetricsInt()
    assertEquals(width, span.getSize(Paint(), text, 0, 1, after))
    assertEquals(before.ascent to before.descent, after.ascent to after.descent)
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
  fun theStreamingFadeAndNotTheTextPaintsAlphaAppliesToTheFormulaAsAWhole() {
    // Two rectangles overlapping in the middle: a translucent formula is as light there as elsewhere.
    items = listOf(DisplayItem.Rect(0.0, 0.0, 1.25, 1.0, BLACK), DisplayItem.Rect(0.75, 0.0, 1.25, 1.0, BLACK))
    val bitmap = blank()
    val span = span()
    val text = text(span).apply { setSpan(StreamingEffectSpan(Color.BLACK, 0f, 0.4f), 0, 1, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE) }
    span.getSize(Paint(), text, 0, 1, Paint.FontMetricsInt())
    // What the platform hands a replacement span: the view's default text color, 87% opaque in AppCompat's light theme.
    val paint = Paint().apply { color = 0xDE000000.toInt() }

    span.draw(Canvas(bitmap), text, 0, 1, X.toFloat(), 0, BASELINE, 100, paint)

    val row = BASELINE - 20
    val alone = Color.alpha(bitmap.getPixel(X + 10, row))
    val overlap = Color.alpha(bitmap.getPixel(X + 40, row))
    assertEquals(102, alone)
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

  private fun draw(span: MathInlineSpan) {
    val text = text(span)
    span.getSize(Paint(), text, 0, 1, Paint.FontMetricsInt())
    span.draw(Canvas(blank()), text, 0, 1, X.toFloat(), 0, BASELINE, 100, Paint())
  }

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
