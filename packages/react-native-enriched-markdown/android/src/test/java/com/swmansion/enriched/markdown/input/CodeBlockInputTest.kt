package com.swmansion.enriched.markdown.input

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.graphics.Paint
import android.graphics.Typeface
import android.text.SpannableStringBuilder
import android.text.TextPaint
import android.view.KeyEvent
import android.view.inputmethod.EditorInfo
import com.facebook.react.common.ReactConstants
import com.swmansion.enriched.markdown.input.autolink.AutoDetectedLinkMarkerSpan
import com.swmansion.enriched.markdown.input.editing.MarkdownShortcutsConfig
import com.swmansion.enriched.markdown.input.editing.ZWSP
import com.swmansion.enriched.markdown.input.formatting.InputFormatter
import com.swmansion.enriched.markdown.input.formatting.MarkdownSerializer
import com.swmansion.enriched.markdown.input.model.BlockRange
import com.swmansion.enriched.markdown.input.model.BlockType
import com.swmansion.enriched.markdown.input.model.CodeBlockState
import com.swmansion.enriched.markdown.input.model.IMAGE_PLACEHOLDER
import com.swmansion.enriched.markdown.input.model.InputFormatterStyle
import com.swmansion.enriched.markdown.input.model.InputHeadingStyle
import com.swmansion.enriched.markdown.input.model.StyleType
import com.swmansion.enriched.markdown.input.spans.InputCodeBlockSpan
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class CodeBlockInputTest {
  private val context: Context = RuntimeEnvironment.getApplication()
  private val view = EnrichedMarkdownTextInputView(context)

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

  private fun blockTypes() = view.blockStore.allRanges.map { it.type }

  @Test
  fun togglesACodeBlockAndReportsIt() {
    type("a")

    view.toggleCodeBlock()
    assertTrue(view.codeBlockAtCursor())
    assertEquals("```\na\n```", markdown())

    view.toggleCodeBlock()
    assertFalse(view.codeBlockAtCursor())
    assertEquals("a", markdown())
  }

  @Test
  fun turnsEverySelectedLineIntoCodeAndBack() {
    view.setValueFromJS("a\nb\nc")
    view.setSelection(0, 3)

    view.toggleCodeBlock()
    assertEquals("```\na\nb\n```\nc", markdown())

    view.setSelection(2, 5)
    view.toggleCodeBlock()
    assertEquals("```\na\n```\nb\nc", markdown())
  }

  @Test
  fun replacesAHeadingAListItemAndAQuote() {
    view.setValueFromJS("# a\n- b\n\n> c")
    assertEquals("a\nb\n\nc", view.text.toString())
    view.setSelection(0, view.text!!.length)

    view.toggleCodeBlock()

    assertEquals(List(4) { BlockType.CODE_BLOCK }, blockTypes())
    assertEquals("```\na\nb\n\nc\n```", markdown())
  }

  @Test
  fun continuesOnReturnAndEndsOnAnEmptyLastLine() {
    view.toggleCodeBlock()
    type("a\nb")
    assertEquals("```\na\nb\n```", markdown())

    type("\n")
    assertEquals("a\nb\n$ZWSP", view.text.toString())
    assertTrue(view.codeBlockAtCursor())

    type("\n")
    assertEquals("a\nb\n", view.text.toString())
    assertFalse(view.codeBlockAtCursor())
    assertEquals(listOf(BlockType.CODE_BLOCK, BlockType.CODE_BLOCK), blockTypes())
  }

  @Test
  fun addsALineOnReturnOnAnEmptyLineInsideTheBlock() {
    view.setValueFromJS("```\na\n\nb\n```")
    assertEquals("a\n$ZWSP\nb", view.text.toString())
    view.setSelection(3)

    type("\n")

    assertTrue(view.codeBlockAtCursor())
    assertEquals(List(4) { BlockType.CODE_BLOCK }, blockTypes())
    assertEquals("```\na\n\n\nb\n```", markdown())
  }

  @Test
  fun turnsTheFirstLineIntoAParagraphOnBackspaceAtItsStart() {
    view.setValueFromJS("```\na\nb\n```")
    view.setSelection(0)

    backspace()

    assertFalse(view.codeBlockAtCursor())
    assertEquals("a\nb", view.text.toString())
    assertEquals(listOf(BlockType.CODE_BLOCK), blockTypes())
    assertEquals("a\n```\nb\n```", markdown())
  }

  @Test
  fun joinsLinesOnBackspaceAtTheStartOfALaterLine() {
    view.setValueFromJS("```\na\nb\n```")
    view.setSelection(2)

    backspace()

    assertEquals("ab", view.text.toString())
    assertEquals("```\nab\n```", markdown())
  }

  @Test
  fun removesAnEmptyLaterLineOnBackspace() {
    view.setValueFromJS("```\na\n\nb\n```")
    view.setSelection(3)

    backspace()

    assertEquals("a\nb", view.text.toString())
    assertEquals(1, view.selectionStart)
    assertEquals("```\na\nb\n```", markdown())
  }

  @Test
  fun keepsAnEmptiedLineAsCode() {
    view.toggleCodeBlock()
    type("a")

    view.text!!.delete(0, 1)

    assertEquals(ZWSP.toString(), view.text.toString())
    assertTrue(view.codeBlockAtCursor())
    assertEquals("```\n\n```", markdown())
  }

  @Test
  fun keepsTheLanguageThroughAReturn() {
    view.setValueFromJS("```js\na\n```")

    type("\nb")

    assertEquals(listOf("js", "js"), view.blockStore.allRanges.map { it.language })
    assertEquals("```js\na\nb\n```", markdown())
  }

  @Test
  fun keepsTheLanguageOfCodeLinesInsideAToggledSelection() {
    view.setValueFromJS("a\n```js\nb\n```")
    assertEquals("a\nb", view.text.toString())
    view.setSelection(0, 3)

    view.toggleCodeBlock()

    assertEquals("```js\na\nb\n```", markdown())
  }

  @Test
  fun dropsInlineStylesWhenALineBecomesCode() {
    view.setValueFromJS("**a** ![alt](u) [b](https://x.dev)")

    view.toggleCodeBlock()

    assertEquals(listOf(StyleType.IMAGE), view.formattingStore.allRanges.map { it.type })
    assertEquals("```\na ![alt](u) b\n```", markdown())
  }

  @Test
  fun ignoresInlineTogglesAndLinksOnACodeLine() {
    view.toggleCodeBlock()
    type("abc")

    view.toggleInlineStyle(StyleType.BOLD)
    assertTrue(view.pendingStyles.isEmpty())

    view.setSelection(0, 3)
    view.toggleInlineStyle(StyleType.BOLD)
    view.setLinkForRange("https://x.dev", 0, 3)

    assertTrue(view.formattingStore.allRanges.isEmpty())
    assertEquals("```\nabc\n```", markdown())
  }

  private fun styleBounds() = view.formattingStore.allRanges.map { Triple(it.type, it.start, it.end) }

  @Test
  fun togglesAStyleOnAndOffOnTheLinesOutsideTheBlock() {
    view.setValueFromJS("a\n```\nb\n```\nc")
    view.setSelection(0, 5)

    view.toggleInlineStyle(StyleType.BOLD)
    assertEquals(listOf(Triple(StyleType.BOLD, 0, 1), Triple(StyleType.BOLD, 4, 5)), styleBounds())
    assertEquals("**a**\n```\nb\n```\n**c**", markdown())

    view.toggleInlineStyle(StyleType.BOLD)
    assertTrue(view.formattingStore.allRanges.isEmpty())
  }

  @Test
  fun togglesAStyleOnAndOffWhenTheSelectionStartsOnACodeLine() {
    view.setValueFromJS("```\na\n```\nb")
    view.setSelection(0, 3)

    view.toggleInlineStyle(StyleType.BOLD)
    assertEquals(listOf(Triple(StyleType.BOLD, 2, 3)), styleBounds())

    view.toggleInlineStyle(StyleType.BOLD)
    assertTrue(view.formattingStore.allRanges.isEmpty())

    view.applyStyleToRange(StyleType.ITALIC, 0, 3)
    assertEquals(listOf(Triple(StyleType.ITALIC, 2, 3)), styleBounds())

    view.applyStyleToRange(StyleType.ITALIC, 0, 3)
    assertTrue(view.formattingStore.allRanges.isEmpty())
  }

  @Test
  fun dropsAPendingStyleOnceTheLineBecomesCode() {
    view.markdownShortcuts = MarkdownShortcutsConfig(codeBlock = true)
    view.toggleInlineStyle(StyleType.BOLD)

    type("``` a")

    assertTrue(view.pendingStyles.isEmpty())
    assertTrue(view.formattingStore.allRanges.isEmpty())
    assertEquals("```\na\n```", markdown())
  }

  @Test
  fun detectsLinksOnlyOutsideCodeLines() {
    type("www.example.com ")
    assertEquals(listOf(StyleType.LINK), view.allFormattingRangesForSerialization().map { it.type })

    view.toggleCodeBlock()
    assertTrue(view.allFormattingRangesForSerialization().isEmpty())

    type("www.example.org ")
    assertTrue(view.allFormattingRangesForSerialization().isEmpty())

    view.toggleCodeBlock()
    assertEquals(2, view.allFormattingRangesForSerialization().size)
  }

  @Test
  fun turnsThreeBackticksAndASpaceIntoACodeLine() {
    view.markdownShortcuts = MarkdownShortcutsConfig(codeBlock = true)

    type("``` code")

    assertTrue(view.codeBlockAtCursor())
    assertEquals("```\ncode\n```", markdown())
  }

  @Test
  fun takesTheLanguageAfterTheBackticks() {
    view.markdownShortcuts = MarkdownShortcutsConfig(codeBlock = true)

    type("```js code")

    assertEquals(CodeBlockState(isActive = true, language = "js"), view.codeBlockStateAtCursor())
    assertEquals("```js\ncode\n```", markdown())
  }

  @Test
  fun leavesInlineCodeInBackticksAsText() {
    view.markdownShortcuts = MarkdownShortcutsConfig(codeBlock = true)

    type("```js``` code")

    assertFalse(view.codeBlockAtCursor())
  }

  @Test
  fun setsTheLanguageOfTheWholeBlockFromAnyLine() {
    view.setValueFromJS("```\na\n\nb\n```\n\ntext")
    view.setSelection(3)

    view.setCodeBlockLanguage("js")

    assertEquals("```js\na\n\nb\n```\n\ntext", markdown())
    assertEquals("js", view.codeBlockStateAtCursor().language)

    view.setCodeBlockLanguage("")
    assertEquals("```\na\n\nb\n```\n\ntext", markdown())
  }

  @Test
  fun setsTheLanguageOfEveryBlockInTheSelection() {
    view.setValueFromJS("```\na\n```\n\ntext\n\n```py\nb\n```")
    view.setSelection(0, view.text!!.length)

    view.setCodeBlockLanguage("js")

    assertEquals("```js\na\n```\n\ntext\n\n```js\nb\n```", markdown())
  }

  @Test
  fun leavesTextOutsideCodeAloneWhenSettingALanguage() {
    view.setValueFromJS("text")

    view.setCodeBlockLanguage("js")

    assertEquals("text", markdown())
    assertEquals(CodeBlockState(), view.codeBlockStateAtCursor())
  }

  @Test
  fun leavesThreeBackticksAsTextWithTheShortcutOff() {
    view.markdownShortcuts = MarkdownShortcutsConfig(blockquote = true)

    type("``` code")

    assertFalse(view.codeBlockAtCursor())
    assertEquals("``` code", view.text.toString())
  }

  @Test
  fun pastesThePlainTextFlavorLiterallyIntoACodeLine() {
    view.setValueFromJS("```js\nab\n```")
    view.setSelection(1)
    val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
    clipboard.setPrimaryClip(MarkdownClipboard.newMarkdownClip("**x**\n\n- y", "**x**\n- y"))

    assertTrue(view.onTextContextMenuItem(android.R.id.paste))

    assertEquals("a**x**\n- yb", view.text.toString())
    assertTrue(view.formattingStore.allRanges.isEmpty())
    assertEquals(listOf("js", "js"), view.blockStore.allRanges.map { it.language })
    assertEquals(List(2) { BlockType.CODE_BLOCK }, blockTypes())
    assertEquals("```js\na**x**\n- yb\n```", markdown())
  }

  @Test
  fun pastesExternalTextLiterallyOverASelectionThatStartsOnACodeLine() {
    view.setValueFromJS("```js\nab\n```\ncd")
    view.setSelection(1, 4)
    val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
    clipboard.setPrimaryClip(ClipData.newPlainText("text", "# x\r\n> y"))

    assertTrue(view.onTextContextMenuItem(android.R.id.paste))

    assertEquals("a# x\n> yd", view.text.toString())
    assertEquals(List(2) { BlockType.CODE_BLOCK }, blockTypes())
    assertEquals("```js\na# x\n> yd\n```", markdown())

    view.setSelection(1)
    assertTrue(view.onTextContextMenuItem(android.R.id.pasteAsPlainText))

    assertEquals("a# x\n> y# x\n> yd", view.text.toString())
    assertEquals(List(3) { BlockType.CODE_BLOCK }, blockTypes())
  }

  @Test
  fun insertsTextLiterallyIntoACodeLineAndParsesItElsewhere() {
    view.setValueFromJS("```\na\n```\nb")
    view.setSelection(1)
    view.insertTextAtCursor("**x**")
    assertEquals("a**x**\nb", view.text.toString())

    view.setSelection(view.text!!.length)
    view.insertTextAtCursor("**y**")
    assertEquals("a**x**\nby", view.text.toString())
    assertEquals(listOf(StyleType.BOLD), view.formattingStore.allRanges.map { it.type })
  }

  @Test
  fun marksTheEndsOfARunAndPadsThem() {
    val formatter = InputFormatter(2f)
    formatter.updateStyle(style())
    val text = SpannableStringBuilder("a\nb\nc\n\nd")
    val blocks =
      listOf(
        BlockRange(BlockType.CODE_BLOCK, 0, 1),
        BlockRange(BlockType.CODE_BLOCK, 2, 3),
        BlockRange(BlockType.CODE_BLOCK, 4, 5),
        BlockRange(BlockType.CODE_BLOCK, 7, 8),
      )

    formatter.applyBlockFormatting(text, blocks)

    val spans = text.getSpans(0, text.length, InputCodeBlockSpan::class.java).sortedBy { text.getSpanStart(it) }
    assertEquals(
      listOf(true to false, false to false, false to true, true to true),
      spans.map { it.startsRun to it.endsRun },
    )
    assertEquals(PADDING * 2, spans[0].getLeadingMargin(true))

    fun metricsOf(
      span: InputCodeBlockSpan,
      start: Int,
      end: Int,
    ): List<Int> {
      val metrics =
        Paint.FontMetricsInt().apply {
          top = -12
          ascent = -10
          descent = 3
          bottom = 4
        }
      span.chooseHeight(text, start, end, 0, 0, metrics)
      return listOf(metrics.top, metrics.ascent, metrics.descent, metrics.bottom)
    }

    assertEquals(listOf(-32, -30, 3, 4), metricsOf(spans[0], 0, 2))
    assertEquals(listOf(-12, -10, 3, 4), metricsOf(spans[1], 2, 4))
    assertEquals(listOf(-12, -10, 23, 24), metricsOf(spans[2], 4, 6))
    assertEquals(listOf(-32, -30, 23, 24), metricsOf(spans[3], 7, 8))
  }

  @Test
  fun drawsCodeLinesWithTheCodeFontSizeAndColor() {
    val span = InputCodeBlockSpan(style(), 1f, startsRun = true, endsRun = true)
    val paint =
      TextPaint().apply {
        color = BASE_COLOR
        textSize = 30f
      }

    span.updateDrawState(paint)

    assertEquals(CODE_COLOR, paint.color)
    assertEquals(FONT_SIZE, paint.textSize)
    assertEquals(Typeface.MONOSPACE, paint.typeface)
  }

  @Test
  fun keepsAnImageOnACodeLine() {
    view.setValueFromJS("![alt](u)")

    view.toggleCodeBlock()

    assertEquals(IMAGE_PLACEHOLDER.toString(), view.text.toString())
    assertEquals("```\n![alt](u)\n```", markdown())
  }

  @Test
  fun dropsTheLinksOfALineJoinedOntoACodeLine() {
    view.toggleCodeBlock()
    type("x\n\n")
    type("www.a.com www.b.com ")
    assertEquals(2, autoLinkCount())
    view.setSelection(2)

    backspace()

    assertEquals("xwww.a.com www.b.com ", view.text.toString())
    assertEquals(0, autoLinkCount())
  }

  @Test
  fun endsAMentionWhenItsLineBecomesCode() {
    view.setMentionIndicators(listOf("@"))
    type("@al")

    view.toggleCodeBlock()
    view.insertMention("Alice", "u://1")

    assertEquals("@al", view.text.toString())
  }

  @Test
  fun endsAMentionWhenAValueIsLoaded() {
    view.setMentionIndicators(listOf("@"))
    type("@al")

    view.setValueFromJS("```\nabc\n```")
    view.insertMention("Alice", "u://1")

    assertEquals("abc", view.text.toString())
  }

  @Test
  fun detectsLinksWhenACodeLineBecomesAnotherBlock() {
    val toggles = listOf({ view.toggleHeading(1) }, { view.toggleBlockquote() }, { view.toggleUnorderedList() })
    for (toggle in toggles) {
      view.setValueFromJS("```\nwww.a.com www.b.com\n```")
      assertEquals(0, autoLinkCount())

      toggle()

      assertEquals(2, autoLinkCount())
    }
  }

  @Test
  fun detectsLinksOnlyOnTheLinesThatWereCode() {
    view.setValueFromJS("see www.a.com\n```\nwww.b.com\n```\nwww.c.com")
    view.setSelection(0, view.text!!.length)

    view.toggleBlockquote()

    assertEquals("> see www.a.com\n> [www.b.com](https://www.b.com)\n> www.c.com", markdown())
  }

  @Test
  fun copiesABlankFirstCodeLineInsideTheBlock() {
    val starts = listOf({ view.setValueFromJS("```\n\na\n```") }, { togglePlainLines("\na") }, { pasteAsCode("\na") })
    for (start in starts) {
      start()

      assertEquals("```\n\na\n```", copiedMarkdown(0, view.text!!.length))
    }
  }

  @Test
  fun copiesBlankCodeLinesWithoutTheirAnchor() {
    view.setValueFromJS("```\na\n\nb\n```")
    view.setSelection(0, view.text!!.length)

    assertTrue(view.onTextContextMenuItem(android.R.id.copy))

    val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
    val item = clipboard.primaryClip!!.getItemAt(0)
    assertEquals("a\n\nb", item.text.toString())
  }

  @Test
  fun redrawsTheRunWhenBackspaceJoinsTwoBlocks() {
    view.setMarkdownStyleFromProps(style())
    view.afterUpdateTransaction()
    view.setValueFromJS("```\na\n```\nxy\n```\nb\n```")
    view.setSelection(2)

    backspace()

    val text = view.text!!
    val spans = text.getSpans(0, text.length, InputCodeBlockSpan::class.java).sortedBy { text.getSpanStart(it) }
    assertEquals("axy\nb", text.toString())
    assertEquals(listOf(true to false, false to true), spans.map { it.startsRun to it.endsRun })
  }

  @Test
  fun keepsEveryLineOfAMultiLineCommitInTheBlock() {
    view.setValueFromJS("```js\nab\n```")
    view.setSelection(1)

    view.onCreateInputConnection(EditorInfo())!!.commitText("x\ny\nz", 1)

    assertEquals("```js\nax\ny\nzb\n```", markdown())
  }

  private fun commit(text: String) {
    view.onCreateInputConnection(EditorInfo())!!.commitText(text, 1)
  }

  @Test
  fun keepsAMultiLineCommitOnAnEmptyCodeLine() {
    view.toggleCodeBlock()

    commit("x\n\nwww.a.com \nz")

    assertEquals("```\nx\n\nwww.a.com \nz\n```", markdown())
    assertEquals(0, autoLinkCount())
    assertEquals(view.text!!.length, view.selectionStart)
    assertTrue(view.codeBlockAtCursor())
  }

  @Test
  fun keepsAMultiLineCommitOverASelectionInTheBlock() {
    view.setValueFromJS("```js\nabcd\n```")
    view.setSelection(1, 3)

    commit("x\ny")

    assertEquals("```js\nax\nyd\n```", markdown())
  }

  @Test
  fun keepsAMultiLineCommitOnAnEmptyListItem() {
    view.toggleUnorderedList()

    commit("x\ny")

    assertEquals("x\ny", view.text.toString())
  }

  private fun codeSpanBounds(): List<Pair<Int, Int>> {
    val text = view.text!!
    return text
      .getSpans(0, text.length, InputCodeBlockSpan::class.java)
      .map { text.getSpanStart(it) to text.getSpanEnd(it) }
      .sortedBy { it.first }
  }

  @Test
  fun keepsBlankPastedLinesInTheBoxWhileTypingBelowThem() {
    view.setMarkdownStyleFromProps(style())
    view.afterUpdateTransaction()
    view.toggleCodeBlock()
    view.insertTextAtCursor("one\n\ntwo\n\n\nthree")
    assertEquals(6, codeSpanBounds().size)
    view.setSelection(view.text!!.indexOf("two"))

    type("x")

    assertEquals("one\n\nxtwo\n\n\nthree", view.text.toString())
    assertEquals(listOf(0 to 3, 4 to 5, 5 to 9, 10 to 11, 11 to 12, 12 to 17), codeSpanBounds())
  }

  private fun paste(markdown: String) {
    val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
    clipboard.setPrimaryClip(MarkdownClipboard.newMarkdownClip(markdown, markdown))
    assertTrue(view.onTextContextMenuItem(android.R.id.paste))
  }

  @Test
  fun keepsTheParagraphWhenCodeIsPastedInsideIt() {
    view.setValueFromJS("**ab** [c](https://x.dev)")
    view.setSelection(1)

    paste("```\nword\n```")

    assertEquals("awordb c", view.text.toString())
    assertTrue(blockTypes().isEmpty())
    assertEquals(listOf(StyleType.BOLD, StyleType.LINK), view.formattingStore.allRanges.map { it.type })
  }

  @Test
  fun appliesTheBlocksBelowTheFirstLineOfAClipPastedInsideAParagraph() {
    view.setValueFromJS("ab")
    view.setSelection(1)

    paste("# x\n- y")

    assertEquals("ax\n- yb", markdown())
  }

  @Test
  fun appliesTheFirstBlockOfAClipPastedAtALineStart() {
    view.setValueFromJS("- a\n- ")
    view.setSelection(view.text!!.length)

    paste("```\nx\n```")

    assertEquals("- a\n```\nx\n```", markdown())
  }

  private fun togglePlainLines(text: String) {
    view.setValueFromJS("")
    type(text)
    view.setSelection(0, view.text!!.length)
    view.toggleCodeBlock()
  }

  private fun pasteAsCode(text: String) {
    view.setValueFromJS("")
    view.toggleCodeBlock()
    paste(text)
  }

  private fun copiedMarkdown(
    start: Int,
    end: Int,
  ): String? {
    view.setSelection(start, end)
    return view.markdownForSelectedRange()
  }

  @Test
  fun copiesPartOfACodeLineWithoutTheBlock() {
    view.setValueFromJS("```js\nlet a\nb\n```")

    assertEquals("a", copiedMarkdown(4, 5))
    assertEquals("```js\nlet a\n```", copiedMarkdown(0, 5))
    assertEquals("```js\na\nb\n```", copiedMarkdown(4, 7))
  }

  @Test
  fun keepsTheLineAboveWhenACodeLineIsDeletedWithItsLineBreak() {
    for (above in listOf("p **b**", "# h", "- i")) {
      view.setValueFromJS("$above\n```\nx\n```")

      view.text!!.delete(view.text!!.length - 2, view.text!!.length)

      assertEquals(above, markdown())
    }
  }

  private fun autoLinkCount(): Int = view.text!!.getSpans(0, view.text!!.length, AutoDetectedLinkMarkerSpan::class.java).size

  private fun style() =
    InputFormatterStyle(
      boldColor = null,
      italicColor = null,
      linkColor = 0,
      linkUnderline = true,
      linkBackgroundColor = 0,
      linkVariants = emptyList(),
      spoilerColor = 0,
      spoilerBackgroundColor = 0,
      headings = List(6) { InputHeadingStyle(null, ReactConstants.UNSET, null) },
      codeBlockColor = CODE_COLOR,
      codeBlockBackgroundColor = 0xFF1F2937.toInt(),
      codeBlockBorderColor = 0xFF374151.toInt(),
      codeBlockBorderWidth = 1f,
      codeBlockBorderRadius = 8f,
      codeBlockPadding = PADDING.toFloat(),
      codeBlockTypeface = Typeface.MONOSPACE,
      codeBlockFontSizePx = FONT_SIZE,
    )

  companion object {
    private const val BASE_COLOR = 0xFF000000.toInt()
    private const val CODE_COLOR = 0xFFF3F4F6.toInt()
    private const val PADDING = 10
    private const val FONT_SIZE = 14f
  }
}
