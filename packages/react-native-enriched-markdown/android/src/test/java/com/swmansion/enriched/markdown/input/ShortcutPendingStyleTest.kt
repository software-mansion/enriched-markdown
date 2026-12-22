package com.swmansion.enriched.markdown.input

import com.swmansion.enriched.markdown.input.editing.MarkdownShortcutsConfig
import com.swmansion.enriched.markdown.input.formatting.MarkdownSerializer
import com.swmansion.enriched.markdown.input.model.StyleType
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class ShortcutPendingStyleTest {
  private val view =
    EnrichedMarkdownTextInputView(RuntimeEnvironment.getApplication()).apply {
      markdownShortcuts = MarkdownShortcutsConfig(heading = true, unorderedList = true, blockquote = true)
    }

  private fun type(text: String) {
    for (char in text) {
      view.text!!.insert(view.selectionStart, char.toString())
    }
  }

  private fun markdown(): String =
    MarkdownSerializer.serialize(
      view.text.toString(),
      view.allFormattingRangesForSerialization(),
      view.blockStore.allRanges,
    )

  private fun assertShortcutKeepsAPendingBoldOnItsOwnLine(
    shortcut: String,
    expected: String,
  ) {
    view.setValueFromJS("next")
    view.setSelection(0)
    type("\n")
    view.setSelection(0)
    view.toggleInlineStyle(StyleType.BOLD)

    type(shortcut)
    type("a")

    assertEquals(expected, markdown())
  }

  @Test
  fun aHeadingShortcutKeepsAPendingBoldOnItsOwnLine() {
    assertShortcutKeepsAPendingBoldOnItsOwnLine("# ", "# **a**\nnext")
  }

  @Test
  fun aListShortcutKeepsAPendingBoldOnItsOwnLine() {
    assertShortcutKeepsAPendingBoldOnItsOwnLine("- ", "- **a**\n\nnext")
  }

  @Test
  fun aQuoteShortcutKeepsAPendingBoldOnItsOwnLine() {
    assertShortcutKeepsAPendingBoldOnItsOwnLine("> ", "> **a**\n\nnext")
  }
}
