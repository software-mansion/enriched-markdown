package com.swmansion.enriched.markdown.input

import com.swmansion.enriched.markdown.input.events.OnEndMentionEvent
import com.swmansion.enriched.markdown.input.events.OnLinkDetectedEvent
import com.swmansion.enriched.markdown.input.events.OnRequestCaretRectResultEvent
import com.swmansion.enriched.markdown.input.events.OnRequestMarkdownResultEvent
import com.swmansion.enriched.markdown.input.events.OnStartMentionEvent
import com.swmansion.enriched.markdown.input.model.CaretRect
import org.junit.Assert.assertFalse
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class InputEventCoalescingTest {
  @Test
  fun eventsThatCanArriveTogetherAreNeverMergedIntoTheLastOne() {
    val events =
      listOf(
        OnLinkDetectedEvent(1, 2, "a.com", "https://a.com", 0, 5),
        OnRequestMarkdownResultEvent(1, 2, 7, "a"),
        OnRequestCaretRectResultEvent(1, 2, 7, CaretRect(0f, 0f, 1f, 1f)),
        OnStartMentionEvent(1, 2, "@"),
        OnEndMentionEvent(1, 2, "@"),
      )

    for (event in events) {
      assertFalse(event.eventName, event.canCoalesce())
    }
  }
}
