package com.swmansion.enriched.markdown.input.editing

import android.text.Editable
import com.swmansion.enriched.markdown.input.EnrichedMarkdownTextInputView

class MarkdownEditableFactory(
  private val view: EnrichedMarkdownTextInputView,
) : Editable.Factory() {
  override fun newEditable(source: CharSequence): Editable {
    val editable = source as? InputEditable ?: InputEditable(source)
    view.attachTextWatcher(editable)
    return editable
  }
}
