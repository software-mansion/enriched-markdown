package com.swmansion.enriched.markdown.input

import com.swmansion.enriched.markdown.input.formatting.MarkdownSerializer
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class DeleteAcrossBlocksTest {
  private val view = EnrichedMarkdownTextInputView(RuntimeEnvironment.getApplication())

  private fun markdown(): String =
    MarkdownSerializer.serialize(
      view.text.toString(),
      view.allFormattingRangesForSerialization(),
      view.blockStore.allRanges,
    )

  private fun deleteFromThenType(
    markdown: String,
    from: String,
  ): String {
    view.setValueFromJS(markdown)
    val text = view.text!!
    val start = text.toString().indexOf(from)
    text.delete(start, text.length)
    view.setSelection(start)
    view.text!!.insert(start, "x")
    return markdown()
  }

  @Test
  fun deletingEverythingDoesNotKeepTheLastLinesHeading() {
    assertEquals("x", deleteFromThenType("a\n# h", "a"))
  }

  @Test
  fun deletingALineAndTheListItemBelowKeepsTheLineAParagraph() {
    assertEquals("p\n\nx", deleteFromThenType("p\n\na\n- b", "a"))
  }

  @Test
  fun deletingOnlyAHeadingsTextKeepsTheHeading() {
    assertEquals("a\n# x", deleteFromThenType("a\n# h", "h"))
  }
}
