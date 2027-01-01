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
class ReturnOverSelectionTest {
  private val view = EnrichedMarkdownTextInputView(RuntimeEnvironment.getApplication())

  private fun markdown(): String =
    MarkdownSerializer.serialize(
      view.text.toString(),
      view.allFormattingRangesForSerialization(),
      view.blockStore.allRanges,
    )

  private fun returnOver(
    markdown: String,
    selected: String,
  ): String {
    view.setValueFromJS(markdown)
    val start = view.text.toString().indexOf(selected)
    view.setSelection(start, start + selected.length)
    view.text!!.replace(start, start + selected.length, "\n")
    return markdown()
  }

  @Test
  fun returnOverASelectionInAListItemContinuesTheList() {
    assertEquals("- a\n- c", returnOver("- abc", "b"))
  }

  @Test
  fun returnOverASelectionInANumberedItemContinuesTheList() {
    assertEquals("1. a\n2. c", returnOver("1. abc", "b"))
  }

  @Test
  fun returnOverASelectionInAQuoteContinuesTheQuote() {
    assertEquals("> a\n> c", returnOver("> abc", "b"))
  }

  @Test
  fun returnOverASelectionInACodeLineContinuesTheBlock() {
    assertEquals("```\na\nc\n```", returnOver("```\nabc\n```", "b"))
  }
}
