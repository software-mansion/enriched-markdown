package com.swmansion.enriched.markdown.input

import android.view.KeyEvent
import com.swmansion.enriched.markdown.input.formatting.MarkdownSerializer
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class HardwareTabTest {
  private val view = EnrichedMarkdownTextInputView(RuntimeEnvironment.getApplication())

  private fun markdown(): String =
    MarkdownSerializer.serialize(
      view.text.toString(),
      view.allFormattingRangesForSerialization(),
      view.blockStore.allRanges,
    )

  private fun pressTab() {
    view.onKeyDown(KeyEvent.KEYCODE_TAB, KeyEvent(KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_TAB))
  }

  @Test
  fun tabIndentsAListItem() {
    view.setValueFromJS("- a\n- b")
    view.setSelection(view.text!!.length)

    pressTab()

    assertEquals("- a\n  - b", markdown())
  }

  @Test
  fun tabIndentsANumberedItem() {
    view.setValueFromJS("1. a\n2. b")
    view.setSelection(view.text!!.length)

    pressTab()

    assertEquals("1. a\n   1. b", markdown())
  }

  @Test
  fun tabInsertsATabCharacterOutsideAList() {
    view.setValueFromJS("ab")
    view.setSelection(1)

    pressTab()

    assertEquals("a\tb", view.text.toString())
  }
}
