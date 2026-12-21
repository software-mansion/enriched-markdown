package com.swmansion.enriched.markdown.input

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Typeface
import android.graphics.drawable.ColorDrawable
import android.text.SpanWatcher
import android.text.Spannable
import android.text.SpannableStringBuilder
import android.text.TextPaint
import android.text.style.CharacterStyle
import android.view.KeyEvent
import android.view.View.MeasureSpec
import android.view.ViewGroup
import android.view.inputmethod.EditorInfo
import com.facebook.react.bridge.JavaOnlyMap
import com.facebook.react.common.ReactConstants
import com.facebook.react.uimanager.DisplayMetricsHolder
import com.facebook.react.uimanager.events.Event
import com.swmansion.enriched.markdown.input.editing.MarkdownShortcutsConfig
import com.swmansion.enriched.markdown.input.editing.ZWSP
import com.swmansion.enriched.markdown.input.events.OnChangeStateEvent
import com.swmansion.enriched.markdown.input.formatting.InputFormatter
import com.swmansion.enriched.markdown.input.formatting.InputParser
import com.swmansion.enriched.markdown.input.formatting.MarkdownSerializer
import com.swmansion.enriched.markdown.input.layout.InputCaretDrawable
import com.swmansion.enriched.markdown.input.model.AdmonitionKind
import com.swmansion.enriched.markdown.input.model.AdmonitionState
import com.swmansion.enriched.markdown.input.model.BlockRange
import com.swmansion.enriched.markdown.input.model.BlockType
import com.swmansion.enriched.markdown.input.model.FormattingRange
import com.swmansion.enriched.markdown.input.model.InputAdmonitionStyle
import com.swmansion.enriched.markdown.input.model.InputFormatterStyle
import com.swmansion.enriched.markdown.input.model.InputHeadingStyle
import com.swmansion.enriched.markdown.input.model.StyleType
import com.swmansion.enriched.markdown.input.spans.InputAdmonitionSpan
import com.swmansion.enriched.markdown.input.spans.InputBlockquoteSpan
import com.swmansion.enriched.markdown.input.spans.InputRelayoutSpan
import com.swmansion.enriched.markdown.test.EventRecordingContext
import com.swmansion.enriched.markdown.utils.input.MarkdownStyleParser
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import java.util.function.Consumer

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class AdmonitionInputTest {
  private val context: Context =
    RuntimeEnvironment.getApplication().also { DisplayMetricsHolder.initDisplayMetricsIfNotInitialized(it) }
  private val states = mutableListOf<AdmonitionState>()
  private val recordState = Consumer<Event<*>> { event -> (event as? OnChangeStateEvent)?.let { states += it.admonition } }
  private val view =
    EnrichedMarkdownTextInputView(EventRecordingContext.create(context, recordState)).apply {
      id = 1
      setFontSizeFromProps(FONT_SIZE)
      setMarkdownStyleFromProps(style())
      setAdmonitionTitlesFromProps(TITLES)
      afterUpdateTransaction()
    }

  private fun type(text: String) {
    for (char in text) {
      view.text!!.insert(view.selectionStart, char.toString())
    }
  }

  private fun backspace() {
    view.onKeyDown(KeyEvent.KEYCODE_DEL, KeyEvent(KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_DEL))
  }

  private fun markdown(): String =
    MarkdownSerializer.serialize(
      view.text.toString(),
      view.allFormattingRangesForSerialization(),
      view.blockStore.allRanges,
    )

  private fun caretAt(word: String) = view.setSelection(view.text.toString().indexOf(word))

  private fun blocks() = view.blockStore.allRanges.map { it.type to it.level }

  private fun admonitionSpans(): List<InputAdmonitionSpan> {
    val text = view.text!!
    return text.getSpans(0, text.length, InputAdmonitionSpan::class.java).sortedBy { text.getSpanStart(it) }
  }

  private fun headers() = admonitionSpans().map { it.kind to it.startsRun }

  private fun layOut() {
    view.includeFontPadding = false
    view.layoutParams = ViewGroup.LayoutParams(VIEW_WIDTH, ViewGroup.LayoutParams.WRAP_CONTENT)
    view.measure(
      MeasureSpec.makeMeasureSpec(VIEW_WIDTH, MeasureSpec.EXACTLY),
      MeasureSpec.makeMeasureSpec(0, MeasureSpec.UNSPECIFIED),
    )
    view.layout(0, 0, VIEW_WIDTH, view.measuredHeight)
  }

  private fun lineHeights(): List<Int> {
    layOut()
    val layout = view.layout!!
    return (0 until layout.lineCount).map { layout.getLineBottom(it) - layout.getLineTop(it) }
  }

  @Test
  fun loadsAndWritesBackAnAdmonition() {
    view.setValueFromJS("> [!NOTE]\n> a\n> b")

    assertEquals("a\nb", view.text.toString())
    assertEquals(List(2) { BlockType.ADMONITION to NOTE }, blocks())
    assertEquals("> [!NOTE]\n> a\n> b", markdown())
  }

  @Test
  fun carriesEveryKindAcrossTheBoundary() {
    for (kind in AdmonitionKind.entries) {
      val markdown = "> [!${kind.name}]\n> a\n>\n> b"
      val parsed = InputParser.parseToPlainTextAndRanges(markdown)

      assertEquals("a\n$ZWSP\nb", parsed.plainText)
      assertEquals(List(3) { BlockType.ADMONITION to kind.ordinal }, parsed.blockRanges.map { it.type to it.level })
      assertEquals(markdown, MarkdownSerializer.serialize(parsed.plainText, parsed.formattingRanges, parsed.blockRanges))
    }
  }

  @Test
  fun keepsTwoAdjacentAdmonitionsOfDifferentKindsApart() {
    val markdown = "> [!NOTE]\n> a\n\n> [!TIP]\n> b\n> c"
    view.setValueFromJS(markdown)

    assertEquals("a\nb\nc", view.text.toString())
    assertEquals(listOf(BlockType.ADMONITION to NOTE, BlockType.ADMONITION to TIP, BlockType.ADMONITION to TIP), blocks())
    assertEquals(
      listOf(AdmonitionKind.NOTE to true, AdmonitionKind.TIP to true, AdmonitionKind.TIP to false),
      headers(),
    )
    assertEquals(markdown, markdown())
  }

  @Test
  fun togglesAnAdmonitionOnSwitchesItsKindAndTogglesItOff() {
    type("a")

    view.toggleAdmonition("tip")
    assertEquals("> [!TIP]\n> a", markdown())

    view.toggleAdmonition("warning")
    assertEquals("> [!WARNING]\n> a", markdown())

    view.toggleAdmonition("warning")
    assertEquals("a", markdown())
    assertTrue(view.blockStore.allRanges.isEmpty())
  }

  @Test
  fun readsAnUnknownTypeAsANote() {
    type("a")

    view.toggleAdmonition("danger")

    assertEquals("> [!NOTE]\n> a", markdown())
  }

  @Test
  fun turnsEverySelectedLineIntoTheAdmonitionAndBack() {
    view.setValueFromJS("a\nb\nc")
    view.setSelection(0, 3)

    view.toggleAdmonition("important")
    assertEquals("> [!IMPORTANT]\n> a\n> b\n\nc", markdown())

    view.setSelection(0, 5)
    view.toggleAdmonition("important")
    assertEquals("a\nb\nc", markdown())
  }

  @Test
  fun letsTheFirstSelectedLineDecideBetweenSettingAndClearing() {
    view.setValueFromJS("> [!NOTE]\n> a\n\n> [!TIP]\n> b\n\nc")
    view.setSelection(0, view.text!!.length)

    view.toggleAdmonition("tip")
    assertEquals(List(3) { BlockType.ADMONITION to TIP }, blocks())

    view.toggleAdmonition("tip")
    assertEquals("a\nb\nc", markdown())
  }

  @Test
  fun replacesAHeadingAListItemAQuoteAndCode() {
    view.setValueFromJS("# a\n- b\n\n> c\n```\nd\n```")
    assertEquals("a\nb\n\nc\nd", view.text.toString())
    view.setSelection(0, view.text!!.length)

    view.toggleAdmonition("caution")

    assertEquals(List(5) { BlockType.ADMONITION to CAUTION }, blocks())
    assertEquals("> [!CAUTION]\n> a\n> b\n>\n> c\n> d", markdown())
  }

  @Test
  fun becomesAPlainQuoteWhenTheQuoteIsToggled() {
    view.setValueFromJS("> [!NOTE]\n> a\n> b")
    view.setSelection(0, 3)

    view.toggleBlockquote()

    assertEquals("> a\n> b", markdown())
    assertTrue(admonitionSpans().isEmpty())
  }

  @Test
  fun reportsTheKindAtTheCaretAndNoQuote() {
    view.setValueFromJS("> [!NOTE]\n> a\n\n> [!CAUTION]\n> b\n\n> c\n\nd")

    caretAt("a")
    assertEquals(AdmonitionState(isActive = true, type = "note"), view.admonitionStateAtCursor())
    assertFalse(view.blockquoteAtCursor())

    caretAt("b")
    assertEquals(AdmonitionState(isActive = true, type = "caution"), view.admonitionStateAtCursor())

    caretAt("c")
    assertEquals(AdmonitionState(isActive = false, type = "note"), view.admonitionStateAtCursor())
    assertTrue(view.blockquoteAtCursor())

    caretAt("d")
    assertEquals(AdmonitionState(), view.admonitionStateAtCursor())
  }

  @Test
  fun emitsTheStateWhenTheAdmonitionOrOnlyItsKindChanges() {
    type("a")
    states.clear()

    view.toggleAdmonition("note")
    view.toggleAdmonition("tip")
    view.toggleAdmonition("tip")

    assertEquals(
      listOf(AdmonitionState(true, "note"), AdmonitionState(true, "tip"), AdmonitionState(false, "note")),
      states,
    )
  }

  @Test
  fun continuesWithTheSameKindOnReturnAndEndsOnAnEmptyLine() {
    view.toggleAdmonition("warning")
    type("a\nb")
    assertEquals("> [!WARNING]\n> a\n> b", markdown())

    type("\n")
    assertEquals("a\nb\n$ZWSP", view.text.toString())
    assertEquals(AdmonitionState(isActive = true, type = "warning"), view.admonitionStateAtCursor())

    type("\n")
    assertEquals("a\nb\n", view.text.toString())
    assertEquals(AdmonitionState(), view.admonitionStateAtCursor())
    assertEquals(List(2) { BlockType.ADMONITION to WARNING }, blocks())
  }

  @Test
  fun keepsTheKindOnBothPartsOfASplitLine() {
    view.setValueFromJS("> [!TIP]\n> ab")
    view.setSelection(1)

    type("\n")

    assertEquals("> [!TIP]\n> a\n> b", markdown())
    assertEquals(listOf(AdmonitionKind.TIP to true, AdmonitionKind.TIP to false), headers())
  }

  @Test
  fun turnsTheLineIntoAParagraphOnBackspaceAtItsStartWithoutJoiningIt() {
    view.setValueFromJS("> [!NOTE]\n> a\n> b\n> c")
    caretAt("b")

    backspace()

    assertEquals("a\nb\nc", view.text.toString())
    assertEquals(AdmonitionState(), view.admonitionStateAtCursor())
    assertEquals("> [!NOTE]\n> a\n\nb\n> [!NOTE]\n> c", markdown())
    assertEquals(listOf(AdmonitionKind.NOTE to true, AdmonitionKind.NOTE to true), headers())
  }

  @Test
  fun endsAnEmptyAdmonitionLineOnBackspace() {
    view.setValueFromJS("> [!NOTE]\n> a\n>")
    view.setSelection(view.text!!.length)
    assertEquals("a\n$ZWSP", view.text.toString())

    backspace()

    assertEquals("a\n", view.text.toString())
    assertEquals(listOf(BlockType.ADMONITION to NOTE), blocks())
  }

  @Test
  fun handlesASoftKeyboardDeleteLikeAQuoteLine() {
    fun deleteAtTheStartOfTheSecondLine(markdown: String): Pair<String, Int> {
      view.setValueFromJS(markdown)
      caretAt("b")
      view.onCreateInputConnection(EditorInfo())!!.deleteSurroundingText(1, 0)
      return view.text.toString() to view.blockStore.allRanges.size
    }

    assertEquals(deleteAtTheStartOfTheSecondLine("> a\n> b"), deleteAtTheStartOfTheSecondLine("> [!NOTE]\n> a\n> b"))
  }

  @Test
  fun turnsAMarkerOnAQuoteLineIntoAnAdmonition() {
    view.markdownShortcuts = MarkdownShortcutsConfig(blockquote = true, admonition = true)

    type("> [!note] x")

    assertEquals("x", view.text.toString())
    assertEquals(1, view.selectionStart)
    assertEquals("> [!NOTE]\n> x", markdown())
  }

  @Test
  fun turnsAQuoteMarkAndAMarkerOnAParagraphIntoAnAdmonition() {
    view.markdownShortcuts = MarkdownShortcutsConfig(admonition = true)

    type(">[!Tip] x\n")
    view.toggleAdmonition("tip")
    type("> [!CAUTION] y")

    assertEquals("> [!TIP]\n> x\n\n> [!CAUTION]\n> y", markdown())
  }

  @Test
  fun changesOnlyTheCaretLineAndKeepsTheTextAfterTheCaret() {
    view.markdownShortcuts = MarkdownShortcutsConfig(admonition = true)
    view.setValueFromJS("> a\n> b\n> c")
    caretAt("b")

    type("[!WARNING] ")

    assertEquals("a\nb\nc", view.text.toString())
    assertEquals(2, view.selectionStart)
    assertEquals(
      listOf(BlockType.BLOCKQUOTE to 0, BlockType.ADMONITION to WARNING, BlockType.BLOCKQUOTE to 0),
      blocks(),
    )
  }

  @Test
  fun leavesMarkersAsTextWithTheShortcutOff() {
    view.markdownShortcuts = MarkdownShortcutsConfig(blockquote = true)

    type("> [!NOTE] x")

    assertEquals("[!NOTE] x", view.text.toString())
    assertEquals(listOf(BlockType.BLOCKQUOTE to 0), blocks())
  }

  @Test
  fun leavesOtherWordsAndMarkersInsideALineAsText() {
    view.markdownShortcuts = MarkdownShortcutsConfig(blockquote = true, admonition = true)

    type("> [!OTHER] x [!NOTE] y\n")
    view.toggleBlockquote()
    type("[!NOTE] z")

    assertEquals("[!OTHER] x [!NOTE] y\n[!NOTE] z", view.text.toString())
    assertEquals(listOf(BlockType.BLOCKQUOTE to 0), blocks())
  }

  @Test
  fun leavesAMarkerOnAHeadingOrAListItemAsText() {
    view.markdownShortcuts = MarkdownShortcutsConfig(admonition = true)
    view.setValueFromJS("# a\n- b")

    view.setSelection(0)
    type("[!NOTE] ")
    caretAt("b")
    type("[!NOTE] ")

    assertEquals("[!NOTE] a\n[!NOTE] b", view.text.toString())
    assertEquals(listOf(BlockType.HEADING_1 to 1, BlockType.UNORDERED_LIST_ITEM to 0), blocks())
  }

  @Test
  fun addsTheHeaderSpaceToTheFirstLineOfARunOnly() {
    view.setValueFromJS("> [!NOTE]\n> a\n> b\n\n> [!TIP]\n> c\n\nd")

    val heights = lineHeights()

    assertEquals(heights[3], heights[1])
    assertEquals(heights[1] + HEADER_HEIGHT, heights[0])
    assertEquals(heights[1] + HEADER_HEIGHT, heights[2])
  }

  @Test
  fun movesTheHeaderSpaceWhenTheFirstLineLeavesTheRun() {
    view.setValueFromJS("> [!NOTE]\n> a\n> b")
    val before = lineHeights()
    view.setSelection(0)

    backspace()

    assertEquals(listOf(AdmonitionKind.NOTE to true), headers())
    assertEquals(before.reversed(), lineHeights())
  }

  @Test
  fun movesTheHeaderSpaceWhenTheFirstLineIsDeleted() {
    view.setValueFromJS("> [!NOTE]\n> a\n> b")
    val before = lineHeights()

    view.text!!.delete(0, 2)

    assertEquals("b", view.text.toString())
    assertEquals(listOf(AdmonitionKind.NOTE to true), headers())
    assertEquals(listOf(before[0]), lineHeights())
  }

  @Test
  fun dropsTheSecondHeaderWhenTheLineBetweenTwoRunsOfOneKindIsDeleted() {
    view.setValueFromJS("> [!NOTE]\n> a\n\nx\n> [!NOTE]\n> b")
    assertEquals(listOf(AdmonitionKind.NOTE to true, AdmonitionKind.NOTE to true), headers())
    val before = lineHeights()

    view.text!!.delete(2, 4)

    assertEquals("a\nb", view.text.toString())
    assertEquals(listOf(AdmonitionKind.NOTE to true, AdmonitionKind.NOTE to false), headers())
    assertEquals(listOf(before[0], before[1]), lineHeights())
  }

  @Test
  fun startsANewRunWhereTheKindChanges() {
    view.setValueFromJS("> [!NOTE]\n> a\n> b\n> c")
    caretAt("b")

    view.toggleAdmonition("tip")

    assertEquals(
      listOf(AdmonitionKind.NOTE to true, AdmonitionKind.TIP to true, AdmonitionKind.NOTE to true),
      headers(),
    )

    view.toggleAdmonition("note")
    assertEquals(
      listOf(AdmonitionKind.NOTE to true, AdmonitionKind.NOTE to false, AdmonitionKind.NOTE to false),
      headers(),
    )
  }

  @Test
  fun keepsTheHeaderOnTheFirstLineWhileTypingOnALaterLine() {
    view.setValueFromJS("> [!NOTE]\n> a\n> b")
    view.setSelection(view.text!!.length)

    type("cd")

    assertEquals(listOf(AdmonitionKind.NOTE to true, AdmonitionKind.NOTE to false), headers())
  }

  @Test
  fun measuresTheHeaderSpace() {
    val formatter = InputFormatter(1f)
    formatter.updateStyle(style())
    val text = SpannableStringBuilder("a\nb")
    val blocks = listOf(BlockRange(BlockType.ADMONITION, 0, 1, TIP), BlockRange(BlockType.ADMONITION, 2, 3, TIP))

    formatter.measuring(TextPaint(), 300).applyBlockFormatting(text, blocks)

    val spans = text.getSpans(0, text.length, InputAdmonitionSpan::class.java).sortedBy { text.getSpanStart(it) }
    assertEquals(listOf(true, false), spans.map { it.startsRun })
  }

  @Test
  fun laysOutTheTextBelowAHeaderThatAppearsOrGoes() {
    val formatter = InputFormatter(1f)
    formatter.updateStyle(style())
    val text = SpannableStringBuilder("a\nb\nc\nd")
    val laidOutFrom = mutableListOf<Int>()
    val watcher =
      object : SpanWatcher {
        override fun onSpanAdded(
          text: Spannable,
          what: Any,
          start: Int,
          end: Int,
        ) {
          if (what is InputRelayoutSpan) laidOutFrom += start
        }

        override fun onSpanRemoved(
          text: Spannable,
          what: Any,
          start: Int,
          end: Int,
        ) = Unit

        override fun onSpanChanged(
          text: Spannable,
          what: Any,
          ostart: Int,
          oend: Int,
          nstart: Int,
          nend: Int,
        ) = Unit
      }
    text.setSpan(watcher, 0, text.length, Spannable.SPAN_INCLUSIVE_INCLUSIVE)

    fun blocks(vararg kinds: Int) = kinds.mapIndexed { line, kind -> BlockRange(BlockType.ADMONITION, line * 2, line * 2 + 1, kind) }

    formatter.applyBlockFormatting(text, blocks(NOTE, NOTE, NOTE))
    formatter.applyBlockFormatting(text, blocks(NOTE, NOTE, NOTE))
    assertEquals(listOf(0), laidOutFrom)

    formatter.applyBlockFormatting(text, blocks(NOTE, NOTE, TIP))
    formatter.applyBlockFormatting(text, blocks(NOTE, TIP, TIP))
    formatter.applyBlockFormatting(text, blocks(NOTE, TIP, TIP), 2, 3)
    assertEquals(listOf(0, 4, 2), laidOutFrom)
    assertTrue(text.getSpans(0, text.length, InputRelayoutSpan::class.java).isEmpty())
  }

  @Test
  fun keepsTheCaretOutOfTheHeader() {
    view.setValueFromJS("> [!NOTE]\n> ab\n> c\n\n> d")
    layOut()

    assertEquals(HEADER_HEIGHT, view.caretTopInset(0))
    assertEquals(HEADER_HEIGHT, view.caretTopInset(2))
    assertEquals(0, view.caretTopInset(3))
    assertEquals(0, view.caretTopInset(5))
  }

  @Test
  fun drawsTheCaretBelowTheInset() {
    val caret = ColorDrawable(0)
    val drawable = InputCaretDrawable(caret) { 32 }
    drawable.setBounds(4, 10, 6, 70)

    drawable.draw(RecordingCanvas())

    assertEquals(listOf(4, 42, 6, 70), caret.bounds.run { listOf(left, top, right, bottom) })
  }

  @Test
  fun raisesOnlyTheFirstLineOfARun() {
    val text = SpannableStringBuilder("a long line")
    val first = span(startsRun = true)
    val later = span(startsRun = false)
    text.setSpan(first, 0, text.length, 0)
    text.setSpan(later, 0, text.length, 0)

    fun metricsOf(
      span: InputAdmonitionSpan,
      start: Int,
    ): List<Int> {
      val metrics =
        Paint.FontMetricsInt().apply {
          top = -12
          ascent = -10
          descent = 3
          bottom = 4
        }
      span.chooseHeight(text, start, start + 1, 0, 0, metrics)
      return listOf(metrics.top, metrics.ascent, metrics.descent, metrics.bottom)
    }

    assertEquals(HEADER_HEIGHT, first.headerHeightPx)
    assertEquals(listOf(-12 - HEADER_HEIGHT, -10 - HEADER_HEIGHT, 3, 4), metricsOf(first, 0))
    assertEquals(listOf(-12, -10, 3, 4), metricsOf(first, 7))
    assertEquals(listOf(-12, -10, 3, 4), metricsOf(later, 0))
  }

  @Test
  fun takesTheHeaderSpaceBackFromTheNextVisualLine() {
    val text = SpannableStringBuilder("a long line that wraps")
    val span = span(startsRun = true)
    text.setSpan(span, 0, text.length, 0)
    val metrics =
      Paint.FontMetricsInt().apply {
        top = -12
        ascent = -10
        descent = 3
        bottom = 4
      }

    span.chooseHeight(text, 0, 7, 0, 0, metrics)
    span.chooseHeight(text, 7, 12, 0, 0, metrics)
    assertEquals(listOf(-12, -10, 3, 4), metrics.run { listOf(top, ascent, descent, bottom) })

    span.chooseHeight(text, 12, 17, 0, 0, metrics)
    assertEquals(listOf(-12, -10, 3, 4), metrics.run { listOf(top, ascent, descent, bottom) })
  }

  @Test
  fun drawsTheBarInTheKindColorAndIndentsLikeAQuote() {
    val canvas = RecordingCanvas()
    val span = span(startsRun = false)

    span.drawOn(canvas, SpannableStringBuilder("a").apply { setSpan(span, 0, 1, 0) })

    assertEquals(BORDER_WIDTH + GAP_WIDTH, span.getLeadingMargin(true))
    assertEquals(listOf(DrawnRect(0f, 0f, BORDER_WIDTH.toFloat(), LINE_BOTTOM.toFloat(), KIND_COLOR)), canvas.rects)
    assertTrue(canvas.paths.isEmpty())
    assertTrue(canvas.texts.isEmpty())
  }

  @Test
  fun drawsTheIconAndTheBoldTitleAboveTheFirstLine() {
    val canvas = RecordingCanvas()
    val span = span(startsRun = true)
    val text = SpannableStringBuilder("a long line").apply { setSpan(span, 0, length, 0) }

    span.drawOn(canvas, text, start = 7)
    assertTrue(canvas.paths.isEmpty())

    span.drawOn(canvas, text)

    val textStart = (BORDER_WIDTH + GAP_WIDTH).toFloat()
    val icon = canvas.paths.single()
    assertEquals(KIND_COLOR, icon.color)
    assertEquals(textStart to (HEADER_LINE_HEIGHT - ICON_SIDE) / 2f, icon.left to icon.top)
    assertEquals(ICON_SIDE / 16f, icon.scale, 0.001f)

    val title = canvas.texts.single()
    assertEquals("Tip", title.text)
    assertEquals(textStart + ICON_SIDE + TITLE_GAP, title.x, 0.001f)
    assertEquals(KIND_COLOR, title.color)
    assertEquals(FONT_SIZE, title.textSize)
    assertTrue(title.bold)
  }

  @Test
  fun mirrorsTheHeaderOnARightToLeftLine() {
    val canvas = RecordingCanvas()
    val span = span(startsRun = true)
    val text = SpannableStringBuilder("a").apply { setSpan(span, 0, 1, 0) }

    span.drawOn(canvas, text, x = VIEW_WIDTH, dir = -1)

    val textStart = (VIEW_WIDTH - BORDER_WIDTH - GAP_WIDTH).toFloat()
    val bar = canvas.rects.single()
    assertEquals((VIEW_WIDTH - BORDER_WIDTH).toFloat() to VIEW_WIDTH.toFloat(), bar.left to bar.right)
    assertEquals(textStart - ICON_SIDE, canvas.paths.single().left)
    val title = canvas.texts.single()
    assertEquals(textStart - ICON_SIDE - TITLE_GAP, title.x + title.width, 0.001f)
  }

  @Test
  fun drawsOnlyTheIconWithoutATitle() {
    val canvas = RecordingCanvas()
    val span = span(startsRun = true, title = "")

    span.drawOn(canvas, SpannableStringBuilder("a").apply { setSpan(span, 0, 1, 0) })

    assertEquals(1, canvas.paths.size)
    assertTrue(canvas.texts.isEmpty())
  }

  @Test
  fun cutsALongTitleAtItsEnd() {
    val canvas = RecordingCanvas()
    val longTitle = "A very long title ".repeat(20)
    val span = span(startsRun = true, title = longTitle)

    span.drawOn(canvas, SpannableStringBuilder("a").apply { setSpan(span, 0, 1, 0) })

    val title = canvas.texts.single()
    assertTrue(title.text.length < longTitle.length)
    assertTrue(title.x + title.width <= VIEW_WIDTH)
  }

  @Test
  fun fillsTheWholeRunOnlyWithABackgroundColor() {
    view.setValueFromJS("> [!TIP]\n> a\n> b\n\n> [!NOTE]\n> c\n\nd")
    layOut()
    val layout = view.layout!!

    val plain = RecordingCanvas()
    view.draw(plain)
    assertTrue(plain.rects.none { it.color == BACKGROUND_COLOR })

    view.setMarkdownStyleFromProps(style(tipBackgroundColor = BACKGROUND_COLOR))
    view.afterUpdateTransaction()
    layOut()
    val filled = RecordingCanvas()
    view.draw(filled)

    val width = VIEW_WIDTH.toFloat()
    assertEquals(
      listOf(
        DrawnRect(0f, 0f, width, layout.getLineBottom(0).toFloat(), BACKGROUND_COLOR),
        DrawnRect(0f, layout.getLineTop(1).toFloat(), width, layout.getLineBottom(1).toFloat(), BACKGROUND_COLOR),
      ),
      filled.rects.filter { it.color == BACKGROUND_COLOR },
    )
    assertEquals(BACKGROUND_COLOR, filled.rects.first().color)
  }

  @Test
  fun drawsBodyTextInTheQuoteColorAndLeavesLinksTheirs() {
    val formatter = InputFormatter(1f)
    formatter.updateStyle(style())
    val text = SpannableStringBuilder("a link")
    formatter.applyFormatting(text, listOf(FormattingRange(StyleType.LINK, 2, 6, "https://x.dev")))
    formatter.applyBlockFormatting(text, listOf(BlockRange(BlockType.ADMONITION, 0, 6, CAUTION)))

    fun colorAt(index: Int) =
      TextPaint().apply { text.getSpans(index, index + 1, CharacterStyle::class.java).forEach { it.updateDrawState(this) } }.color

    assertEquals(QUOTE_COLOR, colorAt(0))
    assertEquals(LINK_COLOR, colorAt(3))
  }

  @Test
  fun restylesTheTextWhenTheColorsOrTheTitlesChange() {
    view.setValueFromJS("> [!TIP]\n> a")
    val before = admonitionSpans().single()
    assertEquals("Tip" to KIND_COLOR, before.drawnTitle())

    view.setAdmonitionTitlesFromProps(listOf("Note", "Hint", "Important", "Warning", "Caution"))
    view.afterUpdateTransaction()
    assertEquals("Hint" to KIND_COLOR, admonitionSpans().single().drawnTitle())

    view.setMarkdownStyleFromProps(style(tipColor = BACKGROUND_COLOR))
    view.afterUpdateTransaction()
    assertEquals("Hint" to BACKGROUND_COLOR, admonitionSpans().single().drawnTitle())
  }

  @Test
  fun readsTheColorsOfEveryKind() {
    val admonitions = JavaOnlyMap()
    for (kind in AdmonitionKind.entries) {
      admonitions.putMap(
        kind.jsName,
        JavaOnlyMap.of("color", (KIND_COLOR + kind.ordinal).toDouble(), "backgroundColor", kind.ordinal.toDouble()),
      )
    }
    val parsed =
      MarkdownStyleParser.parse(
        JavaOnlyMap.of(
          "link",
          JavaOnlyMap.of("color", 1.0, "underline", true, "backgroundColor", 0.0),
          "spoiler",
          JavaOnlyMap.of("color", 1.0, "backgroundColor", 0.0),
          "blockquote",
          JavaOnlyMap.of("borderColor", 7.0, "admonitions", admonitions),
        ),
        context.assets,
      )

    assertEquals(AdmonitionKind.entries.map { InputAdmonitionStyle(KIND_COLOR + it.ordinal, it.ordinal) }, parsed.admonitions)
    assertEquals(InputAdmonitionStyle(KIND_COLOR + WARNING, WARNING), parsed.admonitionStyle(AdmonitionKind.WARNING))
  }

  @Test
  fun readsAMarkerInAnyCase() {
    assertEquals(AdmonitionKind.NOTE, AdmonitionKind.fromMarker("[!NOTE]"))
    assertEquals(AdmonitionKind.IMPORTANT, AdmonitionKind.fromMarker("[!Important]"))
    assertEquals(AdmonitionKind.CAUTION, AdmonitionKind.fromMarker("[!caution]"))
    assertEquals(null, AdmonitionKind.fromMarker("[!NOTE"))
    assertEquals(null, AdmonitionKind.fromMarker("[NOTE]"))
    assertEquals(null, AdmonitionKind.fromMarker("[!NOTES]"))
    assertEquals(null, AdmonitionKind.fromMarker("[!]"))
  }

  private fun InputAdmonitionSpan.drawnTitle(): Pair<String, Int> {
    val canvas = RecordingCanvas()
    drawOn(canvas, view.text!!)
    return canvas.texts.single().let { it.text to it.color }
  }

  private fun InputBlockquoteSpan.drawOn(
    canvas: Canvas,
    text: CharSequence,
    x: Int = 0,
    dir: Int = 1,
    start: Int = 0,
  ) = drawLeadingMargin(canvas, textPaint(), x, dir, 0, 20, LINE_BOTTOM, text, start, start + 1, start == 0, null)

  private fun textPaint() =
    TextPaint().apply {
      color = QUOTE_COLOR
      textSize = FONT_SIZE
    }

  private fun span(
    startsRun: Boolean,
    title: String = "Tip",
  ) = InputAdmonitionSpan(
    AdmonitionKind.TIP,
    InputAdmonitionStyle(KIND_COLOR, 0),
    BORDER_WIDTH,
    GAP_WIDTH,
    QUOTE_COLOR,
    title,
    FONT_SIZE,
    startsRun,
  )

  private fun style(
    tipColor: Int = KIND_COLOR,
    tipBackgroundColor: Int = 0,
  ) = InputFormatterStyle(
    boldColor = null,
    italicColor = null,
    linkColor = LINK_COLOR,
    linkUnderline = true,
    linkBackgroundColor = 0,
    linkVariants = emptyList(),
    spoilerColor = 0,
    spoilerBackgroundColor = 0,
    headings = List(6) { InputHeadingStyle(null, ReactConstants.UNSET, null) },
    blockquoteBorderColor = 0xFFD1D5DB.toInt(),
    blockquoteBorderWidth = BORDER_WIDTH.toFloat(),
    blockquoteGapWidth = GAP_WIDTH.toFloat(),
    blockquoteColor = QUOTE_COLOR,
    admonitions =
      AdmonitionKind.entries.map {
        if (it == AdmonitionKind.TIP) InputAdmonitionStyle(tipColor, tipBackgroundColor) else InputAdmonitionStyle(KIND_COLOR, 0)
      },
  )

  private data class DrawnRect(
    val left: Float,
    val top: Float,
    val right: Float,
    val bottom: Float,
    val color: Int,
  )

  private data class DrawnPath(
    val left: Float,
    val top: Float,
    val scale: Float,
    val color: Int,
  )

  private data class DrawnText(
    val text: String,
    val x: Float,
    val width: Float,
    val color: Int,
    val textSize: Float,
    val bold: Boolean,
  )

  private class RecordingCanvas : Canvas(Bitmap.createBitmap(VIEW_WIDTH, 1, Bitmap.Config.ARGB_8888)) {
    val rects = mutableListOf<DrawnRect>()
    val paths = mutableListOf<DrawnPath>()
    val texts = mutableListOf<DrawnText>()
    private var left = 0f
    private var top = 0f
    private var scale = 1f

    override fun translate(
      dx: Float,
      dy: Float,
    ) {
      left += dx
      top += dy
    }

    override fun scale(
      sx: Float,
      sy: Float,
    ) {
      scale *= sx
    }

    override fun drawRect(
      left: Float,
      top: Float,
      right: Float,
      bottom: Float,
      paint: Paint,
    ) {
      rects += DrawnRect(left, top, right, bottom, paint.color)
    }

    override fun drawPath(
      path: Path,
      paint: Paint,
    ) {
      paths += DrawnPath(left, top, scale, paint.color)
    }

    override fun drawText(
      text: CharSequence,
      start: Int,
      end: Int,
      x: Float,
      y: Float,
      paint: Paint,
    ) {
      val drawn = text.subSequence(start, end).toString()
      texts += DrawnText(drawn, x, paint.measureText(drawn), paint.color, paint.textSize, paint.typeface?.style == Typeface.BOLD)
    }
  }

  companion object {
    private const val FONT_SIZE = 20f
    private const val ICON_SIDE = 20
    private const val TITLE_GAP = 8
    private const val HEADER_LINE_HEIGHT = 24
    private const val HEADER_HEIGHT = 32
    private const val BORDER_WIDTH = 3
    private const val GAP_WIDTH = 16
    private const val VIEW_WIDTH = 300
    private const val LINE_BOTTOM = 60
    private const val NOTE = 0
    private const val TIP = 1
    private const val WARNING = 3
    private const val CAUTION = 4
    private val TITLES = listOf("Note", "Tip", "Important", "Warning", "Caution")
    private const val KIND_COLOR = 0xFF1A7F37.toInt()
    private const val BACKGROUND_COLOR = 0xFFDDF4FF.toInt()
    private const val QUOTE_COLOR = 0xFF4B5563.toInt()
    private const val LINK_COLOR = 0xFF2563EB.toInt()
  }
}
