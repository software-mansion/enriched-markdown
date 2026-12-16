package com.swmansion.enriched.markdown.input.spans

import android.text.style.TabStopSpan
import com.swmansion.enriched.markdown.input.formatting.MarkdownSpan

class InputTableTabStopSpan(
  private val offset: Int,
) : TabStopSpan,
  MarkdownSpan {
  override fun getTabStop(): Int = offset
}
