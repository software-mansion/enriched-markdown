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
class AutoLinkSplitTest {
  private val view = EnrichedMarkdownTextInputView(RuntimeEnvironment.getApplication())

  private fun markdown(): String =
    MarkdownSerializer.serialize(
      view.text.toString(),
      view.allFormattingRangesForSerialization(),
      view.blockStore.allRanges,
    )

  @Test
  fun whitespaceTypedIntoALinkRemovesIt() {
    view.text!!.insert(0, "hello.how")
    assertEquals("[hello.how](https://hello.how)", markdown())

    view.text!!.insert("hello.".length, " ")

    assertEquals("hello. how", markdown())
  }

  @Test
  fun aHalfThatIsStillAUrlStaysLinked() {
    view.text!!.insert(0, "example.com/path")

    view.text!!.insert("example.com".length, " ")

    assertEquals("[example.com](https://example.com) /path", markdown())
  }

  @Test
  fun splittingALinkKeepsItsNeighbor() {
    view.text!!.insert(0, "example.com hello.how")

    view.text!!.insert("example.com hello.".length, " ")

    assertEquals("[example.com](https://example.com) hello. how", markdown())
  }
}
