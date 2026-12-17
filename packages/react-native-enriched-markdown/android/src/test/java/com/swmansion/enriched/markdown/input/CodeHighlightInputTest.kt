package com.swmansion.enriched.markdown.input

import android.text.SpannableStringBuilder
import android.text.TextPaint
import com.facebook.react.common.ReactConstants
import com.swmansion.enriched.markdown.input.formatting.InputFormatter
import com.swmansion.enriched.markdown.input.model.BlockRange
import com.swmansion.enriched.markdown.input.model.BlockType
import com.swmansion.enriched.markdown.input.model.InputFormatterStyle
import com.swmansion.enriched.markdown.input.model.InputHeadingStyle
import com.swmansion.enriched.markdown.input.spans.InputCodeTokenSpan
import org.junit.Assert.assertEquals
import org.junit.Assert.assertSame
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class CodeHighlightInputTest {
  private val highlighted = mutableListOf<Pair<String, String>>()

  /** Every `let` is a keyword, and everything from a `#` on is a comment. */
  private val formatter =
    InputFormatter(1f, highlightCode = { code, language ->
      highlighted += language to code
      val comment = code.indexOf('#').takeIf { it >= 0 } ?: code.length
      val keywords =
        Regex("let").findAll(code.take(comment)).flatMap { listOf(it.range.first, it.range.last + 1, KEYWORD) }.toList()
      if (language == "js") {
        (keywords + if (comment < code.length) listOf(comment, code.length, COMMENT) else emptyList()).toIntArray()
      } else {
        null
      }
    }).apply { updateStyle(style()) }

  private fun codeLines(
    text: CharSequence,
    vararg languages: String?,
  ): List<BlockRange> {
    var start = 0
    return text.split("\n").mapIndexedNotNull { index, line ->
      val range = languages[index]?.let { BlockRange(BlockType.CODE_BLOCK, start, start + line.length, language = it) }
      start += line.length + 1
      range
    }
  }

  private fun colored(text: SpannableStringBuilder): List<Pair<String, Int>> =
    tokenSpans(text).map { text.substring(text.getSpanStart(it), text.getSpanEnd(it)) to it.foregroundColor }

  private fun tokenSpans(text: SpannableStringBuilder) =
    text.getSpans(0, text.length, InputCodeTokenSpan::class.java).sortedBy { text.getSpanStart(it) }

  @Test
  fun colorsEachBlockAsAWhole() {
    val text = SpannableStringBuilder("let a\nlet b\nlet c\nlet d")

    formatter.applyBlockFormatting(text, codeLines(text, "", "js", null, "py"))

    assertEquals(listOf("js" to "let a\nlet b", "py" to "let d"), highlighted)
    assertEquals(listOf("let" to KEYWORD_COLOR, "let" to KEYWORD_COLOR), colored(text))
  }

  @Test
  fun recolorsTheLinesBelowAnEdit() {
    val text = SpannableStringBuilder("a\nlet b")
    formatter.applyBlockFormatting(text, codeLines(text, "js", "js"))

    text.insert(0, "#")
    formatter.applyBlockFormatting(text, codeLines(text, "js", "js"), 0, 2)

    assertEquals(listOf("#a\nlet b" to COMMENT_COLOR), colored(text))
  }

  @Test
  fun keepsTheSpansThatStayTheSame() {
    val text = SpannableStringBuilder("let a\nlet b")
    formatter.applyBlockFormatting(text, codeLines(text, "js", "js"))
    val before = tokenSpans(text)

    text.insert(0, " ")
    formatter.applyBlockFormatting(text, codeLines(text, "js", "js"), 0, 6)

    val after = tokenSpans(text)
    assertEquals(2, after.size)
    before.zip(after).forEach { (old, new) -> assertSame(old, new) }
  }

  @Test
  fun recolorsBothHalvesOfASplitBlock() {
    val text = SpannableStringBuilder("a#\nx\nlet b")
    formatter.applyBlockFormatting(text, codeLines(text, "js", "js", "js"))
    assertEquals(listOf("#\nx\nlet b" to COMMENT_COLOR), colored(text))

    formatter.applyBlockFormatting(text, codeLines(text, "js", null, "js"), 3, 4)

    assertEquals(listOf("#" to COMMENT_COLOR, "let" to KEYWORD_COLOR), colored(text))
  }

  @Test
  fun dropsTheColorsOfLinesThatAreNoLongerCode() {
    val text = SpannableStringBuilder("let a")
    formatter.applyBlockFormatting(text, codeLines(text, "js"))

    formatter.applyBlockFormatting(text, emptyList())

    assertEquals(emptyList<Pair<String, Int>>(), colored(text))
  }

  @Test
  fun leavesNoSpanBehindWhenATokenIsDeleted() {
    val text = SpannableStringBuilder("let let")
    formatter.applyBlockFormatting(text, codeLines(text, "js"))

    text.delete(0, 7)
    formatter.applyBlockFormatting(text, codeLines(text, "js"))

    assertEquals(0, tokenSpans(text).size)
  }

  @Test
  fun highlightsTheAnchorOfABlankLineAsASpace() {
    val text = SpannableStringBuilder("a\n\u200B")

    formatter.applyBlockFormatting(text, codeLines(text, "js", "js"))

    assertEquals(listOf("js" to "a\n "), highlighted)
  }

  @Test
  fun measuresWithoutHighlighting() {
    val text = SpannableStringBuilder("let a")

    formatter.measuring(TextPaint(), 100).applyBlockFormatting(text, codeLines(text, "js"))

    assertEquals(emptyList<Pair<String, String>>(), highlighted)
  }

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
      codeBlockSyntaxColors = List(14) { it + 1 },
    )

  companion object {
    private const val KEYWORD = 0
    private const val COMMENT = 6
    private const val KEYWORD_COLOR = 1
    private const val COMMENT_COLOR = 7
  }
}
