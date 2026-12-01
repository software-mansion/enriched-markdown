package com.swmansion.enriched.markdown

import android.content.Context
import android.content.res.Configuration
import android.graphics.Paint
import android.text.Layout
import android.text.SpannableString
import android.text.Spanned
import android.text.StaticLayout
import android.text.TextPaint
import android.text.style.MetricAffectingSpan
import com.facebook.react.bridge.JavaOnlyMap
import com.swmansion.enriched.markdown.parser.MarkdownASTNode
import com.swmansion.enriched.markdown.renderer.BlockquoteTextRenderer
import com.swmansion.enriched.markdown.renderer.Renderer
import com.swmansion.enriched.markdown.spans.LineHeightSpan
import com.swmansion.enriched.markdown.spans.TextSpan
import com.swmansion.enriched.markdown.styles.LineHeightMode
import com.swmansion.enriched.markdown.styles.StyleConfig
import com.swmansion.enriched.markdown.styles.StyleParser
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport.render
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport.styleConfig
import com.swmansion.enriched.markdown.test.TestAstFactory.code
import com.swmansion.enriched.markdown.test.TestAstFactory.heading
import com.swmansion.enriched.markdown.test.TestAstFactory.image
import com.swmansion.enriched.markdown.test.TestAstFactory.listItem
import com.swmansion.enriched.markdown.test.TestAstFactory.paragraph
import com.swmansion.enriched.markdown.test.TestAstFactory.text
import com.swmansion.enriched.markdown.test.TestAstFactory.unorderedList
import com.swmansion.enriched.markdown.utils.text.span.prepareWidthAwareSpans
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [30])
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class TextBlockTypographyTest {
  // React Native Text's CustomLineHeightSpan makes every line lineHeight tall, even below the font's height.
  @Test
  fun exactLinesAreTheirLineHeightTall() {
    val layout = layout(render(headline("exact"), heading(1, text(HEADLINE))))

    val lines = textLines(layout)
    assertTrue(lines.size > 1)
    for (line in lines) assertEquals("line $line", HEADLINE_LINE_HEIGHT, lineHeight(layout, line))
  }

  @Test
  fun minimumLinesGrowToTheFont() {
    val layout = layout(render(headline("minimum"), heading(1, text(HEADLINE))))

    for (line in textLines(layout)) assertTrue("line $line", lineHeight(layout, line) > HEADLINE_LINE_HEIGHT)
  }

  @Test
  fun paragraphsTakeTheirMode() {
    for ((mode, expected) in listOf("exact" to 10, "minimum" to NATURAL)) {
      val paragraph = mapOf("fontSize" to 20.0, "lineHeight" to 10.0, "lineHeightMode" to mode)
      val style = styleConfig(elements = mapOf("paragraph" to paragraph))

      assertLineHeight(mode, expected, render(style, paragraph(text("plain"))))
    }
  }

  @Test
  fun exactParagraphsShareASpanUnlessOneHoldsAnAttachment() {
    val style = styleConfig(list = mapOf("lineHeight" to 10.0, "lineHeightMode" to "exact"))

    fun exactSpans(vararg items: MarkdownASTNode): List<Boolean> {
      // A nested list, as the items of a top-level one each take their own span.
      val rendered = render(style, quote(unorderedList(listItem(paragraph(text("outer")), unorderedList(*items)))))
      val start = rendered.indexOf("one")
      return rendered
        .getSpans(start, rendered.indexOf("three"), LineHeightSpan::class.java)
        .filter { rendered.getSpanStart(it) == start || rendered.getSpanStart(it) > start }
        .sortedBy { rendered.getSpanStart(it) }
        .map { chosenHeight(it) == 10 }
    }

    val one = listItem(paragraph(text("one")))
    val two = listItem(paragraph(text("two")))
    val three = listItem(paragraph(text("three")))
    assertEquals(listOf(true), exactSpans(one, two, three))
  }

  @Test
  fun onlyTheParagraphWithAnAttachmentKeepsTheFloor() {
    fun item(word: String) = listItem(paragraph(text(word)))

    fun itemWithImage(word: String) = listItem(paragraph(text("$word "), image(), text(" more")))

    val style = styleConfig(list = mapOf("lineHeight" to 10.0, "lineHeightMode" to "exact"))
    val lists =
      listOf(
        listOf(item("a"), item("b"), itemWithImage("image"), item("c"), item("d")),
        listOf(itemWithImage("image"), item("a"), item("b")),
        listOf(item("a"), item("b"), itemWithImage("image")),
        listOf(itemWithImage("image"), itemWithImage("image 2"), item("a")),
      )
    for (items in lists) {
      val nested = unorderedList(listItem(paragraph(text("outer")), unorderedList(*items.toTypedArray())))
      val rendered = render(style, nested)
      for (copy in listOf(rendered, SpannableString(rendered))) {
        val layout = layout(copy)
        for (line in textLines(layout)) {
          val text = lineText(layout, line)
          val height = lineHeight(layout, line)
          if (text.startsWith("image")) assertTrue("$text: $height", height > 10) else assertEquals(text, 10, height)
        }
      }
    }
  }

  @Test
  fun listItemsTakeTheListsMode() {
    val style = styleConfig(list = mapOf("fontSize" to 40.0, "lineHeight" to 24.0, "lineHeightMode" to "exact"))
    val layout = layout(render(style, unorderedList(listItem(paragraph(text("one"))), listItem(paragraph(text("two"))))))

    val lines = textLines(layout)
    assertEquals(2, lines.size)
    for (line in lines) assertEquals("line $line", 24, lineHeight(layout, line))
  }

  // The heights of ENRMTextBlockTypographyTests.testAHeadingInAListOrQuoteTakesItsLineHeight, with Android's font.
  @Test
  fun aHeadingInAListOrQuoteTakesItsLineHeight() {
    // Container mode and line height, heading mode, then the line in a list, a quote and a github quote.
    val cases =
      listOf(
        NestedHeading("minimum", 0.0, "minimum", NATURAL, NATURAL, NATURAL),
        NestedHeading("minimum", 0.0, "exact", NATURAL, 10, 10),
        NestedHeading("minimum", 30.0, "minimum", 30, 30, 30),
        NestedHeading("minimum", 30.0, "exact", 30, 30, 30),
        NestedHeading("exact", 0.0, "minimum", NATURAL, NATURAL, NATURAL),
        NestedHeading("exact", 0.0, "exact", NATURAL, 10, 10),
        NestedHeading("exact", 30.0, "minimum", 30, 30, 30),
        NestedHeading("exact", 30.0, "exact", 30, 30, 30),
      )
    for (case in cases) {
      val container = mapOf("lineHeight" to case.lineHeight, "lineHeightMode" to case.mode)
      val h1 = mapOf("fontSize" to 20.0, "lineHeight" to 10.0, "lineHeightMode" to case.headingMode)
      val style = styleConfig(list = container, blockquote = container, elements = mapOf("h1" to h1))
      val title = heading(1, text("Title"))

      assertLineHeight("list $case", case.inList, render(style, unorderedList(listItem(title))))
      assertLineHeight("quote $case", case.inQuote, render(style, quote(title)))
      assertLineHeight("github quote $case", case.inGithubQuote, renderGithubQuote(style, title))
    }
  }

  // The heights of ENRMTextBlockTypographyTests.testNestedListsAndQuotesTakeOneLineHeight.
  @Test
  fun nestedListsAndQuotesTakeOneLineHeight() {
    // Quote, list, then the line in a list in a quote, a quote in a list, and a list in a github quote.
    val cases =
      listOf(
        NestedBlocks("minimum", 14.0, "exact", 12.0, 12, 12, NATURAL),
        NestedBlocks("minimum", 40.0, "exact", 12.0, 12, 12, 40),
        NestedBlocks("minimum", 40.0, "exact", 30.0, 30, 30, 40),
        NestedBlocks("exact", 14.0, "minimum", 30.0, 30, 30, 14),
        NestedBlocks("exact", 14.0, "exact", 12.0, 12, 12, 14),
        NestedBlocks("exact", 40.0, "exact", 30.0, 30, 30, 40),
        NestedBlocks("exact", 14.0, "exact", 0.0, NATURAL, NATURAL, 14),
        NestedBlocks("exact", 0.0, "minimum", 30.0, 30, 30, 30),
        NestedBlocks("exact", 0.0, "exact", 12.0, 12, 12, 12),
      )
    for (case in cases) {
      val style =
        styleConfig(
          list = mapOf("fontSize" to 20.0, "lineHeight" to case.listLineHeight, "lineHeightMode" to case.listMode),
          blockquote = mapOf("fontSize" to 20.0, "lineHeight" to case.quoteLineHeight, "lineHeightMode" to case.quoteMode),
          elements = mapOf("h1" to mapOf("fontSize" to 20.0, "lineHeight" to 10.0, "lineHeightMode" to "exact")),
        )
      for (leaf in listOf(paragraph(text("Title")), heading(1, text("Title")))) {
        val name = "${leaf.type} $case"
        assertLineHeight("list in quote, $name", case.listInQuote, render(style, quote(unorderedList(listItem(leaf)))))
        assertLineHeight("quote in list, $name", case.quoteInList, render(style, unorderedList(listItem(quote(leaf)))))
        val inGithubQuote = renderGithubQuote(style, unorderedList(listItem(leaf)))
        assertLineHeight("list in github quote, $name", case.listInGithubQuote, inGithubQuote)
      }
    }
  }

  @Test
  fun anExactQuoteLeavesOnlyItsOwnTextExact() {
    val style =
      styleConfig(
        list = mapOf("fontSize" to 20.0, "lineHeight" to 30.0),
        blockquote = mapOf("fontSize" to 20.0, "lineHeight" to 14.0, "lineHeightMode" to "exact"),
      )
    val items = unorderedList(listItem(paragraph(text("one"))), listItem(paragraph(text("two"))))
    val layout = layout(render(style, quote(paragraph(text("before")), items, paragraph(text("after")))))

    val heights = textLines(layout).associate { lineText(layout, it) to lineHeight(layout, it) }
    assertEquals(30, heights["one"])
    assertEquals(30, heights["two"])
    assertEquals(14, heights["after"])
  }

  @Test
  fun twoMinimumLineHeightsAreBothFloors() {
    for ((quoteLineHeight, listLineHeight) in listOf(40.0 to 30.0, 30.0 to 40.0)) {
      val style = styleConfig(list = mapOf("lineHeight" to listLineHeight), blockquote = mapOf("lineHeight" to quoteLineHeight))
      val item = listItem(paragraph(text("Title")))

      assertLineHeight("list in quote", 40, render(style, quote(unorderedList(item))))
      assertLineHeight("quote in list", 40, render(style, unorderedList(listItem(quote(paragraph(text("Title")))))))
    }
  }

  // A block image is left out of its paragraph's line height range, but StaticLayout applies the
  // spans of the text after it to the image's line too.
  @Test
  fun aParagraphOpeningWithAnImageKeepsTheFloor() {
    val style = styleConfig(elements = mapOf("paragraph" to mapOf("lineHeight" to 30.0, "lineHeightMode" to "exact")))
    val layout = layout(render(style, paragraph(image(), text(" words")), paragraph(text("plain"))))

    assertEquals(IMAGE_HEIGHT, lineHeight(layout, 0))
    val plainLine = (0 until layout.lineCount).single { lineText(layout, it) == "plain" }
    assertEquals(30, lineHeight(layout, plainLine))
  }

  @Test
  fun letterSpacingIsInEmsOfItsBlocksFont() {
    val style =
      styleConfig(
        elements =
          mapOf(
            "h1" to mapOf("fontSize" to 40.0, "letterSpacing" to -0.8),
            "paragraph" to mapOf("fontSize" to 16.0, "letterSpacing" to 1.6),
          ),
      )
    val rendered = render(style, heading(1, text("Title")), paragraph(text("Body")))

    assertEquals(-0.02f, letterSpacingAt(rendered, "Title"), 0.0001f)
    assertEquals(0.1f, letterSpacingAt(rendered, "Body"), 0.0001f)
  }

  // Letter spacing is a length, as NSKernAttributeName is on iOS, so it doesn't shrink with a smaller run.
  @Test
  fun inlineRunsInAnotherSizeKeepTheBlocksLetterSpacing() {
    val style =
      styleConfig(
        elements =
          mapOf(
            "paragraph" to mapOf("fontSize" to 16.0, "letterSpacing" to 1.6),
            "code" to mapOf("fontSize" to 12.0),
          ),
      )
    val superscript = MarkdownASTNode(MarkdownASTNode.NodeType.Superscript, children = listOf(text("sup")))
    val rendered = render(style, paragraph(text("Body "), code("code"), text(" "), superscript))

    val body = paintAt(rendered, "Body")
    assertTrue(body.letterSpacing > 0f)
    for (word in listOf("code", "sup")) {
      val paint = paintAt(rendered, word)
      assertTrue(word, paint.textSize < body.textSize)
      assertEquals(word, body.letterSpacing * body.textSize, paint.letterSpacing * paint.textSize, 0.0001f)
    }
  }

  // A cell renders as a paragraph, but takes its typography from the table.
  @Test
  fun tableCellsDontTakeTheParagraphsTypography() {
    val paragraph = mapOf("fontSize" to 20.0, "letterSpacing" to 4.0, "lineHeight" to 10.0, "lineHeightMode" to "exact")
    val styles = MarkdownRenderTestSupport.exportStyleMap()
    styles.putMap("paragraph", MarkdownRenderTestSupport.styleMap(elements = mapOf("paragraph" to paragraph)).getMap("paragraph")!!)
    val config = StyleConfig(styles, RuntimeEnvironment.getApplication(), false, 0f)
    val table = config.tableStyle.copy(fontSize = 20f, lineHeight = 10f)

    assertEquals(LineHeightMode.EXACT, config.paragraphStyle.lineHeightMode)
    for (isHeader in listOf(false, true)) {
      val cell = config.tableCellParagraphStyle(table, isHeader)
      assertEquals(LineHeightMode.MINIMUM, cell.lineHeightMode)
      assertEquals(0f, cell.letterSpacing, 0f)
      assertEquals(10f, cell.lineHeight, 0f)
    }
  }

  @Test
  fun exactModeKeepsBlockMargins() {
    val style =
      styleConfig(
        elements = mapOf("paragraph" to mapOf("lineHeight" to 30.0, "lineHeightMode" to "exact", "marginBottom" to 12.0)),
      )
    val layout = layout(render(style, paragraph(text("one")), paragraph(text("two"))))

    val one = (0 until layout.lineCount).single { lineText(layout, it) == "one" }
    val two = (0 until layout.lineCount).single { lineText(layout, it) == "two" }
    assertEquals(30 + 12, layout.getLineTop(two) - layout.getLineTop(one))
    assertEquals(30, lineHeight(layout, two))
  }

  // As CustomLineHeightSpan rounds.
  @Test
  fun lineHeightRoundsUpToAWholePixel() {
    assertEquals(55, chosenHeight(LineHeightSpan(54.6f, exact = true)))
    assertEquals(55, chosenHeight(LineHeightSpan(55f, exact = true)))
    assertEquals(56, chosenHeight(LineHeightSpan(55.00001f, exact = true)))
  }

  // Text's line height is 63 px here. The order minimum line heights are converted in ends a float error over, at 64 px.
  @Test
  fun anExactLineHeightIsConvertedAsInText() {
    val context = scaledContext(densityDpi = 420, fontScale = 1.2f)
    val map = JavaOnlyMap.of("lineHeight", 20.0)

    fun height(
      mode: LineHeightMode,
      allowFontScaling: Boolean = true,
      maxFontSizeMultiplier: Float = 0f,
    ): Int {
      val parser = StyleParser(context, allowFontScaling, maxFontSizeMultiplier)
      return chosenHeight(LineHeightSpan(parser.parseLineHeight(map, mode), exact = true))
    }

    assertEquals(63, height(LineHeightMode.EXACT))
    assertEquals(64, height(LineHeightMode.MINIMUM))
    // 20 * 2.625 = 52.5, and 57.75 at the limit.
    for (mode in LineHeightMode.entries) {
      assertEquals("$mode", 53, height(mode, allowFontScaling = false))
      assertEquals("$mode", 58, height(mode, maxFontSizeMultiplier = 1.1f))
    }
  }

  @Test
  fun letterSpacingScalesWithTheFontUpToItsLimit() {
    val map = JavaOnlyMap.of("letterSpacing", 1.5)
    val context = scaledContext(densityDpi = 320, fontScale = 2f)

    assertEquals(6f, StyleParser(context, true, 0f).parseLetterSpacing(map), 0.001f)
    assertEquals(4.5f, StyleParser(context, true, 1.5f).parseLetterSpacing(map), 0.001f)
    assertEquals(3f, StyleParser(context, false, 0f).parseLetterSpacing(map), 0.001f)
  }

  @Test
  fun aZeroLineHeightKeepsTheNaturalHeightInExactMode() {
    assertEquals(50, chosenHeight(LineHeightSpan(0f, exact = true)))
  }

  private fun chosenHeight(span: LineHeightSpan): Int {
    val fm =
      Paint.FontMetricsInt().apply {
        ascent = -40
        descent = 10
      }
    span.chooseHeight("x", 0, 1, 0, 0, fm)
    return fm.descent - fm.ascent
  }

  private data class NestedHeading(
    val mode: String,
    val lineHeight: Double,
    val headingMode: String,
    val inList: Int,
    val inQuote: Int,
    val inGithubQuote: Int,
  )

  private data class NestedBlocks(
    val quoteMode: String,
    val quoteLineHeight: Double,
    val listMode: String,
    val listLineHeight: Double,
    val listInQuote: Int,
    val quoteInList: Int,
    val listInGithubQuote: Int,
  )

  private fun quote(vararg children: MarkdownASTNode) = MarkdownASTNode(MarkdownASTNode.NodeType.Blockquote, children = children.toList())

  private fun renderGithubQuote(
    style: StyleConfig,
    vararg blocks: MarkdownASTNode,
  ): CharSequence {
    val renderer = Renderer().apply { configure(style, RuntimeEnvironment.getApplication()) }
    return BlockquoteTextRenderer(style.blockquoteStyle).render(renderer, blocks.toList(), null, null)
  }

  // A TextView draws a copy of the text it measured, whose spans can run in another order.
  private fun assertLineHeight(
    name: String,
    expected: Int,
    text: CharSequence,
  ) {
    for (copy in listOf(text, SpannableString(text))) {
      val layout = layout(copy)
      assertEquals("$name, ${copy.javaClass.simpleName}", expected, lineHeight(layout, textLines(layout).first()))
    }
  }

  private fun scaledContext(
    densityDpi: Int,
    fontScale: Float,
  ): Context {
    val application = RuntimeEnvironment.getApplication()
    val configuration = Configuration(application.resources.configuration)
    configuration.densityDpi = densityDpi
    configuration.fontScale = fontScale
    return application.createConfigurationContext(configuration)
  }

  // As TextLine measures a run: its metric affecting spans, in getSpans order.
  private fun paintAt(
    text: Spanned,
    word: String,
  ): TextPaint {
    val index = text.indexOf(word)
    assertTrue(word, index >= 0)
    val paint = TextPaint()
    text.getSpans(index, index + 1, MetricAffectingSpan::class.java).forEach { it.updateMeasureState(paint) }
    return paint
  }

  private fun headline(mode: String) =
    styleConfig(
      elements = mapOf("h1" to mapOf("fontSize" to 40.0, "lineHeight" to HEADLINE_LINE_HEIGHT.toDouble(), "lineHeightMode" to mode)),
    )

  private fun letterSpacingAt(
    text: Spanned,
    word: String,
  ): Float {
    val index = text.indexOf(word)
    val spans = text.getSpans(index, index + 1, TextSpan::class.java)
    assertTrue(word, spans.isNotEmpty())
    val paint = TextPaint()
    spans.forEach { it.updateMeasureState(paint) }
    return paint.letterSpacing
  }

  // As MeasurementStore lays text out.
  private fun layout(text: CharSequence): Layout {
    prepareWidthAwareSpans(text, WIDTH)
    return StaticLayout.Builder
      .obtain(text, 0, text.length, TextPaint(), WIDTH)
      .setIncludePad(false)
      .build()
  }

  private fun textLines(layout: Layout): List<Int> = (0 until layout.lineCount).filter { lineText(layout, it).isNotEmpty() }

  private fun lineHeight(
    layout: Layout,
    line: Int,
  ): Int = layout.getLineBottom(line) - layout.getLineTop(line)

  private fun lineText(
    layout: Layout,
    line: Int,
  ): String =
    layout.text
      .subSequence(layout.getLineStart(line), layout.getLineEnd(line))
      .toString()
      .trim()

  private companion object {
    const val WIDTH = 200
    const val HEADLINE = "Display headlines sit on a tight grid"
    const val HEADLINE_LINE_HEIGHT = 40
    const val IMAGE_HEIGHT = 100

    // The height of a 20 px line without a line height.
    const val NATURAL = 24
  }
}
