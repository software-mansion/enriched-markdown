package com.swmansion.enriched.markdown.input.formatting

import android.text.Spannable
import android.text.Spanned
import android.text.TextUtils
import com.swmansion.enriched.markdown.input.editing.ZWSP
import com.swmansion.enriched.markdown.input.model.BlockRange
import com.swmansion.enriched.markdown.input.spans.InputCodeTokenSpan

typealias CodeHighlighter = (code: String, language: String) -> IntArray?

/**
 * Colors the syntax tokens of the code blocks an edit touched. A block is
 * highlighted as a whole, since an edit on one line can recolor the others, but
 * only the spans that differ are replaced.
 */
internal class CodeTokenStamper(
  private val highlight: CodeHighlighter,
) {
  fun stamp(
    spannable: Spannable,
    blockRanges: List<BlockRange>,
    scopeStart: Int,
    scopeEnd: Int,
    colors: List<Int>,
  ) {
    val blocks =
      codeBlocks(blockRanges).filter { lines ->
        lines.first().start <= scopeEnd + 1 && lines.last().end >= scopeStart - 1 && lines.last().end <= spannable.length
      }
    val regionStart = minOf(scopeStart, blocks.firstOrNull()?.first()?.start ?: scopeStart)
    val regionEnd = maxOf(scopeEnd, blocks.lastOrNull()?.last()?.end ?: scopeEnd)

    val stale = mutableMapOf<Token, InputCodeTokenSpan>()
    for (span in spannable.getSpans(regionStart, regionEnd, InputCodeTokenSpan::class.java)) {
      val token = Token(spannable.getSpanStart(span), spannable.getSpanEnd(span), span.foregroundColor)
      stale.put(token, span)?.let(spannable::removeSpan)
    }
    val added = blocks.flatMap { tokensOf(it, spannable, colors) }.filter { stale.remove(it) == null }
    stale.values.forEach(spannable::removeSpan)
    for (token in added) {
      spannable.setSpan(InputCodeTokenSpan(token.color), token.start, token.end, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
    }
  }

  private fun tokensOf(
    lines: List<BlockRange>,
    text: CharSequence,
    colors: List<Int>,
  ): List<Token> {
    val language = codeLanguageOf(lines)
    if (language.isEmpty()) return emptyList()
    val start = lines.first().start
    val code = TextUtils.substring(text, start, lines.last().end).replace(ZWSP, ' ')
    val tokens = highlight(code, language) ?: return emptyList()
    return tokens.asList().chunked(3).mapNotNull { (tokenStart, tokenEnd, type) ->
      colors.getOrNull(type)?.let { Token(start + tokenStart, start + tokenEnd, it) }
    }
  }

  private data class Token(
    val start: Int,
    val end: Int,
    val color: Int,
  )
}
