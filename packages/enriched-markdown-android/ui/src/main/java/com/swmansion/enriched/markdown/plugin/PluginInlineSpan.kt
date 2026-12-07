package com.swmansion.enriched.markdown.plugin

import android.text.Spanned

/**
 * Implemented by replacement spans a plugin puts in the spannable, so core's markdown/HTML
 * export round-trips them without knowing what they are.
 */
@InternalPluginApi
interface PluginInlineSpan {
  /** Markdown source INCLUDING delimiters, e.g. `$x^2$`. Used by MarkdownExtractor. */
  fun toMarkdownSource(): String

  /** Text for HTML export, which core wraps in its inline-code styling. Null omits it. */
  fun toHtmlText(): String?

  /** Text standing in for the span in a plain-text copy. Null omits it. */
  fun toPlainText(): String?

  fun toAccessibilityLabel(): String? = null
}

/**
 * The text of [start]..[end] as it reads, rather than as it is stored: each plugin span inside the
 * range has its object-replacement character swapped for [PluginInlineSpan.toPlainText].
 */
@OptIn(InternalPluginApi::class)
internal fun Spanned.readableText(
  start: Int = 0,
  end: Int = length,
): String = replacePluginSpans(start, end) { it.toPlainText() }

/**
 * [readableText] for a screen reader: a span's [PluginInlineSpan.toAccessibilityLabel] wins over its
 * plain text. A span the range cuts through, at an ellipsis say, has its characters in the range
 * dropped rather than read out as object-replacement characters.
 */
@OptIn(InternalPluginApi::class)
internal fun Spanned.spokenText(
  start: Int = 0,
  end: Int = length,
): String = replacePluginSpans(start, end, dropCutSpans = true) { it.toAccessibilityLabel() ?: it.toPlainText() }

@OptIn(InternalPluginApi::class)
private inline fun Spanned.replacePluginSpans(
  start: Int,
  end: Int,
  dropCutSpans: Boolean = false,
  replacement: (PluginInlineSpan) -> String?,
): String {
  val pluginSpans =
    getSpans(start, end, PluginInlineSpan::class.java)
      .filter { dropCutSpans || (getSpanStart(it) >= start && getSpanEnd(it) <= end) }
  if (pluginSpans.isEmpty()) return substring(start, end)

  val result = StringBuilder(subSequence(start, end))
  // Back to front, so replacing one span doesn't shift the offsets of those still to come. A span
  // overlapping one already replaced is skipped, as its offsets no longer match the text.
  var replacedFrom = end
  pluginSpans.sortedByDescending { getSpanStart(it) }.forEach { span ->
    val spanStart = getSpanStart(span)
    val spanEnd = getSpanEnd(span)
    if (minOf(spanEnd, end) > replacedFrom) return@forEach
    val isContained = spanStart >= start && spanEnd <= end
    val text = if (isContained) replacement(span).orEmpty() else ""
    result.replace(maxOf(spanStart, start) - start, minOf(spanEnd, end) - start, text)
    replacedFrom = maxOf(spanStart, start)
  }
  return result.toString()
}

/** Whether [start]..[end] holds a plugin span with plain text to read, symbols alone included (`$+$` reads `+`). */
@OptIn(InternalPluginApi::class)
internal fun Spanned.hasReadablePluginSpan(
  start: Int,
  end: Int,
): Boolean =
  getSpans(start, end, PluginInlineSpan::class.java).any {
    getSpanStart(it) >= start && getSpanEnd(it) <= end && !it.toPlainText().isNullOrBlank()
  }
