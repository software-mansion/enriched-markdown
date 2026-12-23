package com.swmansion.enriched.markdown.input

import android.app.Activity
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import android.os.Looper
import android.text.Layout
import android.text.Spannable
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.TextPaint
import android.view.KeyEvent
import android.view.ViewGroup
import android.view.inputmethod.EditorInfo
import android.widget.FrameLayout
import com.facebook.react.bridge.JavaOnlyMap
import com.facebook.react.common.ReactConstants
import com.facebook.react.uimanager.events.Event
import com.swmansion.enriched.markdown.input.editing.MarkdownShortcutsConfig
import com.swmansion.enriched.markdown.input.editing.ZWSP
import com.swmansion.enriched.markdown.input.events.OnChangeStateEvent
import com.swmansion.enriched.markdown.input.formatting.InputFormatter
import com.swmansion.enriched.markdown.input.formatting.MarkdownSerializer
import com.swmansion.enriched.markdown.input.model.BlockRange
import com.swmansion.enriched.markdown.input.model.BlockType
import com.swmansion.enriched.markdown.input.model.InputFormatterStyle
import com.swmansion.enriched.markdown.input.model.InputHeadingStyle
import com.swmansion.enriched.markdown.input.model.StyleType
import com.swmansion.enriched.markdown.input.model.TableState
import com.swmansion.enriched.markdown.input.spans.InputTableHeaderSpan
import com.swmansion.enriched.markdown.input.spans.InputTableRowSpan
import com.swmansion.enriched.markdown.input.spans.InputTableSpan
import com.swmansion.enriched.markdown.input.spans.InputTableTabSpan
import com.swmansion.enriched.markdown.input.spans.InputTableTabStopSpan
import com.swmansion.enriched.markdown.test.EventRecordingContext
import com.swmansion.enriched.markdown.utils.input.MarkdownStyleParser
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotSame
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import kotlin.math.abs
import kotlin.math.ceil

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class TableInputTest {
  private val context: Context = RuntimeEnvironment.getApplication()
  private val events = mutableListOf<Event<*>>()
  private val view =
    EnrichedMarkdownTextInputView(EventRecordingContext.create(context) { event -> events.add(event) }).apply {
      id = 1
      emitMarkdown = true
      setMarkdownStyleFromProps(style())
      afterUpdateTransaction()
    }

  @Test
  fun loadsRowsAsLinesWithATabBetweenTheCells() {
    view.setValueFromJS(TABLE)

    assertEquals("a\tb\nc\td", text())
    assertEquals(
      listOf(Triple(BlockType.TABLE_ROW, 0, 3), Triple(BlockType.TABLE_ROW, 4, 7)),
      view.blockStore.allRanges.map { Triple(it.type, it.start, it.end) },
    )
    assertEquals(listOf(1, 2), view.blockStore.allRanges.map { it.ordinal })
    assertEquals(TABLE, markdown())
  }

  @Test
  fun keepsTheAlignmentOfEachColumnOnEveryRow() {
    val markdown = "| a | b | c |\n| :-- | :-: | --: |\n| d | e | f |"
    view.setValueFromJS(markdown)

    assertEquals(listOf("lcr", "lcr"), view.blockStore.allRanges.map { it.alignments })
    assertEquals(markdown, markdown())
  }

  @Test
  fun keepsTheBlankLinesAroundATableOutOfTheText() {
    view.setValueFromJS("x\n\n$TABLE\n\ny")

    assertEquals("x\na\tb\nc\td\ny", text())
    assertEquals("x\n\n$TABLE\n\ny", markdown())
  }

  @Test
  fun anchorsARowWithOneEmptyCell() {
    view.setValueFromJS("| a |\n| --- |\n|  |")

    assertEquals("a\n$ZWSP", text())
    assertEquals("| a |\n| --- |\n|  |", markdown())
  }

  @Test
  fun reportsTheCellWithTheCaret() {
    view.setValueFromJS("| a | b |\n| --- | --: |\n| c | d |")

    caret(7)
    assertEquals(TableState(isActive = true, row = 1, column = 1, alignment = "right"), view.tableStateAtCursor())

    events.clear()
    caret(0)
    assertEquals(TableState(isActive = true, row = 0, column = 0, alignment = "none"), view.tableStateAtCursor())
    assertEquals(listOf(TableState(isActive = true, row = 0, column = 0, alignment = "none")), reportedTables())
  }

  @Test
  fun reportsNoTableOnAnyOtherLine() {
    view.setValueFromJS("text\n\n$TABLE")

    caret(1)

    assertEquals(TableState(isActive = false, row = 0, column = 0, alignment = "none"), view.tableStateAtCursor())
  }

  @Test
  fun reportsTheCellAtTheStartOfASelection() {
    view.setValueFromJS(TABLE)

    view.setSelection(2, 7)

    assertEquals(TableState(isActive = true, row = 0, column = 1, alignment = "none"), view.tableStateAtCursor())
  }

  @Test
  fun typesIntoTheCellWithTheCaret() {
    view.setValueFromJS(TABLE)

    caret(1)
    type("x")

    assertEquals("ax\tb\nc\td", text())
    assertEquals("| ax | b |\n| --- | --- |\n| c | d |", markdown())
  }

  @Test
  fun typesIntoAnEmptyCell() {
    view.setValueFromJS("| a |  |\n| --- | --- |\n| c | d |")

    caret(2)
    type("x")

    assertEquals("| a | x |\n| --- | --- |\n| c | d |", markdown())
  }

  @Test
  fun turnsATabOrALineBreakInPastedTextIntoASpace() {
    view.setValueFromJS(TABLE)
    caret(1)
    clipboard().setPrimaryClip(ClipData.newPlainText("", "x\ny"))

    assertTrue(view.onTextContextMenuItem(android.R.id.paste))

    assertEquals("ax y\tb\nc\td", text())
    assertEquals(4, view.selectionStart)
  }

  @Test
  fun turnsATabOrALineBreakInInsertedTextIntoASpace() {
    view.setValueFromJS(TABLE)

    caret(1)
    view.text!!.insert(1, "x\ny\tz")
    assertEquals("ax y z\tb\nc\td", text())

    caret(8)
    view.insertTextAtCursor("p\tq")
    assertEquals("ax y z\tbp q\nc\td", text())
    assertEquals(2, view.blockStore.allRanges.size)
  }

  @Test
  fun turnsAPastedLineBreakIntoASpace() {
    val view = laidOutView(TABLE, width = 2000)
    view.requestFocusProgrammatically()
    view.setSelection(1)
    clipboard().setPrimaryClip(ClipData.newPlainText("", "\n"))

    assertTrue(view.onTextContextMenuItem(android.R.id.pasteAsPlainText))
    assertEquals("a \tb\nc\td", view.text.toString())

    assertTrue(view.onTextContextMenuItem(android.R.id.paste))
    assertEquals("a  \tb\nc\td", view.text.toString())

    view.insertTextAtCursor("x\r\ny")
    assertEquals("a  x y\tb\nc\td", view.text.toString())
    assertEquals(6, view.selectionStart)
  }

  @Test
  fun keepsTheStylesOfTextPastedIntoACellAndDropsItsBlocks() {
    view.setValueFromJS(TABLE)
    caret(1)
    clipboard().setPrimaryClip(MarkdownClipboard.newMarkdownClip("# **x**", "x"))

    assertTrue(view.onTextContextMenuItem(android.R.id.paste))

    assertEquals("| a**x** | b |\n| --- | --- |\n| c | d |", markdown())
  }

  @Test
  fun escapesATypedPipe() {
    view.setValueFromJS(TABLE)

    caret(1)
    type("|")

    assertEquals("| a\\| | b |\n| --- | --- |\n| c | d |", markdown())
  }

  @Test
  fun keepsAMarkdownShortcutInACellAsText() {
    view.markdownShortcuts = MarkdownShortcutsConfig(heading = true, unorderedList = true)
    view.setValueFromJS("|  | b |\n| --- | --- |")

    caret(0)
    type("- ")

    assertEquals("- \tb", text())
    assertEquals(listOf(BlockType.TABLE_ROW), view.blockStore.allRanges.map { it.type })
  }

  @Test
  fun movesToTheEndOfTheNextCellOnReturn() {
    view.setValueFromJS(TABLE)

    caret(0)
    type("\n")

    assertEquals("a\tb\nc\td", text())
    assertEquals(3, caret())
  }

  @Test
  fun movesFromTheLastCellOfARowToTheFirstOfTheNext() {
    view.setValueFromJS(TABLE)

    caret(3)
    type("\n")

    assertEquals(5, caret())
  }

  @Test
  fun addsARowOnReturnInTheLastCell() {
    view.setValueFromJS(TABLE)

    caret(7)
    type("\n")

    assertEquals("a\tb\nc\td\n\t", text())
    assertEquals(8, caret())
    assertEquals(listOf(1, 2, 3), view.blockStore.allRanges.map { it.ordinal })
    assertEquals("$TABLE\n|  |  |", markdown())
  }

  @Test
  fun endsTheTableOnReturnInALastRowWithNothingInIt() {
    view.setValueFromJS(TABLE)

    caret(7)
    type("\n")
    type("\n")

    assertEquals("a\tb\nc\td\n", text())
    assertEquals(8, caret())
    assertFalse(view.tableStateAtCursor().isActive)
    type("x")
    assertEquals("$TABLE\n\nx", markdown())
  }

  @Test
  fun walksThroughAnEmptyRowThatIsNotTheLastOne() {
    view.setValueFromJS("| a | b |\n| --- | --- |\n|  |  |\n| c | d |")

    caret(4)
    type("\n")
    assertEquals(5, caret())
    type("\n")
    assertEquals(7, caret())

    assertEquals("a\tb\n\t\nc\td", text())
  }

  @Test
  fun takesReturnOverASelectionWithoutDeletingIt() {
    view.setValueFromJS(TABLE)

    view.text!!.replace(0, 1, "\n")

    assertEquals("a\tb\nc\td", text())
    assertEquals(3, caret())
    assertEquals(TABLE, markdown())
  }

  @Test
  fun movesBetweenCellsOnTabAndShiftTab() {
    view.setValueFromJS(TABLE)

    caret(0)
    assertTrue(press(KeyEvent.KEYCODE_TAB))
    assertEquals(3, caret())
    press(KeyEvent.KEYCODE_TAB)
    assertEquals(5, caret())
    assertTrue(press(KeyEvent.KEYCODE_TAB, KeyEvent.META_SHIFT_ON))
    assertEquals(3, caret())
    press(KeyEvent.KEYCODE_TAB, KeyEvent.META_SHIFT_ON)
    assertEquals(1, caret())
    assertEquals("a\tb\nc\td", text())
  }

  @Test
  fun leavesShiftTabInTheFirstCellToThePlatform() {
    view.setValueFromJS(TABLE)

    caret(1)
    press(KeyEvent.KEYCODE_TAB, KeyEvent.META_SHIFT_ON)

    assertEquals("a\tb\nc\td", text())
    assertEquals(1, caret())
  }

  @Test
  fun addsARowOnTabInTheLastCellEvenFromAnEmptyRow() {
    view.setValueFromJS(TABLE)

    caret(7)
    press(KeyEvent.KEYCODE_TAB)
    press(KeyEvent.KEYCODE_TAB)
    press(KeyEvent.KEYCODE_TAB)

    assertEquals("a\tb\nc\td\n\t\n\t", text())
  }

  @Test
  fun typesATabOutsideATable() {
    view.setValueFromJS("x\n\n$TABLE")

    caret(1)
    press(KeyEvent.KEYCODE_TAB)

    assertEquals("x\t\na\tb\nc\td", text())
  }

  @Test
  fun movesToTheCellBeforeOnBackspaceAtTheStartOfACell() {
    view.setValueFromJS(TABLE)

    caret(2)
    backspace()

    assertEquals("a\tb\nc\td", text())
    assertEquals(1, caret())
  }

  @Test
  fun movesToTheRowAboveOnBackspaceAtTheStartOfARow() {
    view.setValueFromJS(TABLE)

    caret(4)
    backspace()

    assertEquals("a\tb\nc\td", text())
    assertEquals(3, caret())
  }

  @Test
  fun doesNothingOnBackspaceAtTheStartOfTheTable() {
    view.setValueFromJS("x\n\n$TABLE")

    caret(2)
    backspace()

    assertEquals("x\na\tb\nc\td", text())
    assertEquals(2, caret())
    assertEquals("x\n\n$TABLE", markdown())
  }

  @Test
  fun removesARowWithNothingInItOnBackspace() {
    view.setValueFromJS(TABLE)

    caret(7)
    type("\n")
    backspace()

    assertEquals("a\tb\nc\td", text())
    assertEquals(7, caret())
    assertEquals(TABLE, markdown())
  }

  @Test
  fun removesAnEmptyFirstRowOnBackspaceAndStaysAtTheStartOfTheNext() {
    view.setValueFromJS("|  |  |\n| --- | --- |\n| c | d |")

    caret(0)
    backspace()

    assertEquals("c\td", text())
    assertEquals(0, caret())
    assertEquals("| c | d |\n| --- | --- |", markdown())
  }

  @Test
  fun turnsTheOnlyRowIntoAnEmptyLineOnBackspaceWhenItIsEmpty() {
    view.setValueFromJS("x\n\n|  |  |\n| --- | --- |")

    caret(2)
    backspace()

    assertEquals("x\n", text())
    assertEquals(2, caret())
    assertTrue(view.blockStore.allRanges.isEmpty())
  }

  @Test
  fun takesBackspaceAtTheStartOfACellFromTheSoftKeyboardToo() {
    view.setValueFromJS("| a |  |\n| --- | --- |\n|  |  |")
    val connection = view.onCreateInputConnection(EditorInfo())!!

    caret(2)
    connection.deleteSurroundingText(1, 0)
    assertEquals("a\t\n\t", text())
    assertEquals(1, caret())

    caret(3)
    connection.deleteSurroundingText(1, 0)
    assertEquals("a\t", text())
    assertEquals(2, caret())
  }

  @Test
  fun keepsTheCellsWhenATabIsDeletedBehindTheCaret() {
    view.setValueFromJS(TABLE)

    caret(2)
    view.text!!.delete(1, 2)

    assertEquals("a\tb\nc\td", text())
    assertEquals(1, caret())
    assertEquals(TABLE, markdown())
  }

  @Test
  fun keepsTheTextAfterATableOutOfItOnBackspace() {
    view.setValueFromJS("$TABLE\n\nxy")

    caret(8)
    backspace()

    assertEquals("a\tb\nc\td\nxy", text())
    assertEquals(7, caret())
  }

  @Test
  fun keepsTheTextAfterATableOutOfItFromTheSoftKeyboardToo() {
    view.setValueFromJS("$TABLE\n\nxy")

    caret(8)
    view.onCreateInputConnection(EditorInfo())!!.deleteSurroundingText(1, 0)

    assertEquals("a\tb\nc\td\nxy", text())
    assertEquals(7, caret())
  }

  @Test
  fun keepsATableOutOfTheTextBeforeItOnDelete() {
    view.setValueFromJS("xy\n\n$TABLE")

    caret(2)
    assertTrue(forwardDelete())
    view.onCreateInputConnection(EditorInfo())!!.deleteSurroundingText(0, 1)

    assertEquals("xy\na\tb\nc\td", text())
    assertEquals("xy\n\n$TABLE", markdown())
  }

  @Test
  fun deletesAnEmptyLineBesideATable() {
    view.setValueFromJS("x\n\n\n$TABLE\n\n\ny")
    assertEquals("x\n\na\tb\nc\td\n\ny", text())

    caret(11)
    backspace()
    assertEquals("x\n\na\tb\nc\td\ny", text())
    assertEquals(10, caret())

    caret(2)
    assertFalse(forwardDelete())
    view.onCreateInputConnection(EditorInfo())!!.deleteSurroundingText(0, 1)
    assertEquals("x\na\tb\nc\td\ny", text())
    assertEquals("x\n\n$TABLE\n\ny", markdown())
  }

  @Test
  fun deletesInsideACellOnBackspace() {
    view.setValueFromJS(TABLE)

    caret(3)
    backspace()

    assertEquals("a\t\nc\td", text())
  }

  @Test
  fun keepsADeleteOfSeveralCharactersInsideTheCell() {
    view.setValueFromJS("| a b | c d |\n| --- | --- |")
    val connection = view.onCreateInputConnection(EditorInfo())!!

    caret(5)
    connection.deleteSurroundingText(3, 0)
    assertEquals("a b\t d", text())

    caret(0)
    connection.deleteSurroundingText(0, 6)
    assertEquals("\t d", text())

    caret(2)
    connection.deleteSurroundingTextInCodePoints(2, 0)
    assertEquals("\td", text())
  }

  @Test
  fun forgetsACollapsedSelectionOnceTextIsCommitted() {
    view.setValueFromJS("| ab | cd |\n| --- | --- |")
    val connection = view.onCreateInputConnection(EditorInfo())!!

    connection.setSelection(1, 4)
    connection.setSelection(4, 4)
    connection.commitText("", 1)
    connection.deleteSurroundingText(3, 0)

    assertEquals("ab\td", text())
  }

  @Test
  fun cutsADeleteAcrossCellsOffAtTheCellOfTheCaret() {
    view.setValueFromJS("| ab | cd | ef |\n| --- | --- | --- |")

    caret(4)
    view.text!!.delete(1, 4)
    assertEquals("ab\td\tef", text())
    assertEquals(3, caret())

    caret(3)
    view.text!!.delete(3, 7)
    assertEquals("ab\t\tef", text())
    assertEquals(3, caret())
    assertEquals("| ab |  | ef |\n| --- | --- | --- |", markdown())
  }

  @Test
  fun doesNothingOnDeleteAtTheEndOfACell() {
    view.setValueFromJS(TABLE)
    val connection = view.onCreateInputConnection(EditorInfo())!!

    caret(1)
    assertTrue(forwardDelete())
    connection.deleteSurroundingText(0, 1)
    caret(3)
    assertTrue(forwardDelete())
    connection.deleteSurroundingText(0, 1)

    assertEquals("a\tb\nc\td", text())
  }

  @Test
  fun deletesInsideACellOnDelete() {
    view.setValueFromJS(TABLE)

    caret(0)
    assertFalse(forwardDelete())
    view.onCreateInputConnection(EditorInfo())!!.deleteSurroundingText(0, 1)

    assertEquals("\tb\nc\td", text())
  }

  @Test
  fun emptiesTheSelectedCellsOfARowAndKeepsThemApart() {
    view.setValueFromJS("| ab | cd | ef |\n| --- | --- | --- |")

    view.setSelection(1, 7)
    backspace()

    assertEquals("a\t\tf", text())
    assertEquals(1, caret())
    assertEquals("| a |  | f |\n| --- | --- | --- |", markdown())
  }

  @Test
  fun typesOverASelectionAcrossCellsIntoTheFirstOfThem() {
    view.setValueFromJS("| ab | cd |\n| --- | --- |")

    view.setSelection(1, 4)
    view.text!!.replace(1, 4, "x")

    assertEquals("ax\td", text())
    assertEquals(2, caret())
  }

  @Test
  fun keepsTheStylesAroundCellsEmptiedByASelection() {
    view.setValueFromJS("| **ab** | cd | *ef* |\n| --- | --- | --- |")

    view.setSelection(1, 7)
    view.text!!.replace(1, 7, "x")

    assertEquals("ax\t\tf", text())
    assertEquals("| **ax** |  | *f* |\n| --- | --- | --- |", markdown())
  }

  @Test
  fun insertsOverASelectionAcrossCellsIntoTheFirstOfThem() {
    view.setValueFromJS("| ab | cd |\n| --- | --- |")

    view.setSelection(1, 4)
    view.insertTextAtCursor("**x**")

    assertEquals("ax\td", text())
    assertEquals(2, caret())
    assertEquals("| a**x** | d |\n| --- | --- |", markdown())
  }

  @Test
  fun emptiesTheSelectedCellsOfEveryRowAndKeepsTheRowsApart() {
    view.setValueFromJS("| a | b | c |\n| --- | --- | --- |\n| d | e | f |")

    view.setSelection(1, 9)
    backspace()

    assertEquals("a\t\t\n\t\tf", text())
    assertEquals(listOf(Triple(BlockType.TABLE_ROW, 0, 3), Triple(BlockType.TABLE_ROW, 4, 7)), blocks())
    assertEquals(listOf(0 to 3, 4 to 7), rowSpans().map { view.text!!.getSpanStart(it) to view.text!!.getSpanEnd(it) })
  }

  @Test
  fun emptiesTheCellsOfASelectionDeletedInCodePoints() {
    view.setValueFromJS("| a😀 | b |\n| --- | --- |\n| c | d |")

    view.setSelection(1, 7)
    val connection = view.onCreateInputConnection(EditorInfo())!!
    connection.setSelection(7, 7)
    connection.deleteSurroundingTextInCodePoints(5, 0)

    assertEquals("a\t\n\td", text())
    assertEquals(1, caret())
  }

  @Test
  fun cutsTextAcrossRowsWithoutJoiningThem() {
    val view = laidOutView(TABLE, width = 2000)
    view.requestFocusProgrammatically()

    view.setSelection(2, 5)
    assertTrue(view.onTextContextMenuItem(android.R.id.cut))

    assertEquals("a\t\n\td", view.text.toString())
    assertEquals(2, view.selectionStart)
    val copiedText = clipboard().primaryClip!!.getItemAt(0).text
    assertEquals("b\nc", copiedText.toString())
  }

  @Test
  fun keepsTheBlockAndTheStylesOfALineBesideADeletedPartOfATable() {
    view.setValueFromJS("- x **y**\n\n$TABLE\n\n- p **q**\n  - r")

    view.setSelection(3, 5)
    backspace()
    assertEquals("- x **y**\n\n|  | b |\n| --- | --- |\n| c | d |\n\n- p **q**\n  - r", markdown())

    view.setSelection(8, 13)
    backspace()
    assertEquals("- x **y**\n\n|  | b |\n| --- | --- |\n| c |  |\n\n- **q**\n  - r", markdown())
  }

  @Test
  fun leavesAPlainLineInPlaceOfAHeadingSelectedFromARow() {
    view.setValueFromJS("$TABLE\n\n# hd")

    view.setSelection(6, 10)
    backspace()

    assertEquals("a\tb\nc\t\n", text())
    assertEquals("| a | b |\n| --- | --- |\n| c |  |\n", markdown())
  }

  @Test
  fun deletesASelectedEmptyLineAboveATable() {
    view.setValueFromJS("x\n\n\n$TABLE")

    view.setSelection(2, 3)
    val connection = view.onCreateInputConnection(EditorInfo())!!
    connection.setSelection(3, 3)
    connection.deleteSurroundingText(1, 0)

    assertEquals("x\n\n$TABLE", markdown())
    assertEquals(2, caret())
  }

  @Test
  fun insertsATableInPlaceOfAnEmptyLine() {
    view.insertTable(2, 3)

    assertEquals("\t\t\n\t\t", text())
    assertEquals(0, caret())
    assertEquals(TableState(isActive = true, row = 0, column = 0, alignment = "none"), view.tableStateAtCursor())
    assertEquals(listOf("---", "---"), view.blockStore.allRanges.map { it.alignments })
    assertEquals("|  |  |  |\n| --- | --- | --- |\n|  |  |  |", markdown())
  }

  @Test
  fun insertsATableBelowALineWithText() {
    view.setValueFromJS("text")

    caret(2)
    view.insertTable(1, 2)
    type("a")

    assertEquals("text\na\t", text())
    assertEquals("text\n\n| a |  |\n| --- | --- |", markdown())
  }

  @Test
  fun insertsATableWithOneCell() {
    view.insertTable(1, 1)
    type("a")

    assertEquals("a", text())
    assertEquals("| a |\n| --- |", markdown())
  }

  @Test
  fun anchorsEveryRowOfANewTableWithOneColumn() {
    view.insertTable(3, 1)

    assertEquals("$ZWSP\n$ZWSP\n$ZWSP", text())
    assertEquals(1, caret())
    assertEquals("|  |\n| --- |\n|  |\n|  |", markdown())
  }

  @Test
  fun keepsTheSizeOfANewTableInItsLimits() {
    view.insertTable(0, 100)

    assertEquals("\t".repeat(63), text())
  }

  @Test
  fun insertsNoTableInsideATable() {
    view.setValueFromJS(TABLE)

    caret(1)
    view.insertTable(2, 2)

    assertEquals("a\tb\nc\td", text())
  }

  @Test
  fun addsARowBelowTheOneWithTheCaret() {
    view.setValueFromJS(TABLE)

    caret(1)
    view.insertTableRow()

    assertEquals("a\tb\n\t\nc\td", text())
    assertEquals(4, caret())
    assertEquals(1, view.tableStateAtCursor().row)
  }

  @Test
  fun addsAColumnAfterTheOneWithTheCaret() {
    view.setValueFromJS("| a | b |\n| :-- | --: |\n| c | d |")

    caret(5)
    view.insertTableColumn()

    assertEquals("a\t\tb\nc\t\td", text())
    assertEquals(7, caret())
    assertEquals("| a |  | b |\n| :-- | --- | --: |\n| c |  | d |", markdown())
  }

  @Test
  fun padsAShortRowBeforeAddingAColumn() {
    view.text!!.insert(0, "a\tb\tc\nd\ti")
    for (start in listOf(0, 6)) view.blockStore.setBlock(BlockType.TABLE_ROW, 0, start, start, view.text!!)

    caret(5)
    view.insertTableColumn()

    assertEquals("a\tb\tc\t\nd\ti\t\t", text())
    assertEquals(6, caret())
  }

  @Test
  fun removesTheRowWithTheCaret() {
    view.setValueFromJS("$TABLE\n| e | f |")

    caret(7)
    view.removeTableRow()

    assertEquals("a\tb\ne\tf", text())
    assertEquals(7, caret())

    view.removeTableRow()

    assertEquals("a\tb", text())
    assertEquals(3, caret())
  }

  @Test
  fun makesTheNextRowTheHeaderWhenTheHeaderIsRemoved() {
    view.setValueFromJS(TABLE)

    caret(0)
    view.removeTableRow()

    assertEquals("| c | d |\n| --- | --- |", markdown())
  }

  @Test
  fun removesTheTableWithItsOnlyRow() {
    view.setValueFromJS("x\n\n| a | b |\n| --- | --- |")

    caret(3)
    view.removeTableRow()

    assertEquals("x\n", text())
    assertFalse(view.tableStateAtCursor().isActive)
  }

  @Test
  fun removesTheLastRowOfADocumentWithoutTouchingTheLineAbove() {
    view.setValueFromJS("x\n\n\n$TABLE")

    assertEquals("x\n\na\tb\nc\td", text())
    caret(3)
    view.removeTableRow()
    view.removeTableRow()

    assertEquals("x\n\n", text())
    assertTrue(view.blockStore.allRanges.isEmpty())
  }

  @Test
  fun keepsTheBlockOfTheLineAboveARemovedLastRow() {
    view.setValueFromJS("# x\n\n$TABLE")

    caret(7)
    view.removeTableRow()

    assertEquals("x\na\tb", text())
    assertEquals("# x\n\n| a | b |\n| --- | --- |", markdown())
  }

  @Test
  fun removesTheColumnWithTheCaret() {
    view.setValueFromJS("| a | b | c |\n| :-- | :-: | --: |\n| d | e | f |")

    caret(3)
    view.removeTableColumn()

    assertEquals("| a | c |\n| :-- | --: |\n| d | f |", markdown())
    assertEquals(3, caret())

    view.removeTableColumn()

    assertEquals("| a |\n| :-- |\n| d |", markdown())

    view.removeTableColumn()

    assertEquals("", text())
    assertFalse(view.tableStateAtCursor().isActive)
  }

  @Test
  fun alignsTheColumnWithTheCaretOnEveryRow() {
    view.setValueFromJS(TABLE)

    caret(7)
    view.setTableColumnAlignment("center")

    assertEquals("| a | b |\n| --- | :-: |\n| c | d |", markdown())
    assertEquals("center", view.tableStateAtCursor().alignment)
    assertEquals(listOf("-c", "-c"), view.blockStore.allRanges.map { it.alignments })

    view.setTableColumnAlignment("none")

    assertEquals(TABLE, markdown())
    assertEquals("a\tb\nc\td", text())
  }

  @Test
  fun givesANewRowTheAlignmentsOfItsTable() {
    view.setValueFromJS("| a | b |\n| --- | --: |")

    caret(3)
    type("\n")
    type("c")

    assertEquals(TableState(isActive = true, row = 1, column = 0, alignment = "none"), view.tableStateAtCursor())
    assertEquals("| a | b |\n| --- | --: |\n| c |  |", markdown())
  }

  @Test
  fun doesNothingOutsideATable() {
    view.setValueFromJS("text")

    caret(1)
    view.insertTableRow()
    view.insertTableColumn()
    view.removeTableRow()
    view.removeTableColumn()
    view.setTableColumnAlignment("left")

    assertEquals("text", markdown())
  }

  @Test
  fun leavesTableRowsAloneWhenAnotherBlockIsToggled() {
    view.setValueFromJS(TABLE)

    caret(1)
    view.toggleHeading(1)
    view.toggleUnorderedList()
    view.toggleOrderedList()
    view.toggleBlockquote()
    view.toggleCodeBlock()
    view.toggleTaskList()
    view.indentList()
    view.outdentList()

    assertEquals(TABLE, markdown())
  }

  @Test
  fun changesOnlyTheOtherLinesOfAMixedSelection() {
    view.setValueFromJS("x\n\n$TABLE\n\ny")

    view.setSelection(0, view.text!!.length)
    view.toggleHeading(1)
    assertEquals("# x\n\n$TABLE\n\n# y", markdown())

    view.toggleUnorderedList()
    assertEquals("- x\n\n$TABLE\n\n- y", markdown())
  }

  @Test
  fun turnsABlockOffAgainFromASelectionStartingInATable() {
    view.setValueFromJS("$TABLE\n\nx")

    view.setSelection(0, view.text!!.length)
    view.toggleUnorderedList()
    assertEquals("$TABLE\n\n- x", markdown())
    view.toggleUnorderedList()
    assertEquals("$TABLE\n\nx", markdown())

    view.toggleBlockquote()
    assertEquals("$TABLE\n\n> x", markdown())
    view.toggleBlockquote()
    assertEquals("$TABLE\n\nx", markdown())
  }

  @Test
  fun stylesTextAcrossCellsOneCellAtATime() {
    view.setValueFromJS(TABLE)

    view.setSelection(0, 3)
    view.toggleInlineStyle(StyleType.BOLD)

    assertEquals("| **a** | **b** |\n| --- | --- |\n| c | d |", markdown())
  }

  @Test
  fun copiesPartOfARowAsItsText() {
    view.setValueFromJS("| ab | cd |\n| --- | --- |")

    view.setSelection(0, 2)

    assertEquals("ab", view.markdownForSelectedRange())
  }

  @Test
  fun copiesWholeRowsAsATable() {
    view.setValueFromJS(TABLE)

    view.setSelection(0, 7)
    assertEquals(TABLE, view.markdownForSelectedRange())

    view.setSelection(4, 7)
    assertEquals("| c | d |\n| --- | --- |", view.markdownForSelectedRange())
  }

  @Test
  fun pastesACopiedTableAsATable() {
    clipboard().setPrimaryClip(MarkdownClipboard.newMarkdownClip(ALIGNED_TABLE, "a\tb\nc\td"))

    assertTrue(view.onTextContextMenuItem(android.R.id.paste))

    assertEquals("a\tb\nc\td", text())
    assertEquals(ALIGNED_TABLE, markdown())
  }

  @Test
  fun reportsTheRowOfTheCaretAfterPastingATable() {
    view.insertTextAtCursor(ALIGNED_TABLE)

    assertEquals(listOf(1, 2), view.blockStore.allRanges.map { it.ordinal })
    assertEquals(TableState(isActive = true, row = 1, column = 1, alignment = "right"), reportedTables().last())
  }

  @Test
  fun copiesAPartOfARowWithTheLineBreakAfterItAsText() {
    view.setValueFromJS("$TABLE\n| e | f |")

    view.setSelection(2, 4)
    assertEquals("b\n", view.markdownForSelectedRange())

    view.setSelection(2, 9)
    assertEquals("b\n\n| c | d |\n| --- | --- |\n\ne", view.markdownForSelectedRange())
  }

  @Test
  fun copiesTheEmptyRowsOfATable() {
    val markdown = "|  |\n| --- |\n| a |\n|  |"
    view.setValueFromJS(markdown)

    view.setSelection(1, text().length - 1)
    assertEquals(markdown, view.markdownForSelectedRange())

    view.setSelection(0, text().length)
    assertEquals(markdown, view.markdownForSelectedRange())
  }

  @Test
  fun cutsARowAsATableAndKeepsItsEmptyCells() {
    val markdown = "| ab | cd | ef |\n| --- | --- | --- |"
    view.setValueFromJS(markdown)
    view.setSelection(0, 8)

    assertTrue(view.onTextContextMenuItem(android.R.id.cut))

    assertEquals("\t\t", text())
    assertEquals(markdown, MarkdownClipboard.markdownFromClipboard(context))
    val copiedText = clipboard().primaryClip!!.getItemAt(0).text
    assertEquals("ab\tcd\tef", copiedText.toString())
  }

  @Test
  fun stampsARowSpanOnEveryRowAndAStopPerColumn() {
    view.setValueFromJS(TABLE)

    assertEquals(listOf(0 to 3, 4 to 7), rowSpans().map { view.text!!.getSpanStart(it) to view.text!!.getSpanEnd(it) })
    assertEquals(listOf(true, false), rowSpans().map { it.isHeader })
    assertEquals(listOf(0 to 7), stopSpans().map { view.text!!.getSpanStart(it) to view.text!!.getSpanEnd(it) })
    assertTrue(view.text!!.tabSpans().isEmpty())

    caret(7)
    type("\n")
    view.insertTableColumn()

    assertEquals(3, rowSpans().size)
    assertEquals(2, stopSpans().size)
    assertEquals(listOf(8, 8, 9), rowSpans().map { it.paddingBelow })
  }

  @Test
  fun removesTheSpansOfARowThatLeftItsTable() {
    view.setValueFromJS(TABLE)

    caret(7)
    type("\n")
    type("\n")

    assertEquals(2, rowSpans().size)
    assertEquals(listOf(7), stopSpans().map { view.text!!.getSpanEnd(it) })
  }

  @Test
  fun keepsTheSpansOfRowsThatDidNotChange() {
    view.setValueFromJS(TABLE)
    val before = rowSpans()
    val stops = stopSpans()

    caret(1)
    type("x")

    assertSame(before[1], rowSpans()[1])
    assertNotSame(before[0], rowSpans()[0])
    assertEquals(stops, stopSpans())
  }

  @Test
  fun keepsTheMeasuredCellsWhenLaidOutAgainForMeasuring() {
    val text = stamped("a\tb\nc\td")
    val formatter = InputFormatter(DENSITY).apply { updateStyle(style()) }
    val rows = listOf(BlockRange(BlockType.TABLE_ROW, 0, 3), BlockRange(BlockType.TABLE_ROW, 4, 7))
    val width = text.table().width

    val sameWidth = SpannableStringBuilder(text)
    formatter.measuring(textPaint(), width).applyBlockFormatting(sameWidth, rows)
    assertEquals(text.rowSpans(), sameWidth.rowSpans())
    assertSame(text.table(), sameWidth.table())

    val narrower = SpannableStringBuilder(text)
    formatter.measuring(textPaint(), width - 1).applyBlockFormatting(narrower, rows)
    assertTrue(narrower.table().wraps)
    assertSame(text.rowSpans()[0].cellWidths, narrower.rowSpans()[0].cellWidths)
  }

  @Test
  fun linesUpTheCellsOfAColumn() {
    val wide = "w".repeat(80)
    val text = stamped("a\tb\n$wide\tc")
    val table = text.table()

    assertFalse(table.wraps)
    assertEquals(ceil(textPaint().measureText(wide)).toInt(), table.columnWidth(0))
    assertEquals(dp(MIN_COLUMN_DP), table.columnWidth(1))
    assertEquals(dp(BORDER_DP + PADDING_H_DP), table.contentStart(0))
    for (row in 0..1) assertEquals(listOf(table.contentStart(0), table.contentStart(1)), text.cellStarts(row))
    assertEquals(
      dp(3 * BORDER_DP + 4 * PADDING_H_DP + MIN_COLUMN_DP) + table.columnWidth(0),
      table.width,
    )
  }

  @Test
  fun givesAnEmptyColumnAMinimumWidth() {
    val text = stamped("\t\n\t")

    assertEquals(dp(MIN_COLUMN_DP), text.table().columnWidth(0))
    assertEquals(dp(MIN_COLUMN_DP + 3 * PADDING_H_DP + 2 * BORDER_DP), text.cellStarts(0)[1])
  }

  @Test
  fun keepsTheCellsOfATableWithoutPaddingOrBordersApart() {
    val wide = "w".repeat(80)
    val text = stamped("$wide\tb", style = style().copy(tableBorderWidth = 0f, tableCellPaddingHorizontal = 0f))

    assertTrue(text.cellStarts(0)[1] > textPaint().measureText(wide))
  }

  @Test
  fun drawsAShortRowWithEmptyCellsAfterItsOwn() {
    val text = stamped("a\tb\tc\nd")

    assertEquals(3, text.table().columns)
    assertEquals(1, text.rowSpans()[1].cellWidths.size)
  }

  @Test
  fun putsTheTextOfAnAlignedColumnInTheMiddleOrAtTheRight() {
    val wide = "w".repeat(80)
    val width = textPaint().measureText(wide)
    val cell = textPaint().measureText("d")

    val right = stamped("$wide\t$wide\nc\td", alignments = "rr")
    for (column in 0..1) {
      val columnEnd = right.table().contentStart(column) + right.table().columnWidth(column)
      assertNear(columnEnd, right.cellStarts(1)[column] + cell)
    }

    val center = stamped("$wide\t$wide\nc\td", alignments = "-c")
    assertEquals(center.table().contentStart(0), center.cellStarts(1)[0])
    assertNear(center.table().contentStart(1) + (width - cell) / 2f, center.cellStarts(1)[1])
  }

  @Test
  fun alignsTheTextOfARightToLeftTableToItsPhysicalSide() {
    val wide = "ש".repeat(80)
    val cell = textPaint().measureText("ג")
    val text = stamped("$wide\t$wide\t$wide\t$wide\nב\tג\tד\tה", alignments = "lrc-")
    val table = text.table()

    assertTrue(table.isRtl)
    val starts = text.cellStarts(1)
    assertNear(table.contentStart(0) + table.columnWidth(0), starts[0] + cell)
    assertEquals(table.contentStart(1), starts[1])
    assertNear(table.contentStart(2) + (table.columnWidth(2) - cell) / 2f, starts[2])
    assertEquals(table.contentStart(3), starts[3])
  }

  @Test
  fun takesTheDirectionOfATableFromItsFirstStrongCharacter() {
    assertFalse(stamped("a\tb\nא\tב").table().isRtl)
    assertTrue(stamped("א\tב\na\tb").table().isRtl)
    assertTrue(stamped("1\t\nא\tb").table().isRtl)
    assertFalse(stamped("1\t\n\t2").table().isRtl)
  }

  @Test
  fun makesOnlyTheHeaderRowBold() {
    val text = stamped("${"w".repeat(80)}\tb\nc\td")
    val header = text.headerSpan()
    val paint = textPaint()

    header.updateMeasureState(paint)

    assertEquals(Typeface.BOLD, paint.typeface.style)
    assertEquals(0 to 82, text.getSpanStart(header) to text.getSpanEnd(header))
  }

  @Test
  fun colorsTheHeaderTextOnlyWhenConfigured() {
    fun headerColor(style: InputFormatterStyle): Int {
      val paint = textPaint()
      stamped("a\tb", style = style).headerSpan().updateDrawState(paint)
      return paint.color
    }

    assertEquals(TEXT_COLOR, headerColor(style()))
    assertEquals(HEADER_TEXT_COLOR, headerColor(style(headerTextColor = HEADER_TEXT_COLOR)))
  }

  @Test
  fun keepsItalicInABoldHeader() {
    val paint = textPaint().apply { typeface = Typeface.create(Typeface.DEFAULT, Typeface.ITALIC) }

    stamped("a\tb").headerSpan().updateDrawState(paint)

    assertEquals(Typeface.BOLD_ITALIC, paint.typeface.style)
  }

  @Test
  fun padsEveryRowAndClosesTheLastOne() {
    val text = stamped("a\tb\nc\td")
    val rows = text.rowSpans()

    fun grown(
      row: InputTableRowSpan,
      start: Int,
      end: Int,
    ) = Paint.FontMetricsInt().also { row.chooseHeight(text, start, end, 0, 0, it) }.let { -it.ascent to it.descent }

    assertEquals(dp(BORDER_DP + PADDING_V_DP) to dp(PADDING_V_DP), grown(rows[0], 0, 4))
    assertEquals(dp(BORDER_DP + PADDING_V_DP) to dp(PADDING_V_DP + BORDER_DP), grown(rows[1], 4, 7))
  }

  @Test
  fun drawsTheHeaderBackgroundAndTheGrid() {
    val text = stamped("a\tb\nc\td")
    val table = text.table()
    val width = table.width.toFloat()
    val border = dp(BORDER_DP).toFloat()

    val header = RecordingCanvas().also { text.tableSpan().drawBackground(it, Paint(), 0, 1000, 10, 30, 50, text, 0, 4, 0) }
    assertEquals(DrawnRect(RectF(0f, 10f, width, 50f), HEADER_COLOR), header.rects.first())
    assertEquals(
      (0..2).map { DrawnRect(RectF(table.columnEdge(it).toFloat(), 10f, table.columnEdge(it) + border, 50f), BORDER_COLOR) } +
        DrawnRect(RectF(0f, 10f, width, 10f + border), BORDER_COLOR),
      header.rects.drop(1),
    )

    val last = RecordingCanvas().also { text.tableSpan().drawBackground(it, Paint(), 0, 1000, 50, 70, 90, text, 4, 7, 1) }
    assertEquals(
      listOf(DrawnRect(RectF(0f, 50f, width, 50f + border), BORDER_COLOR), DrawnRect(RectF(0f, 90f - border, width, 90f), BORDER_COLOR)),
      last.rects.drop(3),
    )
  }

  @Test
  fun drawsEveryRowOfARightToLeftTableFromTheRight() {
    val text = stamped("א\tב\na\tb")
    val canvas = RecordingCanvas()

    text.tableSpan().drawBackground(canvas, Paint(), 0, 1000, 10, 30, 50, text, 0, 4, 0)
    text.tableSpan().drawBackground(canvas, Paint(), 0, 1000, 50, 70, 90, text, 4, 7, 1)

    val width = text.table().width
    assertEquals(RectF(1000f - width, 10f, 1000f, 50f), canvas.rects.first().rect)
    assertEquals(RectF(1000f - width, 50f, 1000f, 50f + dp(BORDER_DP)), canvas.rects[canvas.rects.size - 2].rect)
  }

  @Test
  fun wrapsATableWiderThanTheViewWithABarBetweenItsCells() {
    val text = stamped("${"w".repeat(80)}\tb\nc\td", alignments = "rr", width = dp(100f))
    val gap = dp(BORDER_DP + 2 * PADDING_H_DP)

    assertTrue(text.table().wraps)
    assertTrue(text.getSpans(0, text.length, InputTableTabStopSpan::class.java).isEmpty())
    assertEquals(listOf(dp(BORDER_DP + PADDING_H_DP), dp(BORDER_DP + PADDING_H_DP)), text.rowSpans().map { it.getLeadingMargin(true) })
    assertEquals(listOf(gap, gap), text.tabSpans().map { it.width })

    val bar = RecordingCanvas().also { text.tabSpans()[0].draw(it, text, 80, 81, 200f, 10, 30, 50, Paint()) }
    val barLeft = 200f + dp(PADDING_H_DP)
    assertEquals(listOf(DrawnRect(RectF(barLeft, 10f, barLeft + dp(BORDER_DP), 50f), BORDER_COLOR)), bar.rects)

    val box = RecordingCanvas().also { text.tableSpan().drawBackground(it, Paint(), 0, 200, 10, 30, 50, text, 0, 83, 0) }
    assertEquals(
      listOf(
        DrawnRect(RectF(0f, 10f, 200f, 50f), HEADER_COLOR),
        DrawnRect(RectF(0f, 10f, dp(BORDER_DP).toFloat(), 50f), BORDER_COLOR),
        DrawnRect(RectF(200f - dp(BORDER_DP), 10f, 200f, 50f), BORDER_COLOR),
        DrawnRect(RectF(0f, 10f, 200f, 10f + dp(BORDER_DP)), BORDER_COLOR),
      ),
      box.rects,
    )
  }

  @Test
  fun fitsATableAsWideAsTheView() {
    val fitting = stamped("a\tb").table()

    assertFalse(stamped("a\tb", width = fitting.width).table().wraps)
    assertTrue(stamped("a\tb", width = fitting.width - 1).table().wraps)
  }

  @Test
  fun givesARowOfEmptyCellsTheHeightOfALineOfText() {
    val paint = textPaint()
    val metrics = Paint.FontMetricsInt()

    stamped("\t", width = 1).tabSpans()[0].getSize(paint, "\t", 0, 1, metrics)

    assertEquals(paint.fontMetricsInt.ascent, metrics.ascent)
    assertEquals(paint.fontMetricsInt.descent, metrics.descent)
  }

  @Test
  fun wrapsTheTableWhenTheViewGetsNarrowerThanIt() {
    val view = laidOutView("| ${"w".repeat(80)} | b |\n| --- | --- |", width = 2000)
    val text = view.text!!
    assertFalse(text.table().wraps)

    view.layoutParams = FrameLayout.LayoutParams(40, ViewGroup.LayoutParams.WRAP_CONTENT)
    shadowOf(Looper.getMainLooper()).idle()

    assertTrue(text.table().wraps)
  }

  @Test
  fun putsTheCaretInTheCellThatWasTapped() {
    val view = laidOutView("| a | b |\n| --- | --- |\n| ${"w".repeat(80)} | d |", width = 2000)
    val table = view.text!!.table()
    val y = view.layout!!.getLineBottom(0) / 2f

    assertTrue(view.getOffsetForPosition(table.columnEdge(1) - 2f, y) in 0..1)
    assertTrue(view.getOffsetForPosition(table.columnEdge(1) + 2f, y) in 2..3)
    assertTrue(view.getOffsetForPosition(table.width + 50f, y) in 2..3)
  }

  @Test
  fun putsTheCaretInTheTappedCellOfARightToLeftTable() {
    val view = laidOutView("| א | ב |\n| --- | --- |\n| ${"w".repeat(80)} | d |", width = 2000)
    val layout = view.layout!!
    val table = view.text!!.table()
    val y = (layout.getLineTop(1) + layout.getLineBottom(1)) / 2f

    assertEquals(listOf(Layout.DIR_RIGHT_TO_LEFT, Layout.DIR_RIGHT_TO_LEFT), (0..1).map { layout.getParagraphDirection(it) })
    assertTrue(view.getOffsetForPosition(layout.width - table.columnEdge(1) + 2f, y) in 4..84)
    assertTrue(view.getOffsetForPosition(layout.width - table.columnEdge(1) - 2f, y) in 85..86)
    assertTrue(view.getOffsetForPosition(10f, y) in 85..86)
  }

  @Test
  fun readsTheTableStyle() {
    fun parsed(table: JavaOnlyMap) =
      MarkdownStyleParser.parse(
        JavaOnlyMap.of(
          "link",
          JavaOnlyMap.of("color", 1.0, "underline", true, "backgroundColor", 0.0),
          "spoiler",
          JavaOnlyMap.of("color", 1.0, "backgroundColor", 0.0),
          "table",
          table,
        ),
        context.assets,
      )

    val defaults =
      parsed(
        JavaOnlyMap().apply {
          putDouble("borderColor", BORDER_COLOR.toDouble())
          putDouble("borderWidth", 1.0)
          putDouble("headerBackgroundColor", HEADER_COLOR.toDouble())
          putDouble("cellPaddingHorizontal", 12.0)
          putDouble("cellPaddingVertical", 8.0)
        },
      )
    assertEquals(BORDER_COLOR, defaults.tableBorderColor)
    assertEquals(1f, defaults.tableBorderWidth)
    assertEquals(HEADER_COLOR, defaults.tableHeaderBackgroundColor)
    assertNull(defaults.tableHeaderTextColor)
    assertEquals(12f, defaults.tableCellPaddingHorizontal)
    assertEquals(8f, defaults.tableCellPaddingVertical)

    assertEquals(HEADER_TEXT_COLOR, parsed(JavaOnlyMap.of("headerTextColor", HEADER_TEXT_COLOR.toDouble())).tableHeaderTextColor)
  }

  private fun text() = view.text.toString()

  private fun blocks() = view.blockStore.allRanges.map { Triple(it.type, it.start, it.end) }

  private fun reportedTables() = events.filterIsInstance<OnChangeStateEvent>().map { it.table }

  private fun caret() = view.selectionStart.also { assertEquals(it, view.selectionEnd) }

  private fun caret(offset: Int) = view.setSelection(offset)

  private fun type(text: String) {
    for (char in text) {
      view.text!!.insert(view.selectionStart, char.toString())
    }
  }

  private fun press(
    keyCode: Int,
    metaState: Int = 0,
  ) = view.onKeyDown(keyCode, KeyEvent(0L, 0L, KeyEvent.ACTION_DOWN, keyCode, 0, metaState))

  private fun backspace() = press(KeyEvent.KEYCODE_DEL)

  private fun forwardDelete() = press(KeyEvent.KEYCODE_FORWARD_DEL)

  private fun markdown(): String =
    MarkdownSerializer.serialize(
      view.text.toString(),
      view.allFormattingRangesForSerialization(),
      view.blockStore.allRanges,
    )

  private fun clipboard() = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager

  private fun rowSpans() = view.text!!.rowSpans()

  private fun stopSpans() = view.text!!.run { getSpans(0, length, InputTableTabStopSpan::class.java).toList() }

  private fun Spanned.headerSpan() = getSpans(0, length, InputTableHeaderSpan::class.java).single()

  private fun Spanned.cellStarts(row: Int): List<Int> {
    val rowSpan = rowSpans()[row]
    val stops = getSpans(getSpanStart(rowSpan), getSpanEnd(rowSpan), InputTableTabStopSpan::class.java).map { it.tabStop }.sorted()
    return (listOf(0) + stops).map { rowSpan.leadingMargin + it }
  }

  private fun Spanned.tabSpans() = getSpans(0, length, InputTableTabSpan::class.java).sortedBy { getSpanStart(it) }

  private fun stamped(
    text: String,
    alignments: String = "",
    width: Int = 0,
    style: InputFormatterStyle = style(),
  ): SpannableStringBuilder = stampedTable(text, alignments, width, style, textPaint(), DENSITY)

  private fun laidOutView(
    markdown: String,
    width: Int,
  ): EnrichedMarkdownTextInputView {
    val activity = Robolectric.buildActivity(Activity::class.java).setup().get()
    val root = FrameLayout(activity)
    val view = EnrichedMarkdownTextInputView(activity)
    view.setMarkdownStyleFromProps(style())
    view.afterUpdateTransaction()
    root.addView(view, FrameLayout.LayoutParams(width, ViewGroup.LayoutParams.WRAP_CONTENT))
    activity.setContentView(root)
    view.setValueFromJS(markdown)
    shadowOf(Looper.getMainLooper()).idle()
    return view
  }

  private fun dp(value: Float): Int = (value * DENSITY).toInt()

  private fun textPaint() =
    TextPaint().apply {
      color = TEXT_COLOR
      textSize = TEXT_SIZE
    }

  private fun style(headerTextColor: Int? = null) =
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
      tableBorderColor = BORDER_COLOR,
      tableBorderWidth = BORDER_DP,
      tableHeaderBackgroundColor = HEADER_COLOR,
      tableHeaderTextColor = headerTextColor,
      tableCellPaddingHorizontal = PADDING_H_DP,
      tableCellPaddingVertical = PADDING_V_DP,
    )

  private data class DrawnRect(
    val rect: RectF,
    val color: Int,
  )

  private class RecordingCanvas : Canvas(Bitmap.createBitmap(1, 1, Bitmap.Config.ARGB_8888)) {
    val rects = mutableListOf<DrawnRect>()

    override fun drawRect(
      left: Float,
      top: Float,
      right: Float,
      bottom: Float,
      paint: Paint,
    ) {
      rects += DrawnRect(RectF(left, top, right, bottom), paint.color)
    }
  }

  companion object {
    private const val TABLE = "| a | b |\n| --- | --- |\n| c | d |"
    private const val ALIGNED_TABLE = "| a | b |\n| :-- | --: |\n| c | d |"
    private const val DENSITY = 2f
    private const val TEXT_SIZE = 20f
    private const val BORDER_DP = 1f
    private const val PADDING_H_DP = 12f
    private const val PADDING_V_DP = 8f
    private const val MIN_COLUMN_DP = 24f
    private const val TEXT_COLOR = 0xFF000000.toInt()
    private const val BORDER_COLOR = 0xFFE5E7EB.toInt()
    private const val HEADER_COLOR = 0xFFF3F4F6.toInt()
    private const val HEADER_TEXT_COLOR = 0xFF112233.toInt()
  }
}

