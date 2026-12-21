package com.swmansion.enriched.markdown.input.spans

import android.text.Spannable
import android.text.style.UpdateLayout

internal class InputRelayoutSpan : UpdateLayout

internal fun relayoutFrom(
  text: Spannable,
  start: Int,
) {
  if (start >= text.length) return
  val span = InputRelayoutSpan()
  text.setSpan(span, start, text.length, Spannable.SPAN_EXCLUSIVE_EXCLUSIVE)
  text.removeSpan(span)
}
