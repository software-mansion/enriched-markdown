package com.swmansion.enriched.markdown.input.layout

import android.text.Spanned
import android.text.TextDirectionHeuristic
import android.text.TextUtils
import com.swmansion.enriched.markdown.input.spans.InputTableSpan

// A layout passes the text of a line but not its place. It passes them in order,
// so a line is first looked for behind the last one, or at the start after the end.
class InputTextDirection(
  val own: TextDirectionHeuristic,
  private val text: () -> Spanned?,
) : TextDirectionHeuristic {
  private var nextLine = 0

  override fun isRtl(
    cs: CharSequence,
    start: Int,
    count: Int,
  ): Boolean = isRtl(CharArray(count).also { TextUtils.getChars(cs, start, start + count, it, 0) }, 0, count)

  override fun isRtl(
    array: CharArray,
    start: Int,
    count: Int,
  ): Boolean {
    val ownIsRtl = own.isRtl(array, start, count)
    val text = text() ?: return ownIsRtl
    val line = String(array, start, count).removeSuffix("\n")
    if ('\n' in line) return ownIsRtl
    val place =
      nextLine.let { if (it > text.length) 0 else it }.takeIf { text.hasLineAt(it, line) }
        ?: findRow(text, line, !ownIsRtl)
        ?: findLine(text, line, 0, text.length)
        ?: return ownIsRtl
    nextLine = place + line.length + 1
    return text
      .getSpans(place, place + line.length, InputTableSpan::class.java)
      .firstOrNull()
      ?.table
      ?.isRtl ?: ownIsRtl
  }

  private fun findRow(
    text: Spanned,
    line: String,
    isRtl: Boolean,
  ): Int? =
    text
      .getSpans(0, text.length, InputTableSpan::class.java)
      .filter { it.table.isRtl == isRtl }
      .firstNotNullOfOrNull { findLine(text, line, text.getSpanStart(it), text.getSpanEnd(it)) }

  private fun findLine(
    text: Spanned,
    line: String,
    from: Int,
    to: Int,
  ): Int? {
    var start = TextUtils.lastIndexOf(text, '\n', from - 1) + 1
    while (start <= to) {
      if (text.hasLineAt(start, line)) return start
      start = (TextUtils.indexOf(text, '\n', start).takeIf { it >= 0 } ?: text.length) + 1
    }
    return null
  }

  private fun Spanned.hasLineAt(
    start: Int,
    line: String,
  ): Boolean {
    val end = start + line.length
    return end <= length &&
      (start == 0 || this[start - 1] == '\n') &&
      (end == length || this[end] == '\n') &&
      line.indices.all { line[it] == this[start + it] || line[it] == REPLACED }
  }

  private companion object {
    const val REPLACED = '\uFFFC'
  }
}
