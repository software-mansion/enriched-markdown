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
class AutoLinkSchemeTest {
  private val view = EnrichedMarkdownTextInputView(RuntimeEnvironment.getApplication())

  private fun markdown(): String =
    MarkdownSerializer.serialize(
      view.text.toString(),
      view.allFormattingRangesForSerialization(),
      view.blockStore.allRanges,
    )

  private fun markdownAfterEntering(text: String): String {
    view.text!!.replace(0, view.text!!.length, text)
    return markdown()
  }

  @Test
  fun aCapitalizedSchemeIsNotPrefixedAgain() {
    assertEquals("[Https://example.com](Https://example.com)", markdownAfterEntering("Https://example.com"))
    assertEquals("[HTTP://example.com](HTTP://example.com)", markdownAfterEntering("HTTP://example.com"))
  }

  @Test
  fun aUrlWithoutASchemeGetsOne() {
    assertEquals("[Www.example.com](https://Www.example.com)", markdownAfterEntering("Www.example.com"))
  }
}
