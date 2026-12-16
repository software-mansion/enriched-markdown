package com.swmansion.enriched.markdown.input.layout

import android.text.Spanned
import android.text.TextDirectionHeuristic
import android.text.TextUtils
import com.swmansion.enriched.markdown.input.spans.InputTableSpan

// A layout passes the text of a line but not its place, so a table row is found by its text.
class InputTextDirection(
  val own: TextDirectionHeuristic,
  private val text: () -> Spanned?,
) : TextDirectionHeuristic {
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
    val isOtherWay =
      text.getSpans(0, text.length, InputTableSpan::class.java).any { it.table.isRtl != ownIsRtl && hasRow(text, it, line) }
    return ownIsRtl != isOtherWay
  }

  private fun hasRow(
    text: Spanned,
    table: InputTableSpan,
    line: String,
  ): Boolean {
    var rowStart = TextUtils.lastIndexOf(text, '\n', text.getSpanStart(table) - 1) + 1
    while (rowStart <= text.getSpanEnd(table)) {
      val rowEnd = TextUtils.indexOf(text, '\n', rowStart).takeIf { it >= 0 } ?: text.length
      if (rowEnd - rowStart == line.length && line.indices.all { line[it] == text[rowStart + it] || line[it] == REPLACED }) return true
      rowStart = rowEnd + 1
    }
    return false
  }

  private companion object {
    const val REPLACED = '\uFFFC'
  }
}