internal fun stampedTable(
  text: String,
  alignments: String,
  width: Int,
  style: InputFormatterStyle,
  paint: TextPaint,
  density: Float,
): SpannableStringBuilder = SpannableStringBuilder(text).also { stampTable(it, alignments, width, style, paint, density) }

internal fun stampTable(
  text: Spannable,
  alignments: String,
  width: Int,
  style: InputFormatterStyle,
  paint: TextPaint,
  density: Float,
) {
  val formatter = InputFormatter(density)
  formatter.updateStyle(style)
  formatter.textPaint = paint
  formatter.contentWidth = width
  var lineStart = 0
  val rows =
    text.split('\n').map { line ->
      BlockRange(BlockType.TABLE_ROW, lineStart, lineStart + line.length, alignments = alignments).also { lineStart += line.length + 1 }
    }
  formatter.applyBlockFormatting(text, rows)
}

internal fun Spanned.rowSpans() = getSpans(0, length, InputTableRowSpan::class.java).sortedBy { getSpanStart(it) }

internal fun Spanned.tableSpan() = getSpans(0, length, InputTableSpan::class.java).single()

internal fun Spanned.table() = tableSpan().table

internal fun assertNear(
  expected: Number,
  actual: Number,
) = assertTrue("expected $expected, got $actual", abs(expected.toFloat() - actual.toFloat()) <= 1f)
