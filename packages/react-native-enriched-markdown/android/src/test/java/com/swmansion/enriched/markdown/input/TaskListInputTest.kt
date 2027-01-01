package com.swmansion.enriched.markdown.input

import android.app.Activity
import android.content.ClipboardManager
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.os.Looper
import android.text.SpannableStringBuilder
import android.text.TextPaint
import android.text.style.CharacterStyle
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.view.inputmethod.InputMethodManager
import android.widget.FrameLayout
import com.facebook.react.bridge.JavaOnlyMap
import com.facebook.react.common.ReactConstants
import com.facebook.react.uimanager.DisplayMetricsHolder
import com.facebook.react.uimanager.RootView
import com.swmansion.enriched.markdown.input.editing.MarkdownShortcutsConfig
import com.swmansion.enriched.markdown.input.editing.ZWSP
import com.swmansion.enriched.markdown.input.events.OnChangeMarkdownEvent
import com.swmansion.enriched.markdown.input.events.OnChangeStateEvent
import com.swmansion.enriched.markdown.input.formatting.InputFormatter
import com.swmansion.enriched.markdown.input.formatting.MarkdownSerializer
import com.swmansion.enriched.markdown.input.model.BlockRange
import com.swmansion.enriched.markdown.input.model.BlockType
import com.swmansion.enriched.markdown.input.model.FormattingRange
import com.swmansion.enriched.markdown.input.model.InputFormatterStyle
import com.swmansion.enriched.markdown.input.model.InputHeadingStyle
import com.swmansion.enriched.markdown.input.model.StyleType
import com.swmansion.enriched.markdown.input.model.TaskListState
import com.swmansion.enriched.markdown.input.spans.InputTaskListMarkerSpan
import com.swmansion.enriched.markdown.test.EventRecordingContext
import com.swmansion.enriched.markdown.utils.input.MarkdownStyleParser
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class TaskListInputTest {
  private val context: Context =
    RuntimeEnvironment.getApplication().also { DisplayMetricsHolder.initDisplayMetricsIfNotInitialized(it) }
  private val events = mutableListOf<String>()
  private val view =
    EnrichedMarkdownTextInputView(EventRecordingContext.create(context, events)).apply {
      id = 1
      emitMarkdown = true
      setMarkdownStyleFromProps(style())
      afterUpdateTransaction()
    }

  private fun type(text: String) {
    for (char in text) {
      view.text!!.insert(view.selectionStart, char.toString())
    }
  }

  private fun backspace() {
    view.onKeyDown(KeyEvent.KEYCODE_DEL, KeyEvent(KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_DEL))
  }

  private fun markdown(): String =
    MarkdownSerializer.serialize(
      view.text.toString(),
      view.allFormattingRangesForSerialization(),
      view.blockStore.allRanges,
    )

  private fun caretAt(word: String) = view.setSelection(view.text.toString().indexOf(word))

  private fun checkedStates() = view.checkedStates()

  @Test
  fun loadsAndSavesTaskItemsWithTheirStateAndNesting() {
    val markdown = "- [ ] a\n- [x] b\n  - [ ] c\n  - d\n    - [x] e"
    view.setValueFromJS(markdown)

    assertEquals("a\nb\nc\nd\ne", view.text.toString())
    assertEquals(
      listOf(
        Triple(BlockType.TASK_LIST_ITEM, 0, false),
        Triple(BlockType.TASK_LIST_ITEM, 0, true),
        Triple(BlockType.TASK_LIST_ITEM, 1, false),
        Triple(BlockType.UNORDERED_LIST_ITEM, 1, false),
        Triple(BlockType.TASK_LIST_ITEM, 2, true),
      ),
      view.blockStore.allRanges.map { Triple(it.type, it.level, it.checked) },
    )
    assertEquals(markdown, markdown())
  }

  @Test
  fun loadsATaskMarkAfterAnyListMarker() {
    for ((loaded, saved) in listOf("* [X] a" to "- [x] a", "+ [ ] a" to "- [ ] a", "1) [x] a" to "- [x] a")) {
      view.setValueFromJS(loaded)
      assertEquals(saved, markdown())
    }
  }

  @Test
  fun keepsAnEmptyItemAndItsCheckbox() {
    view.setValueFromJS("- [x] a\n- [ ] \n- [x] c")

    assertEquals("a\n${ZWSP}\nc", view.text.toString())
    assertEquals(listOf(true, false, true), checkedStates())
    assertEquals(1, markerSpansStartingAt(2).size)
    assertEquals("- [x] a\n- [ ] \n- [x] c", markdown())
  }

  @Test
  fun copiesTaskItemsWithTheirState() {
    view.setValueFromJS("- [ ] a\n- [x] b\n- [ ] c")
    view.setSelection(2, view.text!!.length)

    assertEquals("- [x] b\n- [ ] c", view.markdownForSelectedRange())
  }

  @Test
  fun pastesTaskItemsWithTheirState() {
    view.setValueFromJS("a")
    view.setSelection(1)
    type("\n")
    val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
    clipboard.setPrimaryClip(MarkdownClipboard.newMarkdownClip("- [x] b\n- [ ] c", "b\nc"))

    assertTrue(view.onTextContextMenuItem(android.R.id.paste))

    assertEquals("a\nb\nc", view.text.toString())
    assertEquals(listOf(true, false), checkedStates())
    assertEquals("a\n- [x] b\n- [ ] c", markdown())
  }

  @Test
  fun insertsTaskItemsWithTheirState() {
    view.setValueFromJS("- [ ] a")
    view.setSelection(1)

    view.insertTextAtCursor("\n- [x] b")

    assertEquals(listOf(false, true), checkedStates())
    assertEquals("- [ ] a\n- [x] b", markdown())
  }

  @Test
  fun turnsParagraphsHeadingsQuotesAndCodeIntoUncheckedItems() {
    view.setValueFromJS("a\n# b\n> c\n```\nd\n```")
    assertEquals("a\nb\nc\nd", view.text.toString())
    view.setSelection(0, view.text!!.length)

    view.toggleTaskList()

    assertEquals(
      List(4) { Triple(BlockType.TASK_LIST_ITEM, 0, false) },
      view.blockStore.allRanges.map { Triple(it.type, it.level, it.checked) },
    )
    assertEquals("- [ ] a\n- [ ] b\n- [ ] c\n- [ ] d", markdown())
  }

  @Test
  fun turnsBulletAndNumberedItemsIntoTasksKeepingTheirDepth() {
    view.setValueFromJS("- a\n  1. b")
    view.setSelection(0, view.text!!.length)

    view.toggleTaskList()

    assertEquals("- [ ] a\n  - [ ] b", markdown())
  }

  @Test
  fun keepsATickedItemTickedWhenTheToggleTurnsOtherLinesIntoItems() {
    view.setValueFromJS("a\n- [x] b\n  - [x] c")
    view.setSelection(0, view.text!!.length)

    view.toggleTaskList()

    assertEquals("- [ ] a\n- [x] b\n  - [x] c", markdown())
  }

  @Test
  fun turnsEveryTouchedLineIntoAParagraphWhenTheFirstIsATask() {
    view.setValueFromJS("- [x] a\n- b\n- [ ] c")
    view.setSelection(0, view.text!!.length)

    view.toggleTaskList()

    assertTrue(view.blockStore.allRanges.isEmpty())
    assertEquals("a\nb\nc", view.text.toString())
  }

  @Test
  fun switchesBetweenTasksAndBullets() {
    view.setValueFromJS("- [x] a")

    view.toggleUnorderedList()
    assertEquals("- a", markdown())

    view.toggleTaskList()
    assertEquals("- [ ] a", markdown())
  }

  @Test
  fun reportsTheTaskItemAtTheCaret() {
    view.setValueFromJS("a\n- [ ] b\n  - [x] c")

    caretAt("c")
    assertEquals(TaskListState(isActive = true, depth = 1, checked = true), view.taskListStateAtCursor())
    assertEquals(false to 0, view.listStateAtCursor(BlockType.UNORDERED_LIST_ITEM))

    caretAt("b")
    assertEquals(TaskListState(isActive = true, depth = 0, checked = false), view.taskListStateAtCursor())

    caretAt("a")
    assertEquals(TaskListState(), view.taskListStateAtCursor())
  }

  @Test
  fun ticksAndUnticksTheItemAtTheCaret() {
    view.setValueFromJS("- [ ] a")

    view.toggleTaskListItemChecked()
    assertEquals("- [x] a", markdown())

    view.toggleTaskListItemChecked()
    assertEquals("- [ ] a", markdown())
  }

  @Test
  fun letsTheFirstTouchedItemDecideForTheWholeSelection() {
    view.setValueFromJS("- [ ] a\n# b\n- [x] c\n- [ ] d")
    assertEquals("a\nb\nc\nd", view.text.toString())

    view.setSelection(0, view.text.toString().indexOf("c") + 1)
    view.toggleTaskListItemChecked()
    assertEquals(listOf(true, true, false), checkedStates())
    assertEquals(BlockType.HEADING_1, view.blockStore.blockStartingAt(2)?.type)

    view.setSelection(view.text.toString().indexOf("b"), view.text!!.length)
    view.toggleTaskListItemChecked()
    assertEquals(listOf(true, false, false), checkedStates())
  }

  @Test
  fun leavesOutALineTheSelectionOnlyReachesTheStartOf() {
    view.setValueFromJS("- [ ] a\n- [ ] b")
    view.setSelection(0, 2)

    view.toggleTaskListItemChecked()

    assertEquals(listOf(true, false), checkedStates())
  }

  @Test
  fun reachesTheEmptyLastItem() {
    view.setValueFromJS("- [ ] a\n- [ ] ")
    view.setSelection(0, 2)

    view.toggleTaskListItemChecked()

    assertEquals(listOf(true, true), checkedStates())
  }

  @Test
  fun restampsOnlyTheTickedItem() {
    view.setValueFromJS("- [ ] a\n- [ ] b\n- [ ] c")
    val before = listOf(0, 2, 4).map { markerSpansStartingAt(it).single() }
    caretAt("b")

    view.toggleTaskListItemChecked()

    val after = listOf(0, 2, 4).map { markerSpansStartingAt(it).single() }
    assertEquals(listOf(true, false, true), before.zip(after) { old, new -> old === new })
    assertTrue(after[1].checked)
  }

  @Test
  fun keepsTheMarkersOfEmptyItemsAroundATickedOne() {
    type("\n\n\na")
    view.setSelection(0, view.text!!.length)
    view.toggleTaskList()
    val markers = { view.text!!.getSpans(0, view.text!!.length, InputTaskListMarkerSpan::class.java).size }
    assertEquals(4, markers())

    for (item in view.blockStore.allRanges.toList()) {
      view.setSelection(item.start)
      view.toggleTaskListItemChecked()
      assertEquals(4, markers())
    }
    assertEquals(listOf(true, true, true, true), checkedStates())
  }

  @Test
  fun leavesTextWithoutTaskItemsAlone() {
    view.setValueFromJS("- a\n# b")
    val before = markdown()
    view.setSelection(0, view.text!!.length)
    events.clear()

    view.toggleTaskListItemChecked()

    assertEquals(before, markdown())
    assertTrue(events.isEmpty())
  }

  @Test
  fun emitsTheMarkdownAndTheStateOfTheTickedItem() {
    view.setValueFromJS("- [ ] a\n- [ ] b")
    caretAt("a")
    events.clear()

    view.toggleTaskListItemChecked()

    assertEquals(listOf(OnChangeMarkdownEvent.EVENT_NAME, OnChangeStateEvent.EVENT_NAME), events)
  }

  @Test
  fun continuesWithAnUncheckedItemAfterATickedOne() {
    view.setValueFromJS("- [x] a")

    type("\nb")

    assertEquals("- [x] a\n- [ ] b", markdown())
  }

  @Test
  fun keepsTheStateOnTheFirstPartOfASplitItem() {
    view.setValueFromJS("- [x] ab")
    view.setSelection(1)

    type("\n")

    assertEquals("- [x] a\n- [ ] b", markdown())
  }

  @Test
  fun keepsTheStateOnTheTextLineWhenReturnIsPressedAtTheItemStart() {
    view.setValueFromJS("- [ ] a\n  - [x] b")
    caretAt("b")

    type("\n")

    assertEquals("a\n${ZWSP}\nb", view.text.toString())
    assertEquals(listOf(Triple(0, false, "a"), Triple(1, false, ""), Triple(1, true, "b")), taskLines())
    assertEquals(view.text.toString().indexOf("b"), view.selectionStart)
    assertEquals("- [ ] a\n  - [ ] \n  - [x] b", markdown())
  }

  @Test
  fun endsTheListOnReturnInAnEmptyItem() {
    view.setValueFromJS("- [x] a")

    type("\n")
    assertEquals("a\n$ZWSP", view.text.toString())
    assertEquals(1, markerSpansStartingAt(2).size)

    type("\n")
    assertEquals("a\n", view.text.toString())
    assertEquals(listOf(true), checkedStates())
    assertEquals(TaskListState(), view.taskListStateAtCursor())
  }

  @Test
  fun outdentsAndThenEndsAnItemOnBackspaceAtItsStart() {
    view.setValueFromJS("- [ ] a\n  - [x] b")
    caretAt("b")

    backspace()
    assertEquals("- [ ] a\n- [x] b", markdown())

    backspace()
    assertEquals(listOf(false), checkedStates())
    assertEquals("a\nb", view.text.toString())
  }

  @Test
  fun keepsTheStateThroughIndentAndOutdent() {
    view.setValueFromJS("- [ ] a\n- [x] b")
    caretAt("b")

    view.indentList()
    assertEquals("- [ ] a\n  - [x] b", markdown())

    view.outdentList()
    assertEquals("- [ ] a\n- [x] b", markdown())

    view.indentList()
    view.onKeyDown(KeyEvent.KEYCODE_TAB, KeyEvent(0L, 0L, KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_TAB, 0, KeyEvent.META_SHIFT_ON))
    assertEquals("- [ ] a\n- [x] b", markdown())
  }

  @Test
  fun keepsTheStateWhenTheItemTextIsDeleted() {
    view.setValueFromJS("- [ ] a\n- [x] b")

    view.text!!.delete(view.text!!.length - 1, view.text!!.length)

    assertEquals("a\n$ZWSP", view.text.toString())
    assertEquals("- [ ] a\n- [x] ", markdown())
  }

  @Test
  fun keepsTheStateWhenTheNextLineIsMergedIntoTheItem() {
    view.setValueFromJS("- [x] a\n\nb")
    assertEquals("a\nb", view.text.toString())
    caretAt("b")

    backspace()
    assertEquals("ab", view.text.toString())
    assertEquals("- [x] ab", markdown())
  }

  @Test
  fun turnsATypedTaskMarkIntoAnItem() {
    for ((mark, checked) in listOf("[ ]" to false, "[]" to false, "[x]" to true, "[X]" to true)) {
      view.setValueFromJS("")
      view.markdownShortcuts = MarkdownShortcutsConfig(taskList = true)

      type("$mark a")

      assertEquals("a", view.text.toString())
      assertEquals(TaskListState(isActive = true, depth = 0, checked = checked), view.taskListStateAtCursor())
    }
  }

  @Test
  fun turnsABulletMarkAndATaskMarkOnAParagraphIntoAnItem() {
    for ((typed, saved) in listOf("- [ ] a" to "- [ ] a", "* [x] a" to "- [x] a", "+ [] a" to "- [ ] a")) {
      view.setValueFromJS("")
      view.markdownShortcuts = MarkdownShortcutsConfig(taskList = true)

      type(typed)

      assertEquals(saved, markdown())
    }
  }

  @Test
  fun turnsATaskMarkOnAListItemIntoAnItemKeepingItsDepth() {
    view.markdownShortcuts = MarkdownShortcutsConfig(unorderedList = true, orderedList = true, taskList = true)
    type("- [ ] a")
    assertEquals("- [ ] a", markdown())

    view.setValueFromJS("- a\n  1. b")
    caretAt("b")
    type("[x] ")

    assertEquals("- a\n  - [x] b", markdown())
  }

  @Test
  fun leavesTaskMarksAsTextWithTheShortcutOff() {
    view.markdownShortcuts = MarkdownShortcutsConfig(unorderedList = true)

    type("[ ] a\n")
    type("- [x] b")

    assertEquals("[ ] a\n[x] b", view.text.toString())
    assertEquals(listOf(BlockType.UNORDERED_LIST_ITEM), view.blockStore.allRanges.map { it.type })
  }

  @Test
  fun leavesOtherMarksOnAListItemAsText() {
    view.markdownShortcuts = MarkdownShortcutsConfig(heading = true, orderedList = true, blockquote = true, taskList = true)

    for (mark in listOf("#", "1.", ">")) {
      view.setValueFromJS("- a")
      view.setSelection(0)

      type("$mark ")

      assertEquals("$mark a", view.text.toString())
      assertEquals(listOf(BlockType.UNORDERED_LIST_ITEM), view.blockStore.allRanges.map { it.type })
    }
  }

  @Test
  fun leavesATaskMarkOnAHeadingAsText() {
    view.markdownShortcuts = MarkdownShortcutsConfig(heading = true, taskList = true)

    type("# [ ] a")

    assertEquals("[ ] a", view.text.toString())
    assertEquals(listOf(BlockType.HEADING_1), view.blockStore.allRanges.map { it.type })
  }

  @Test
  fun drawsTheCheckboxBeforeTheTextSizedFromTheFont() {
    val canvas = RecordingCanvas()
    marker(depth = 0, checked = false).drawOn(canvas)

    val box = canvas.boxes.single()
    val size = 18f
    val stroke = 0.09f * size
    assertEquals(Paint.Style.STROKE, box.style)
    assertEquals(BORDER_COLOR, box.color)
    assertEquals(stroke, box.strokeWidth, 0.001f)
    assertEquals(28f - size + stroke / 2f, box.rect.left, 0.001f)
    assertEquals(28f - stroke / 2f, box.rect.right, 0.001f)
    assertEquals(BASELINE + textPaint().ascent() * 0.36f, box.rect.centerY(), 0.001f)
    assertEquals(RADIUS * DENSITY, box.radius, 0.001f)
    assertTrue(canvas.paths.isEmpty())
  }

  @Test
  fun roundsTheDerivedSizeToWholeDensityIndependentPixels() {
    val canvas = RecordingCanvas()

    marker(depth = 0, checked = true, textSize = 37f).drawOn(canvas)

    val box = canvas.boxes.single().rect
    assertEquals(34f, box.width(), 0.001f)
  }

  @Test
  fun drawsATickedCheckboxFilledWithACheckmark() {
    val canvas = RecordingCanvas()
    marker(depth = 1, checked = true, checkboxSize = 10f).drawOn(canvas)

    val box = canvas.boxes.single()
    assertEquals(Paint.Style.FILL, box.style)
    assertEquals(CHECKED_COLOR, box.color)
    assertEquals(64f - 20f to 64f, box.rect.left to box.rect.right)
    val checkmark = canvas.paths.single()
    assertEquals(Paint.Style.STROKE, checkmark.style)
    assertEquals(CHECKMARK_COLOR, checkmark.color)
    assertEquals(0.12f * 20f, checkmark.strokeWidth, 0.001f)
  }

  @Test
  fun movesTheTextPastACheckboxWiderThanItsSlot() {
    fun drawn(marker: InputTaskListMarkerSpan): RectF {
      val canvas = RecordingCanvas()
      marker.drawOn(canvas)
      return canvas.boxes.single().rect
    }

    val custom = marker(depth = 0, checked = true, checkboxSize = 32f)
    assertEquals(0f to 64f, drawn(custom).let { it.left to it.right })
    assertEquals(72, custom.getLeadingMargin(true))

    val nested = marker(depth = 1, checked = true, checkboxSize = 32f)
    assertEquals(36f to 100f, drawn(nested).let { it.left to it.right })
    assertEquals(108, nested.getLeadingMargin(true))

    val largeText = marker(depth = 0, checked = true, textSize = 50f)
    assertEquals(0f to 46f, drawn(largeText).let { it.left to it.right })
    assertEquals(54, largeText.getLeadingMargin(true))

    assertEquals(36, marker(depth = 0, checked = true).getLeadingMargin(true))
  }

  @Test
  fun mirrorsTheCheckboxOnARightToLeftLine() {
    val canvas = RecordingCanvas()
    marker(depth = 0, checked = true).drawOn(canvas, x = 300, dir = -1)

    val box = canvas.boxes.single().rect
    assertEquals(272f to 290f, box.left to box.right)
  }

  @Test
  fun drawsTheCheckboxOnlyOnTheFirstLineOfTheItem() {
    val text = SpannableStringBuilder("a long item")
    val span = marker(depth = 0, checked = false)
    text.setSpan(span, 0, text.length, 0)
    val canvas = RecordingCanvas()

    span.drawOn(canvas, text = text, start = 7)
    span.drawOn(canvas, text = text, start = 0, first = false)
    assertTrue(canvas.boxes.isEmpty())

    span.drawOn(canvas, text = text, start = 0)
    assertEquals(1, canvas.boxes.size)
  }

  @Test
  fun colorsAndStrikesTickedTextOnlyAsConfigured() {
    fun painted(span: InputTaskListMarkerSpan) = textPaint().apply { span.updateDrawState(this) }.let { it.color to it.isStrikeThruText }

    val unticked = marker(depth = 0, checked = false, checkedTextColor = CHECKED_TEXT_COLOR, strikethrough = true)
    val ticked = marker(depth = 0, checked = true, checkedTextColor = CHECKED_TEXT_COLOR, strikethrough = true)
    assertEquals(TEXT_COLOR to false, painted(unticked))
    assertEquals(CHECKED_TEXT_COLOR to true, painted(ticked))
    assertEquals(TEXT_COLOR to false, painted(marker(depth = 0, checked = true)))
  }

  @Test
  fun keepsTheLinkColorOnATickedItem() {
    val formatter = InputFormatter(DENSITY)
    formatter.updateStyle(style(checkedTextColor = CHECKED_TEXT_COLOR))
    val text = SpannableStringBuilder("a link")
    formatter.applyFormatting(text, listOf(FormattingRange(StyleType.LINK, 2, 6, "https://x.dev")))
    formatter.applyBlockFormatting(text, listOf(BlockRange(BlockType.TASK_LIST_ITEM, 0, 6, checked = true)))

    fun colorAt(index: Int) =
      textPaint().apply { text.getSpans(index, index + 1, CharacterStyle::class.java).forEach { it.updateDrawState(this) } }.color

    assertEquals(CHECKED_TEXT_COLOR, colorAt(0))
    assertEquals(LINK_COLOR, colorAt(3))
  }

  @Test
  fun readsTheTaskListStyle() {
    fun parsed(taskList: JavaOnlyMap) =
      MarkdownStyleParser.parse(
        JavaOnlyMap.of(
          "link",
          JavaOnlyMap.of("color", 1.0, "underline", true, "backgroundColor", 0.0),
          "spoiler",
          JavaOnlyMap.of("color", 1.0, "backgroundColor", 0.0),
          "taskList",
          taskList,
        ),
        context.assets,
      )

    val defaults =
      parsed(
        JavaOnlyMap().apply {
          putDouble("checkedColor", CHECKED_COLOR.toDouble())
          putDouble("borderColor", BORDER_COLOR.toDouble())
          putDouble("checkmarkColor", CHECKMARK_COLOR.toDouble())
          putDouble("checkboxSize", 0.0)
          putDouble("checkboxBorderRadius", 3.0)
          putBoolean("checkedStrikethrough", false)
        },
      )
    assertEquals(CHECKED_COLOR, defaults.taskListCheckedColor)
    assertEquals(BORDER_COLOR, defaults.taskListBorderColor)
    assertEquals(CHECKMARK_COLOR, defaults.taskListCheckmarkColor)
    assertEquals(0f, defaults.taskListCheckboxSize)
    assertEquals(3f, defaults.taskListCheckboxBorderRadius)
    assertNull(defaults.taskListCheckedTextColor)
    assertFalse(defaults.taskListCheckedStrikethrough)

    val custom =
      parsed(JavaOnlyMap.of("checkboxSize", 20.0, "checkedTextColor", CHECKED_TEXT_COLOR.toDouble(), "checkedStrikethrough", true))
    assertEquals(20f, custom.taskListCheckboxSize)
    assertEquals(CHECKED_TEXT_COLOR, custom.taskListCheckedTextColor)
    assertTrue(custom.taskListCheckedStrikethrough)
  }

  @Test
  fun togglesAnItemOnATapOnItsCheckboxWithoutMovingTheCaretOrFocusing() {
    val view = laidOutView("- [ ] a\n- [ ] b")
    view.setSelection(1)

    view.tap(view.dp(SLOT_CENTER_DP), view.lineCenterY(1))

    assertEquals(listOf(false, true), view.checkedStates())
    assertEquals(1, view.selectionStart)
    assertFalse(view.isFocused)
    assertFalse(softInputShown(view))
    assertEquals(1, view.root().startedGestures)

    view.tap(view.dp(SLOT_CENTER_DP), view.lineCenterY(1))
    assertEquals(listOf(false, false), view.checkedStates())
  }

  @Test
  fun treatsATapOnTheItemTextAsBefore() {
    val view = laidOutView("- [ ] a\n- [ ] b")

    view.tap(view.textStart() + 2f, view.lineCenterY(1))

    assertEquals(listOf(false, false), view.checkedStates())
    assertTrue(view.isFocused)
    assertTrue(softInputShown(view))
    assertEquals(0, view.root().startedGestures)
  }

  @Test
  fun hitsOnlyTheSlotOfTheItemsOwnDepth() {
    val view = laidOutView("- [ ] a\n  - [ ] b")

    view.tap(view.dp(SLOT_CENTER_DP), view.lineCenterY(1))
    assertEquals(listOf(false, false), view.checkedStates())

    view.tap(view.dp(SLOT_CENTER_DP + SLOT_WIDTH_DP), view.lineCenterY(1))
    assertEquals(listOf(false, true), view.checkedStates())
  }

  @Test
  fun alsoHitsTheCheckboxFromJustBeforeIt() {
    val view = laidOutView("- [ ] a\n  - [ ] b")

    view.tap(view.dp(SLOT_WIDTH_DP - TAP_SLOP_DP + 1f), view.lineCenterY(1))

    assertEquals(listOf(false, true), view.checkedStates())
  }

  @Test
  fun hitsTheCheckboxFromThePaddingBesideIt() {
    val view = laidOutView("- [ ] a")
    val padding = 16f
    view.setPadding(view.dp(padding).toInt(), 0, 0, 0)
    shadowOf(Looper.getMainLooper()).idle()

    view.tap(view.dp(padding - TAP_SLOP_DP - 1f), view.lineCenterY(0))
    assertEquals(listOf(false), view.checkedStates())

    view.tap(view.dp(padding - TAP_SLOP_DP + 1f), view.lineCenterY(0))
    assertEquals(listOf(true), view.checkedStates())
  }

  @Test
  fun hitsTheWholeOfALargeCheckbox() {
    val view = laidOutView("- [ ] a\n  - [ ] b", checkboxSize = 40f)

    view.tap(view.dp(1f), view.lineCenterY(0))
    assertEquals(listOf(true, false), view.checkedStates())

    view.tap(view.dp(SLOT_WIDTH_DP + 39f), view.lineCenterY(1))
    assertEquals(listOf(true, true), view.checkedStates())
  }

  @Test
  fun leavesATapJustBeforeTheFirstLetterToTheText() {
    val view = laidOutView("- [ ] a")

    view.tap(view.textStart() - view.dp(2f), view.lineCenterY(0))

    assertEquals(listOf(false), view.checkedStates())
    assertTrue(view.isFocused)
  }

  @Test
  fun ignoresAPressWhoseDocumentWasReplaced() {
    val view = laidOutView("- [ ] a")
    val x = view.dp(SLOT_CENTER_DP)
    val y = view.lineCenterY(0)

    view.touch(MotionEvent.ACTION_DOWN, x, y)
    view.setValueFromJS("- [ ] b")
    view.touch(MotionEvent.ACTION_UP, x, y)
    shadowOf(Looper.getMainLooper()).idle()

    assertEquals(listOf(false), view.checkedStates())
  }

  @Test
  fun ignoresCheckboxTapsWhenNotEditable() {
    val view = laidOutView("- [ ] a")
    view.isEnabled = false

    view.tap(view.dp(SLOT_CENTER_DP), view.lineCenterY(0))

    assertEquals(listOf(false), view.checkedStates())
  }

  @Test
  fun doesNotToggleWhenAPressOnTheCheckboxTurnsIntoADrag() {
    val view = laidOutView("- [ ] a")
    val y = view.lineCenterY(0)

    val x = view.dp(SLOT_CENTER_DP)

    view.touch(MotionEvent.ACTION_DOWN, x, y)
    view.touch(MotionEvent.ACTION_MOVE, x + 200f, y)
    view.touch(MotionEvent.ACTION_UP, x + 200f, y)
    shadowOf(Looper.getMainLooper()).idle()

    assertEquals(listOf(false), view.checkedStates())
    assertTrue(view.isFocused)
  }

  private fun laidOutView(
    markdown: String,
    checkboxSize: Float = 0f,
  ): EnrichedMarkdownTextInputView {
    val activity = Robolectric.buildActivity(Activity::class.java).setup().get()
    val root = GestureRecordingRoot(activity).apply { isFocusableInTouchMode = true }
    val view = EnrichedMarkdownTextInputView(activity)
    view.setMarkdownStyleFromProps(style(checkboxSize))
    view.afterUpdateTransaction()
    root.addView(view, FrameLayout.LayoutParams(WIDTH, ViewGroup.LayoutParams.WRAP_CONTENT))
    activity.setContentView(root)
    view.setValueFromJS(markdown)
    shadowOf(Looper.getMainLooper()).idle()
    root.requestFocus()
    return view
  }

  private fun EnrichedMarkdownTextInputView.root() = parent as GestureRecordingRoot

  private fun EnrichedMarkdownTextInputView.checkedStates() =
    blockStore.allRanges.filter { it.type == BlockType.TASK_LIST_ITEM }.map { it.checked }

  private fun EnrichedMarkdownTextInputView.dp(value: Float): Float = value * resources.displayMetrics.density

  private fun EnrichedMarkdownTextInputView.lineCenterY(line: Int): Float {
    val layout = layout!!
    return totalPaddingTop + (layout.getLineTop(line) + layout.getLineBottom(line)) / 2f
  }

  private fun EnrichedMarkdownTextInputView.textStart(): Float = totalPaddingLeft + layout!!.getParagraphLeft(0).toFloat()

  private fun EnrichedMarkdownTextInputView.touch(
    action: Int,
    x: Float,
    y: Float,
  ) {
    val event = MotionEvent.obtain(0L, 0L, action, x, y, 0)
    dispatchTouchEvent(event)
    event.recycle()
  }

  private fun EnrichedMarkdownTextInputView.tap(
    x: Float,
    y: Float,
  ) {
    touch(MotionEvent.ACTION_DOWN, x, y)
    touch(MotionEvent.ACTION_UP, x, y)
    shadowOf(Looper.getMainLooper()).idle()
  }

  private fun softInputShown(view: EnrichedMarkdownTextInputView): Boolean {
    val inputMethodManager = view.context.getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager
    return shadowOf(inputMethodManager).isSoftInputVisible
  }

  private fun taskLines(): List<Triple<Int, Boolean, String>> {
    var lineStart = 0
    return view.text.toString().split('\n').map { line ->
      val block = view.blockStore.blockStartingAt(lineStart)!!
      lineStart += line.length + 1
      Triple(block.level, block.checked, line.replace(ZWSP.toString(), ""))
    }
  }

  private fun markerSpansStartingAt(position: Int): List<InputTaskListMarkerSpan> {
    val text = view.text!!
    return text.getSpans(position, position, InputTaskListMarkerSpan::class.java).filter { text.getSpanStart(it) == position }
  }

  private fun InputTaskListMarkerSpan.drawOn(
    canvas: Canvas,
    x: Int = 0,
    dir: Int = 1,
    text: CharSequence? = null,
    start: Int = 0,
    first: Boolean = true,
  ) = drawLeadingMargin(canvas, textPaint(), x, dir, 0, BASELINE, 60, text, start, start + 1, first, null)

  private fun textPaint() =
    TextPaint().apply {
      color = TEXT_COLOR
      textSize = TEXT_SIZE
    }

  private fun marker(
    depth: Int,
    checked: Boolean,
    checkboxSize: Float = 0f,
    checkedTextColor: Int? = null,
    strikethrough: Boolean = false,
    textSize: Float = TEXT_SIZE,
  ) = InputTaskListMarkerSpan(depth, checked, style(checkboxSize, checkedTextColor, strikethrough), DENSITY, textSize)

  private fun style(
    checkboxSize: Float = 0f,
    checkedTextColor: Int? = null,
    strikethrough: Boolean = false,
  ) = InputFormatterStyle(
    boldColor = null,
    italicColor = null,
    linkColor = LINK_COLOR,
    linkUnderline = true,
    linkBackgroundColor = 0,
    linkVariants = emptyList(),
    spoilerColor = 0,
    spoilerBackgroundColor = 0,
    headings = List(6) { InputHeadingStyle(null, ReactConstants.UNSET, null) },
    taskListCheckedColor = CHECKED_COLOR,
    taskListBorderColor = BORDER_COLOR,
    taskListCheckmarkColor = CHECKMARK_COLOR,
    taskListCheckboxSize = checkboxSize,
    taskListCheckboxBorderRadius = RADIUS,
    taskListCheckedTextColor = checkedTextColor,
    taskListCheckedStrikethrough = strikethrough,
  )

  private class GestureRecordingRoot(
    context: Context,
  ) : FrameLayout(context),
    RootView {
    var startedGestures = 0

    override fun onChildStartedNativeGesture(
      childView: View?,
      ev: MotionEvent,
    ) {
      startedGestures++
    }

    override fun onChildEndedNativeGesture(
      childView: View,
      ev: MotionEvent,
    ) = Unit

    override fun handleException(t: Throwable) = throw t
  }

  private data class DrawnBox(
    val rect: RectF,
    val radius: Float,
    val style: Paint.Style,
    val color: Int,
    val strokeWidth: Float,
  )

  private data class DrawnPath(
    val style: Paint.Style,
    val color: Int,
    val strokeWidth: Float,
  )

  private class RecordingCanvas : Canvas(Bitmap.createBitmap(1, 1, Bitmap.Config.ARGB_8888)) {
    val boxes = mutableListOf<DrawnBox>()
    val paths = mutableListOf<DrawnPath>()

    override fun drawRoundRect(
      rect: RectF,
      rx: Float,
      ry: Float,
      paint: Paint,
    ) {
      boxes += DrawnBox(RectF(rect), rx, paint.style, paint.color, paint.strokeWidth)
    }

    override fun drawPath(
      path: Path,
      paint: Paint,
    ) {
      paths += DrawnPath(paint.style, paint.color, paint.strokeWidth)
    }
  }

  companion object {
    private const val DENSITY = 2f
    private const val TEXT_SIZE = 20f
    private const val BASELINE = 40
    private const val RADIUS = 3f
    private const val WIDTH = 300
    private const val SLOT_WIDTH_DP = 18f
    private const val SLOT_CENTER_DP = 9f
    private const val TAP_SLOP_DP = 8f
    private const val TEXT_COLOR = 0xFF000000.toInt()
    private const val LINK_COLOR = 0xFF0000EE.toInt()
    private const val CHECKED_COLOR = 0xFF2196F3.toInt()
    private const val BORDER_COLOR = 0xFF9E9E9E.toInt()
    private const val CHECKMARK_COLOR = 0xFFFFFFFF.toInt()
    private const val CHECKED_TEXT_COLOR = 0xFF888888.toInt()
  }
}
