package com.swmansion.enriched.markdown.input

import android.app.Activity
import android.os.Looper
import android.text.InputType
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class CodeLineKeyboardTest {
  private val activity = Robolectric.buildActivity(Activity::class.java).setup().get()
  private val view = EnrichedMarkdownTextInputView(activity).also { activity.setContentView(it) }

  private fun keyboardFlags(): Int {
    shadowOf(Looper.getMainLooper()).idle()
    return view.inputType and (CAPITALIZATION or CORRECTION or InputType.TYPE_TEXT_FLAG_MULTI_LINE)
  }

  private fun type(text: String) {
    for (char in text) {
      view.text!!.insert(view.selectionStart, char.toString())
    }
  }

  @Test
  fun turnsOffCapitalizationAndAutocorrectWhileTheCaretIsOnACodeLine() {
    view.setValueFromJS("a\n```\nb\n```")
    assertEquals(CODE, keyboardFlags())

    view.setSelection(0)
    assertEquals(PROSE, keyboardFlags())

    view.setSelection(2)
    assertEquals(CODE, keyboardFlags())
  }

  @Test
  fun followsTheLineWhenItBecomesCodeOrStopsBeingCode() {
    view.setValueFromJS("a")
    assertEquals(PROSE, keyboardFlags())

    view.toggleCodeBlock()
    assertEquals(CODE, keyboardFlags())

    view.toggleCodeBlock()
    assertEquals(PROSE, keyboardFlags())
  }

  @Test
  fun comesBackForProseWhenReturnEndsTheBlock() {
    view.setValueFromJS("```\na\n```")
    view.setSelection(1)

    type("\n")
    assertEquals(CODE, keyboardFlags())

    type("\n")
    assertEquals(PROSE, keyboardFlags())
  }

  @Test
  fun keepsTheAutoCapitalizePropForProseLines() {
    view.setValueFromJS("a\n```\nb\n```")

    view.setAutoCapitalize("words")
    assertEquals(CODE, keyboardFlags())

    view.setSelection(0)
    assertEquals(
      InputType.TYPE_TEXT_FLAG_CAP_WORDS or InputType.TYPE_TEXT_FLAG_AUTO_CORRECT or InputType.TYPE_TEXT_FLAG_MULTI_LINE,
      keyboardFlags(),
    )
  }

  @Test
  fun keepsASingleLineInputOnOneLine() {
    view.isSingleLine = true

    view.setValueFromJS("a")
    assertEquals(PROSE and InputType.TYPE_TEXT_FLAG_MULTI_LINE.inv(), keyboardFlags())

    view.toggleCodeBlock()
    assertEquals(InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS, keyboardFlags())
  }

  companion object {
    private const val CAPITALIZATION =
      InputType.TYPE_TEXT_FLAG_CAP_CHARACTERS or InputType.TYPE_TEXT_FLAG_CAP_WORDS or InputType.TYPE_TEXT_FLAG_CAP_SENTENCES
    private const val PROSE =
      InputType.TYPE_TEXT_FLAG_CAP_SENTENCES or InputType.TYPE_TEXT_FLAG_AUTO_CORRECT or InputType.TYPE_TEXT_FLAG_MULTI_LINE
    private const val CORRECTION = InputType.TYPE_TEXT_FLAG_AUTO_CORRECT or InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
    private const val CODE = InputType.TYPE_TEXT_FLAG_MULTI_LINE or InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
  }
}
