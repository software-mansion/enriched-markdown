package com.swmansion.enriched.markdown.input

import com.swmansion.enriched.markdown.input.model.StyleType
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class SetValueStateTest {
  private val view = EnrichedMarkdownTextInputView(RuntimeEnvironment.getApplication())

  @Test
  fun clearingTheValueTurnsOffAStyleWaitingForText() {
    view.toggleInlineStyle(StyleType.BOLD)
    assertEquals(true, view.eventEmitter.lastEmittedStyleState[StyleType.BOLD])

    view.setValueFromJS("")

    assertEquals(false, view.eventEmitter.lastEmittedStyleState[StyleType.BOLD])
  }

  @Test
  fun settingAValueReportsTheStateAtTheNewCaret() {
    view.setValueFromJS("word")
    view.setSelection(0, 4)
    view.toggleInlineStyle(StyleType.BOLD)
    assertEquals(true, view.eventEmitter.lastEmittedStyleState[StyleType.BOLD])

    view.setValueFromJS("plain")

    assertEquals(false, view.eventEmitter.lastEmittedStyleState[StyleType.BOLD])
  }
}
