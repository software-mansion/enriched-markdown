package com.swmansion.enriched.markdown.spans

import android.content.Context
import android.graphics.Paint
import android.text.SpannableStringBuilder
import android.text.Spanned
import com.swmansion.enriched.markdown.math.LatexErrorReporter
import com.swmansion.enriched.markdown.math.MathDisplayLists
import com.swmansion.enriched.markdown.segments.MathContainerView
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport.styleConfig
import com.swmansion.enriched.markdown.utils.text.extensions.replaceMathSpansWithPlaceholders
import io.ratex.DisplayItem
import io.ratex.DisplayList
import io.ratex.PathCommand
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

// A formula is measured on the JS thread and drawn on the main thread. Parsing it is most of its cost, so
// both share one parse: the measure parses in the color the formula is drawn in, and the view reuses it.
// RaTeX's native engine does not load on the JVM, so a stand-in parser counts the parses.
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [30])
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class MathParseSharingTest {
  private val context: Context = RuntimeEnvironment.getApplication()
  private val parses = mutableListOf<Triple<String, Boolean, Int>>()
  private lateinit var realParser: (String, Boolean, Int) -> DisplayList
  private var itemsPerList = 0

  // Stretchy arrows each list holds: RaTeX returns one as a path of about 330 commands.
  private var arrowsPerList = 0

  @Before
  fun countParses() {
    MathDisplayLists.clearForTesting()
    realParser = MathDisplayLists.parser
    MathDisplayLists.parser = { latex, displayMode, color ->
      parses += Triple(latex, displayMode, color)
      if (latex.startsWith("\\invalid")) throw IllegalArgumentException("Undefined control sequence")
      val black = RaTeXColor(0f, 0f, 0f, 1f)
      val items =
        List(itemsPerList) { DisplayItem.Rect(0.0, 0.0, 0.0, 0.0, black) } +
          List(arrowsPerList) { DisplayItem.Path(0.0, 0.0, List(ARROW_COMMANDS) { PathCommand.LineTo(0.0, 0.0) }, true, black) }
      DisplayList(width = 2.0, height = 0.75, depth = 0.25, items = items)
    }
  }

  @After
  fun restoreParser() {
    MathDisplayLists.parser = realParser
    MathDisplayLists.clearForTesting()
  }

  private fun inlineSpan(
    latex: String,
    color: Int,
    onLatexError: LatexErrorReporter? = null,
  ) = MathInlineSpan(context, latex, fontSize = 40f, textColor = color, onLatexError = onLatexError)

  // The measure's copy of the text, as MeasurementStore builds it from its own render.
  private fun measureCopy(span: MathInlineSpan) {
    val text = SpannableStringBuilder("￼").apply { setSpan(span, 0, 1, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE) }
    text.replaceMathSpansWithPlaceholders(context)
    val placeholder = text.getSpans(0, 1, MathInlinePlaceholderSpan::class.java).single()
    assertEquals(80, placeholder.getSize(Paint(), text, 0, 1, Paint.FontMetricsInt()))
  }

  private fun laidOutWidth(span: MathInlineSpan): Int {
    val text = SpannableStringBuilder("￼").apply { setSpan(span, 0, 1, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE) }
    return span.getSize(Paint(), text, 0, 1, Paint.FontMetricsInt())
  }

  @Test
  fun anInlineFormulaMeasuredOnTheJsThreadIsNotParsedAgainToBeDrawn() {
    val color = 0xFF3366CC.toInt()
    measureCopy(inlineSpan("E = mc^2", color))

    // The view's text comes from its own render, with its own span.
    assertEquals(80, laidOutWidth(inlineSpan("E = mc^2", color)))
    assertEquals(listOf(Triple("E = mc^2", false, color)), parses)
  }

  @Test
  fun aBlockFormulaMeasuredOnTheJsThreadIsNotParsedAgainToBeDrawn() {
    val style =
      styleConfig(
        elements =
          mapOf(
            "math" to
              mapOf(
                "fontSize" to 20.0,
                "color" to 0xFF225588.toInt(),
                "backgroundColor" to 0,
                "padding" to 8.0,
                "marginTop" to 0.0,
                "marginBottom" to 0.0,
              ),
          ),
      )
    // MeasurementStore builds its block requests with this helper; its measure needs the native markdown
    // parser, which does not load on the JVM.
    MathMeasureHelper.measure(context, listOf(blockMathMeasureRequest("\\int_0^1 x\\,dx", style.mathStyle)))

    MathContainerView(context, style).applyLatex("\\int_0^1 x\\,dx")
    assertEquals(listOf(Triple("\\int_0^1 x\\,dx", true, style.mathStyle.color)), parses)
  }

  @Test
  fun aFormulaRenderedAgainIsNotParsedAgain() {
    // A streamed answer renders its whole text again on each chunk, with new spans.
    repeat(3) { laidOutWidth(inlineSpan("\\frac{a}{b}", 0xFF000000.toInt())) }
    assertEquals(1, parses.size)
  }

  @Test
  fun aFormulaInAnotherColorOrModeIsParsedForIt() {
    val black = 0xFF000000.toInt()
    val red = 0xFFFF0000.toInt()
    laidOutWidth(inlineSpan("x^2", black))
    laidOutWidth(inlineSpan("x^2", red))
    MathDisplayLists.get("x^2", displayMode = true, color = black)
    assertEquals(listOf(Triple("x^2", false, black), Triple("x^2", false, red), Triple("x^2", true, black)), parses)
  }

  @Test
  fun aFormulaThatFailsToParseIsReportedByEachSpanAndParsedAgainNextTime() {
    val reports = mutableListOf<String>()
    val reporter = LatexErrorReporter { source, _, _ -> reports += source }
    val first = inlineSpan("\\invalid{x}", 0xFF000000.toInt(), reporter)
    laidOutWidth(first)
    laidOutWidth(first)
    laidOutWidth(inlineSpan("\\invalid{x}", 0xFF000000.toInt(), reporter))

    assertEquals(listOf("\\invalid{x}", "\\invalid{x}"), reports)
    assertEquals(2, parses.size)
  }

  @Test
  fun theCacheIsBoundedByTheSizeOfItsFormulas() {
    // Five formulas of a quarter of the cache each: the first is pushed out.
    itemsPerList = 1_000
    ('a'..'e').forEach { MathDisplayLists.get("$it", displayMode = false, color = 0) }
    MathDisplayLists.get("a", displayMode = false, color = 0)
    assertEquals(listOf("a", "b", "c", "d", "e", "a"), parses.map { it.first })

    // Formulas of a usual size all stay.
    itemsPerList = 20
    parses.clear()
    MathDisplayLists.clearForTesting()
    repeat(2) { (1..150).forEach { MathDisplayLists.get("f$it", displayMode = false, color = 0) } }
    assertEquals(150, parses.size)
  }

  @Test
  fun aFormulaOfAQuarterOfTheCacheIsKeptAndOneBiggerIsNot() {
    // The list itself counts as one, so 1,023 items cost exactly a quarter of the cache.
    itemsPerList = 1_023
    repeat(2) { MathDisplayLists.get("kept", displayMode = false, color = 0) }
    itemsPerList = 1_024
    repeat(2) { MathDisplayLists.get("dropped", displayMode = false, color = 0) }
    assertEquals(listOf("kept", "dropped", "dropped"), parses.map { it.first })
  }

  @Test
  fun aFormulaTooBigToKeepLeavesTheOthersCached() {
    itemsPerList = 20
    MathDisplayLists.get("small", displayMode = false, color = 0)
    itemsPerList = 5_000
    repeat(2) { MathDisplayLists.get("huge", displayMode = false, color = 0) }
    MathDisplayLists.get("small", displayMode = false, color = 0)
    assertEquals(listOf("small", "huge", "huge"), parses.map { it.first })
  }

  @Test
  fun aFormulaWithSeveralStretchyArrowsIsKept() {
    // Four arrows hold 1,308 path commands: counted one by one, more than a quarter of the cache.
    itemsPerList = 10
    arrowsPerList = 4
    repeat(2) { MathDisplayLists.get("arrows", displayMode = true, color = 0) }
    assertEquals(1, parses.size)
  }

  @Test
  fun formulasWithAnArrowEachStayCachedTogether() {
    // A chat about vectors: 30 formulas with an arrow each, opened again, is not parsed again.
    itemsPerList = 10
    arrowsPerList = 1
    repeat(2) { (1..30).forEach { MathDisplayLists.get("v$it", displayMode = false, color = 0) } }
    assertEquals(30, parses.size)
  }

  private companion object {
    const val ARROW_COMMANDS = 327
  }
}
