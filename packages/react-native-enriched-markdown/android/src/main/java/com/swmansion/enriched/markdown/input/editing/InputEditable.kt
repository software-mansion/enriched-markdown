package com.swmansion.enriched.markdown.input.editing

import android.text.DynamicLayout
import android.text.SpanWatcher
import android.text.SpannableStringBuilder
import android.text.style.UpdateLayout

// DynamicLayout would lay out again every line whose spans an edit only moved, so it isn't told of those.
class InputEditable(
  source: CharSequence,
) : SpannableStringBuilder(source) {
  private var isReplacingText = false

  override fun replace(
    start: Int,
    end: Int,
    tb: CharSequence,
    tbstart: Int,
    tbend: Int,
  ): SpannableStringBuilder = replacingText(true) { super.replace(start, end, tb, tbstart, tbend) }

  override fun setSpan(
    what: Any?,
    start: Int,
    end: Int,
    flags: Int,
  ) = replacingText(false) { super.setSpan(what, start, end, flags) }

  override fun removeSpan(what: Any?) = replacingText(false) { super.removeSpan(what) }

  override fun <T : Any?> getSpans(
    queryStart: Int,
    queryEnd: Int,
    kind: Class<T>?,
  ): Array<T> {
    val spans = super.getSpans(queryStart, queryEnd, kind)
    if (!isReplacingText || kind != SpanWatcher::class.java) return spans
    val watchers = spans.filterIsInstance<SpanWatcher>().filter { it.javaClass.enclosingClass != DynamicLayout::class.java }

    @Suppress("UNCHECKED_CAST")
    return watchers.toTypedArray() as Array<T>
  }

  fun layOutAgain(
    start: Int,
    end: Int,
  ) = replacingText(false) {
    for (watcher in getSpans(start, end, SpanWatcher::class.java)) watcher.onSpanAdded(this, LayoutChange, start, end)
  }

  private object LayoutChange : UpdateLayout

  private inline fun <T> replacingText(
    isReplacing: Boolean,
    change: () -> T,
  ): T {
    val before = isReplacingText
    isReplacingText = isReplacing
    try {
      return change()
    } finally {
      isReplacingText = before
    }
  }
}
