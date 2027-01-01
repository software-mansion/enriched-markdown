package com.swmansion.enriched.markdown.input

import android.view.inputmethod.EditorInfo
import com.swmansion.enriched.markdown.input.formatting.MarkdownSerializer
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class SoftKeyboardBackspaceTest {
  private val view = EnrichedMarkdownTextInputView(RuntimeEnvironment.getApplication())

  private fun markdown(): String =
    MarkdownSerializer.serialize(
      view.text.toString(),
      view.allFormattingRangesForSerialization(),
      view.blockStore.allRanges,
    )

  private fun backspaceAt(
    markdown: String,
    caretBefore: String,
  ): String {
    view.setValueFromJS(markdown)
    view.setSelection(view.text.toString().indexOf(caretBefore))
    view.onCreateInputConnection(EditorInfo())!!.deleteSurroundingText(1, 0)
    return markdown()
  }

  @Test
  fun backspaceAtTheStartOfAQuoteLineEndsTheQuote() {
    assertEquals("> a\n\nb", backspaceAt("> a\n> b", "b"))
  }

  @Test
  fun backspaceAtTheStartOfANestedListItemOutdentsIt() {
    assertEquals("- a\n- b", backspaceAt("- a\n  - b", "b"))
  }

  @Test
  fun backspaceAtTheStartOfATopLevelListItemEndsTheList() {
    assertEquals("- a\n\nb", backspaceAt("- a\n- b", "b"))
  }

  @Test
  fun backspaceInsideALineStillDeletesACharacter() {
    assertEquals("> a\n> c", backspaceAt("> a\n> bc", "c"))
  }
}
