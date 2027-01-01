package com.swmansion.enriched.markdown.input

import android.text.SpannableStringBuilder
import android.text.TextPaint
import android.text.style.CharacterStyle
import android.view.KeyEvent
import com.facebook.react.common.ReactConstants
import com.swmansion.enriched.markdown.input.editing.MarkdownShortcutsConfig
import com.swmansion.enriched.markdown.input.editing.ZWSP
import com.swmansion.enriched.markdown.input.formatting.InputFormatter
import com.swmansion.enriched.markdown.input.formatting.MarkdownSerializer
import com.swmansion.enriched.markdown.input.model.BlockRange
import com.swmansion.enriched.markdown.input.model.BlockType
import com.swmansion.enriched.markdown.input.model.FormattingRange
import com.swmansion.enriched.markdown.input.model.InputFormatterStyle
import com.swmansion.enriched.markdown.input.model.InputHeadingStyle
import com.swmansion.enriched.markdown.input.model.StyleType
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
class BlockquoteInputTest {
  private val view = EnrichedMarkdownTextInputView(RuntimeEnvironment.getApplication())

  private fun type(text: String) {
    for (char in text) {
      view.text!!.insert(view.selectionStart, char.toString())
    }
  }

  private fun markdown(): String =
    MarkdownSerializer.serialize(
      view.text.toString(),
      view.allFormattingRangesForSerialization(),
      view.blockStore.allRanges,
    )

  @Test
  fun togglesAQuoteAndReportsIt() {
    type("a")

    view.toggleBlockquote()
    assertTrue(view.blockquoteAtCursor())
    assertEquals("> a", markdown())

    view.toggleBlockquote()
    assertFalse(view.blockquoteAtCursor())
    assertEquals("a", markdown())
  }

  @Test
  fun continuesAQuoteOnReturnAndEndsItOnAnEmptyQuoteLine() {
    view.toggleBlockquote()
    type("a\nb")
    assertEquals("> a\n> b", markdown())

    type("\n")
    assertEquals("a\nb\n$ZWSP", view.text.toString())
    assertTrue(view.blockquoteAtCursor())

    type("\n")
    assertFalse(view.blockquoteAtCursor())
    assertEquals("> a\n> b\n", markdown())
  }

  @Test
  fun anchorsAnEmptyQuoteLineAndExportsItBare() {
    view.setValueFromJS("> a\n>\n> b")

    assertEquals("a\n$ZWSP\nb", view.text.toString())
    assertEquals("> a\n>\n> b", markdown())
  }

  @Test
  fun endsTheQuoteOnBackspaceAtTheLineStartAndKeepsTheEmptyQuoteLineBelow() {
    view.setValueFromJS("> a\n> b\n>")
    view.setSelection(view.text.toString().indexOf("b"))

    view.onKeyDown(KeyEvent.KEYCODE_DEL, KeyEvent(KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_DEL))

    assertFalse(view.blockquoteAtCursor())
    assertEquals("> a\n\nb\n>", markdown())
  }

  @Test
  fun restoresTheBodyTextSizeWhenAnEmptyHeadingBecomesAQuote() {
    assertBodyTextSizeAfterAnEmptyHeadingBecomes { view.toggleBlockquote() }
  }

  @Test
  fun restoresTheBodyTextSizeWhenAnEmptyHeadingBecomesAListItem() {
    assertBodyTextSizeAfterAnEmptyHeadingBecomes { view.toggleUnorderedList() }
  }

  @Test
  fun usesTheHeadingTextSizeWhenAnEmptyQuoteBecomesAHeading() {
    assertHeadingTextSizeAfterAnEmptyLineBecomesAHeading { view.toggleBlockquote() }
  }

  @Test
  fun usesTheHeadingTextSizeWhenAnEmptyListItemBecomesAHeading() {
    assertHeadingTextSizeAfterAnEmptyLineBecomesAHeading { view.toggleUnorderedList() }
  }

  private fun assertHeadingTextSizeAfterAnEmptyLineBecomesAHeading(toggle: () -> Unit) {
    view.setMarkdownStyleFromProps(style(headingFontSizePx = HEADING_SIZE))
    toggle()
    assertEquals(ZWSP.toString(), view.text.toString())

    view.toggleHeading(1)

    assertEquals("", view.text.toString())
    assertEquals(HEADING_SIZE, view.paint.textSize)
    assertEquals("# ", markdown())
  }

  private fun assertBodyTextSizeAfterAnEmptyHeadingBecomes(toggle: () -> Unit) {
    view.setMarkdownStyleFromProps(style(headingFontSizePx = HEADING_SIZE))
    val bodySize = view.paint.textSize

    view.toggleHeading(1)
    assertEquals(HEADING_SIZE, view.paint.textSize)

    toggle()
    assertEquals(bodySize, view.paint.textSize)
  }

  @Test
  fun turnsAGreaterThanSignAndASpaceIntoAQuote() {
    view.markdownShortcuts = MarkdownShortcutsConfig(blockquote = true)

    type("> quoted")

    assertEquals("> quoted", markdown())
  }

  @Test
  fun leavesLinksTheirColorInsideAQuote() {
    val formatter = InputFormatter(1f)
    formatter.updateStyle(style())
    val text = SpannableStringBuilder("a link")
    formatter.applyFormatting(text, listOf(FormattingRange(StyleType.LINK, 2, 6, "https://x.dev")))
    formatter.applyBlockFormatting(text, listOf(BlockRange(BlockType.BLOCKQUOTE, 0, 6)))

    fun colorAt(index: Int): Int {
      val paint = TextPaint().apply { color = BASE_COLOR }
      for (span in text.getSpans(index, index + 1, CharacterStyle::class.java)) {
        span.updateDrawState(paint)
      }
      return paint.color
    }

    assertEquals(QUOTE_COLOR, colorAt(0))
    assertEquals(LINK_COLOR, colorAt(3))
  }

  private fun style(headingFontSizePx: Float? = null) =
    InputFormatterStyle(
      boldColor = null,
      italicColor = null,
      linkColor = LINK_COLOR,
      linkUnderline = true,
      linkBackgroundColor = 0,
      linkVariants = emptyList(),
      spoilerColor = 0,
      spoilerBackgroundColor = 0,
      headings = List(6) { InputHeadingStyle(headingFontSizePx, ReactConstants.UNSET, null) },
      blockquoteBorderColor = 0xFFD1D5DB.toInt(),
      blockquoteBorderWidth = 3f,
      blockquoteGapWidth = 16f,
      blockquoteColor = QUOTE_COLOR,
    )

  companion object {
    private const val HEADING_SIZE = 40f
    private const val BASE_COLOR = 0xFF000000.toInt()
    private const val QUOTE_COLOR = 0xFF4B5563.toInt()
    private const val LINK_COLOR = 0xFF2563EB.toInt()
  }
}
