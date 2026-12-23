package com.swmansion.enriched.markdown.input

import android.app.Activity
import android.os.Looper
import android.text.Layout
import android.view.ViewGroup
import android.view.inputmethod.EditorInfo
import android.widget.FrameLayout
import com.facebook.react.common.ReactConstants
import com.swmansion.enriched.markdown.input.editing.ZWSP
import com.swmansion.enriched.markdown.input.model.InputFormatterStyle
import com.swmansion.enriched.markdown.input.model.InputHeadingStyle
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import java.io.File

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class TableEditsLayoutTest {
  @Test
  fun laysOutAnEditedTableLikeANewOne() {
    val fixture = File(System.getProperty("enriched.markdown.input.fixtures"), "table-edits.json")
    val cases = JSONObject(fixture.readText()).getJSONArray("cases")

    for (index in 0 until cases.length()) {
      val case = cases.getJSONObject(index)
      val view = laidOutView(case.getString("markdown"))
      assertEquals(case.getString("text"), view.text.toString().replace(ZWSP.toString(), ""))
      val select = case.getJSONArray("select")
      view.setSelection(offsetIn(view, select.getInt(0)), offsetIn(view, select.getInt(1)))

      edit(view, case)

      assertLaidOutLikeNew(case.getString("name"), view)
    }
  }

  @Test
  fun laysOutARowThatLostItsSecondCell() {
    val view = laidOutView("| a | a |\n| --- | --- |\n\nx")
    view.setSelection(1, 5)

    view.onCreateInputConnection(EditorInfo())!!.commitText("k", 1)

    assertLaidOutLikeNew("ak", view)
  }

  private fun assertLaidOutLikeNew(
    name: String,
    view: EnrichedMarkdownTextInputView,
  ) {
    shadowOf(Looper.getMainLooper()).idle()
    val edited = lines(view)
    view.breakStrategy = Layout.BREAK_STRATEGY_BALANCED
    view.breakStrategy = Layout.BREAK_STRATEGY_SIMPLE
    shadowOf(Looper.getMainLooper()).idle()

    assertEquals(name, lines(view), edited)
  }

  private fun edit(
    view: EnrichedMarkdownTextInputView,
    case: JSONObject,
  ) {
    val keyboard = view.onCreateInputConnection(EditorInfo())!!
    when {
      case.has("delete") -> keyboard.commitText("", 1)
      case.has("type") -> keyboard.commitText(case.getString("type"), 1)
      case.has("paste") -> view.insertTextAtCursor(case.getString("paste"))
      else -> case.getJSONArray("insertTable").let { view.insertTable(it.getInt(0), it.getInt(1)) }
    }
  }

  private fun lines(view: EnrichedMarkdownTextInputView): List<List<Int>> {
    val layout = view.layout!!
    return (0 until layout.lineCount).map { line ->
      listOf(layout.getLineTop(line), layout.getLineBottom(line)) +
        (layout.getLineStart(line)..layout.getLineVisibleEnd(line)).map { layout.getPrimaryHorizontal(it).toInt() }
    }
  }

  private fun laidOutView(markdown: String): EnrichedMarkdownTextInputView {
    val activity = Robolectric.buildActivity(Activity::class.java).setup().get()
    val root = FrameLayout(activity)
    val view = EnrichedMarkdownTextInputView(activity)
    view.breakStrategy = Layout.BREAK_STRATEGY_SIMPLE
    view.setMarkdownStyleFromProps(style())
    view.afterUpdateTransaction()
    root.addView(view, FrameLayout.LayoutParams(1000, ViewGroup.LayoutParams.WRAP_CONTENT))
    activity.setContentView(root)
    view.setValueFromJS(markdown)
    shadowOf(Looper.getMainLooper()).idle()
    return view
  }

  private fun style() =
    InputFormatterStyle(
      boldColor = null,
      italicColor = null,
      linkColor = 0,
      linkUnderline = true,
      linkBackgroundColor = 0,
      linkVariants = emptyList(),
      spoilerColor = 0,
      spoilerBackgroundColor = 0,
      headings = List(6) { InputHeadingStyle(null, ReactConstants.UNSET, null) },
      tableBorderWidth = 1f,
      tableCellPaddingHorizontal = 12f,
      tableCellPaddingVertical = 8f,
    )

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
