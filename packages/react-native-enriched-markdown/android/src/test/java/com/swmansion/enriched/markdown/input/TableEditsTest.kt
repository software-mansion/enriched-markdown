package com.swmansion.enriched.markdown.input

import android.view.KeyEvent
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputConnection
import com.swmansion.enriched.markdown.input.editing.ZWSP
import com.swmansion.enriched.markdown.input.formatting.MarkdownSerializer
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import java.io.File

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class TableEditsTest {
  @Test
  fun editsTablesLikeTheOtherPlatforms() {
    val fixture = File(System.getProperty("enriched.markdown.input.fixtures"), "table-edits.json")
    val cases = JSONObject(fixture.readText()).getJSONArray("cases")
    val failures = (0 until cases.length()).flatMap { failuresOf(cases.getJSONObject(it)) }

    assertEquals("", failures.joinToString("\n"))
  }

  private fun failuresOf(case: JSONObject): List<String> {
    val result = case.getJSONObject("result")
    val expected = Triple(result.getString("text"), result.getInt("caret"), result.getString("markdown"))
    return actionsOf(case).mapNotNull { (way, action) ->
      val view = EnrichedMarkdownTextInputView(RuntimeEnvironment.getApplication())
      view.setValueFromJS(case.getString("markdown"))
      assertEquals(case.getString("name"), case.getString("text"), plainText(view))
      val select = case.getJSONArray("select")
      view.setSelection(offsetIn(view, select.getInt(0)), offsetIn(view, select.getInt(1)))

      action(view, view.onCreateInputConnection(EditorInfo())!!)

      val text = view.text.toString()
      assertEquals(case.getString("name"), view.selectionStart, view.selectionEnd)
      val caret = view.selectionStart - text.take(view.selectionStart).count { it == ZWSP }
      val markdown = MarkdownSerializer.serialize(text, view.allFormattingRangesForSerialization(), view.blockStore.allRanges)
      val actual = Triple(plainText(view), caret, markdown)
      if (actual == expected) null else "${case.getString("name")} ($way): expected $expected, got $actual"
    }
  }

  private fun actionsOf(case: JSONObject): Map<String, (EnrichedMarkdownTextInputView, InputConnection) -> Unit> =
    when {
      case.has("delete") -> {
        deletions(forward = case.getString("delete") == "forward", hasSelection = case.getJSONArray("select").let { it[0] != it[1] })
      }

      case.has("type") -> {
        val typed = case.getString("type")
        mapOf(
          "hardware key" to { view, _ ->
            val start = view.selectionStart
            view.setSelection(view.selectionEnd)
            view.text!!.replace(start, view.selectionEnd, typed)
          },
          "commitText" to { _, keyboard -> keyboard.commitText(typed, 1) },
          "setComposingText" to { _, keyboard -> keyboard.setComposingText(typed, 1) },
        )
      }

      case.has("paste") -> {
        mapOf("insertText" to { view, _ -> view.insertTextAtCursor(case.getString("paste")) })
      }

      else -> {
        val size = case.getJSONArray("insertTable")
        mapOf("insertTable" to { view, _ -> view.insertTable(size.getInt(0), size.getInt(1)) })
      }
    }

  private fun deletions(
    forward: Boolean,
    hasSelection: Boolean,
  ): Map<String, (EnrichedMarkdownTextInputView, InputConnection) -> Unit> {
    val keyCode = if (forward) KeyEvent.KEYCODE_FORWARD_DEL else KeyEvent.KEYCODE_DEL
    val key =
      "hardware key" to { view: EnrichedMarkdownTextInputView, _: InputConnection ->
        view.onKeyDown(keyCode, KeyEvent(KeyEvent.ACTION_DOWN, keyCode))
        Unit
      }
    if (!hasSelection) {
      return mapOf(
        key,
        "deleteSurroundingText" to
          { _, keyboard -> if (forward) keyboard.deleteSurroundingText(0, 1) else keyboard.deleteSurroundingText(1, 0) },
      )
    }
    return mapOf(
      key,
      "commitText" to { _, keyboard -> keyboard.commitText("", 1) },
      "setSelection and deleteSurroundingText" to { view, keyboard ->
        val length = view.selectionEnd - view.selectionStart
        keyboard.setSelection(view.selectionEnd, view.selectionEnd)
        keyboard.deleteSurroundingText(length, 0)
      },
      "commitText over a backward selection" to { view, keyboard ->
        view.setSelection(view.selectionEnd, view.selectionStart)
        keyboard.commitText("", 1)
      },
      "deleteSurroundingText after a backward selection" to { view, keyboard ->
        val start = view.selectionStart
        val end = view.selectionEnd
        view.setSelection(end, start)
        keyboard.setSelection(end, end)
        keyboard.deleteSurroundingText(end - start, 0)
      },
    )
  }

  private fun plainText(view: EnrichedMarkdownTextInputView) = MarkdownSerializer.stripZwsp(view.text.toString())

  private fun offsetIn(
    view: EnrichedMarkdownTextInputView,
    plainOffset: Int,
  ): Int {
    val text = view.text.toString()
    var offset = 0
    var left = plainOffset
    while (offset < text.length && (left > 0 || text[offset] == ZWSP)) {
      if (text[offset++] != ZWSP) left--
    }
    return offset
  }
}
