package com.swmansion.enriched.markdown.input

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.text.StaticLayout
import android.text.TextPaint
import android.view.KeyEvent
import android.view.View.MeasureSpec
import android.view.inputmethod.EditorInfo
import com.facebook.react.common.ReactConstants
import com.facebook.react.uimanager.DisplayMetricsHolder
import com.swmansion.enriched.markdown.input.editing.ZWSP
import com.swmansion.enriched.markdown.input.events.OnChangeMarkdownEvent
import com.swmansion.enriched.markdown.input.events.OnChangeSelectionEvent
import com.swmansion.enriched.markdown.input.events.OnChangeTextEvent
import com.swmansion.enriched.markdown.input.formatting.MarkdownSerializer
import com.swmansion.enriched.markdown.input.model.BlockType
import com.swmansion.enriched.markdown.input.model.InputFormatterStyle
import com.swmansion.enriched.markdown.input.model.InputHeadingStyle
import com.swmansion.enriched.markdown.input.model.StyleType
import com.swmansion.enriched.markdown.input.spans.InputHorizontalRuleSpan
import com.swmansion.enriched.markdown.test.EventRecordingContext
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import kotlin.math.roundToInt

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class HorizontalRuleInputTest {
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

  private fun forwardDelete() {
    view.onKeyDown(KeyEvent.KEYCODE_FORWARD_DEL, KeyEvent(KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_FORWARD_DEL))
  }

  private fun softKeyboardDelete(
    before: Int,
    after: Int,
  ) {
    view.onCreateInputConnection(EditorInfo())!!.deleteSurroundingText(before, after)
  }

  private fun markdown(): String =
    MarkdownSerializer.serialize(
      view.text.toString(),
      view.allFormattingRangesForSerialization(),
      view.blockStore.allRanges,
    )

  private fun shown(): String = view.text.toString().replace(RULE, '|')

  private fun blocks() = view.blockStore.allRanges.map { it.type to it.start }

  private fun ruleSpans(): List<InputHorizontalRuleSpan> {
    val text = view.text!!
    return text.getSpans(0, text.length, InputHorizontalRuleSpan::class.java).toList()
  }

  private fun caretAt(word: String) = view.setSelection(view.text.toString().indexOf(word))

  private fun clipboard() = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager

  @Test
  fun loadsAndSavesRules() {
    view.setValueFromJS("a\n\n---\n\nb")

    assertEquals("a\n|\n\nb", shown())
    assertEquals(listOf(BlockType.HORIZONTAL_RULE to 2), blocks())
    assertEquals(1, ruleSpans().size)
    assertEquals("a\n\n---\n\nb", markdown())
  }

  @Test
  fun savesEveryRuleSpellingAsDashes() {
    for (loaded in listOf("***", "___", "* * *")) {
      view.setValueFromJS(loaded)
      assertEquals("|", shown())
      assertEquals("---", markdown())
    }
  }

  @Test
  fun drawsAFullWidthLineInTheRuleColorCenteredBetweenTheMargins() {
    view.setValueFromJS("a\n\n---\n\nb")
    val paint = TextPaint(view.paint)
    val layout =
      StaticLayout.Builder
        .obtain(view.text!!, 0, view.text!!.length, paint, WIDTH)
        .setIncludePad(false)
        .build()
    val canvas = RecordingCanvas()

    layout.draw(canvas)

    val density = view.resources.displayMetrics.density
    val marginTop = (MARGIN_TOP * density).roundToInt()
    val marginBottom = (MARGIN_BOTTOM * density).roundToInt()
    val rule = canvas.rects.single()
    assertEquals(RULE_COLOR, rule.color)
    assertEquals(0f to WIDTH.toFloat(), rule.rect.left to rule.rect.right)
    assertEquals(THICKNESS * density, rule.rect.height(), 0.001f)
    val top = layout.getLineTop(1) + marginTop
    val bottom = layout.getLineBottom(1) - marginBottom
    assertEquals((top + bottom) / 2f, rule.rect.centerY(), 0.001f)
    val bodyLineHeight = layout.getLineBottom(0) - layout.getLineTop(0)
    assertEquals(bodyLineHeight + marginTop + marginBottom, layout.getLineBottom(1) - layout.getLineTop(1))
    assertEquals(0, ruleSpans().single().getSize(paint, view.text, 2, 3, null))
  }

  @Test
  fun drawsInTheViewWithoutThrowing() {
    view.setValueFromJS("a\n\n---\n\nb")
    view.measure(
      MeasureSpec.makeMeasureSpec(WIDTH, MeasureSpec.EXACTLY),
      MeasureSpec.makeMeasureSpec(0, MeasureSpec.UNSPECIFIED),
    )
    view.layout(0, 0, WIDTH, view.measuredHeight)

    view.draw(Canvas(Bitmap.createBitmap(WIDTH, view.measuredHeight.coerceAtLeast(1), Bitmap.Config.ARGB_8888)))
  }

  @Test
  fun pastesPlainDashesFromAnotherAppAsARule() {
    view.setValueFromJS("")
    clipboard().setPrimaryClip(ClipData.newPlainText("text", "---"))

    assertTrue(view.onTextContextMenuItem(android.R.id.paste))

    assertEquals("|", shown())
    assertEquals(listOf(BlockType.HORIZONTAL_RULE to 0), blocks())
    assertEquals(1, ruleSpans().size)
    assertEquals("---", markdown())
  }

  @Test
  fun pastesMarkdownWithRules() {
    view.setValueFromJS("a")
    view.setSelection(1)
    clipboard().setPrimaryClip(MarkdownClipboard.newMarkdownClip("\n---\n# b", "---\nb"))

    assertTrue(view.onTextContextMenuItem(android.R.id.paste))

    assertEquals("a\n\n---\n# b", markdown())
  }

  @Test
  fun pastingARuleInsideALineSplitsTheLineAroundItAndBothHalvesKeepTheBlock() {
    view.setValueFromJS("- abcd")
    view.setSelection(2)

    view.insertTextAtCursor("---")

    assertEquals("ab\n|\ncd", shown())
    assertEquals(
      listOf(BlockType.UNORDERED_LIST_ITEM to 0, BlockType.HORIZONTAL_RULE to 3, BlockType.UNORDERED_LIST_ITEM to 5),
      blocks(),
    )
    assertEquals(5, view.selectionStart)
    assertEquals("- ab\n---\n- cd", markdown())

    for ((loaded, saved) in listOf("# abcd" to "# ab\n---\n# cd", "- [x] abcd" to "- [x] ab\n---\n- [ ] cd")) {
      view.setValueFromJS(loaded)
      caretAt("cd")
      clipboard().setPrimaryClip(ClipData.newPlainText("text", "---"))

      assertTrue(view.onTextContextMenuItem(android.R.id.paste))

      assertEquals(loaded, saved, markdown())
    }
  }

  @Test
  fun pastingARuleAtTheStartOfALineKeepsTheLineBlockBelowIt() {
    view.setValueFromJS("- [x] ab")
    view.setSelection(0)

    view.insertTextAtCursor("---")

    assertEquals("|\nab", shown())
    assertEquals(2, view.selectionStart)
    assertEquals("---\n- [x] ab", markdown())
  }

  @Test
  fun pastingARuleOnAnEmptyListItemReplacesTheItem() {
    view.setValueFromJS("- a\n- ")
    view.setSelection(view.text!!.length)

    view.insertTextAtCursor("---")

    assertEquals("a\n|", shown())
    assertEquals("- a\n---", markdown())
  }

  @Test
  fun typingAfterARuleStartsANewLineBelowIt() {
    view.setValueFromJS("a\n\n---")
    view.setSelection(view.text!!.length)

    type("xy")

    assertEquals("a\n|\nxy", shown())
    assertEquals(view.text!!.length, view.selectionStart)
    assertEquals(listOf(BlockType.HORIZONTAL_RULE to 2), blocks())
    assertEquals("a\n\n---\nxy", markdown())
  }

  @Test
  fun typingBeforeARuleStartsANewLineAboveIt() {
    view.setValueFromJS("---")
    view.setSelection(0)

    type("xy")

    assertEquals("xy\n|", shown())
    assertEquals(2, view.selectionStart)
    assertEquals(listOf(BlockType.HORIZONTAL_RULE to 3), blocks())
    assertEquals(1, ruleSpans().size)
  }

  @Test
  fun returnAfterARuleAddsAnEmptyLineBelowAndBeforeItAbove() {
    view.setValueFromJS("---")
    view.setSelection(1)
    type("\n")
    assertEquals("|\n", shown())
    assertEquals(2, view.selectionStart)

    view.setSelection(0)
    type("\n")
    assertEquals("\n|\n", shown())
    assertEquals(1, view.selectionStart)
    assertEquals(listOf(BlockType.HORIZONTAL_RULE to 1), blocks())
  }

  @Test
  fun backspaceAfterThePlaceholderLeavesAnEmptyParagraph() {
    view.setValueFromJS("a\n\n---\n\nb")
    view.setSelection(3)

    backspace()

    assertEquals("a\n\n\nb", view.text.toString())
    assertTrue(view.blockStore.allRanges.isEmpty())
    assertTrue(ruleSpans().isEmpty())
  }

  @Test
  fun backspaceAtTheStartOfTheLineBelowRemovesTheRuleLine() {
    view.setValueFromJS("a\n\n---\n# b")
    caretAt("b")

    backspace()

    assertEquals("a\nb", view.text.toString())
    assertEquals(2, view.selectionStart)
    assertEquals(listOf(BlockType.HEADING_1 to 2), blocks())
    assertEquals("a\n# b", markdown())
  }

  @Test
  fun softKeyboardBackspaceBelowARuleRemovesTheRuleLine() {
    view.setValueFromJS("---\n- b")
    caretAt("b")

    softKeyboardDelete(1, 0)

    assertEquals("b", view.text.toString())
    assertEquals(0, view.selectionStart)
    assertEquals("- b", markdown())
  }

  @Test
  fun backspaceOnAnEmptyListItemBelowARuleRemovesTheRuleLine() {
    view.setValueFromJS("---\n- ")
    view.setSelection(view.text!!.length)

    backspace()

    assertEquals("$ZWSP", view.text.toString())
    assertEquals(listOf(BlockType.UNORDERED_LIST_ITEM to 0), blocks())
  }

  @Test
  fun forwardDeleteAtTheEndOfTheLineAboveRemovesTheRuleLine() {
    view.setValueFromJS("# a\n---\nb")
    view.setSelection(1)

    forwardDelete()

    assertEquals("a\nb", view.text.toString())
    assertEquals(1, view.selectionStart)
    assertEquals("# a\nb", markdown())

    view.setValueFromJS("a\n\n---")
    view.setSelection(1)
    softKeyboardDelete(0, 1)
    assertEquals("a", view.text.toString())
    assertEquals("a", markdown())
  }

  @Test
  fun backspaceAtTheStartOfARuleLineOnlyMovesTheCaretUp() {
    view.setValueFromJS("# a\n---\n---")
    view.setSelection(2)
    events.clear()

    backspace()

    assertEquals("a\n|\n|", shown())
    assertEquals(listOf(BlockType.HEADING_1 to 0, BlockType.HORIZONTAL_RULE to 2, BlockType.HORIZONTAL_RULE to 4), blocks())
    assertEquals(1, view.selectionStart)
    assertTrue(OnChangeTextEvent.EVENT_NAME !in events)

    view.setSelection(4)
    softKeyboardDelete(1, 0)
    assertEquals("a\n|\n|", shown())
    assertEquals(3, view.selectionStart)

    view.setSelection(0)
    view.setValueFromJS("---\nb")
    view.setSelection(0)
    backspace()
    assertEquals("|\nb", shown())
    assertEquals(0, view.selectionStart)
  }

  @Test
  fun forwardDeleteAtTheEndOfARuleLineChangesNothing() {
    view.setValueFromJS("---\n# b")
    view.setSelection(1)

    forwardDelete()
    softKeyboardDelete(0, 1)

    assertEquals("|\nb", shown())
    assertEquals(1, view.selectionStart)
    assertEquals("---\n# b", markdown())
  }

  @Test
  fun deletingASelectionTakesTheRuleWithIt() {
    view.setValueFromJS("ab\n\n---\ncd")
    view.setSelection(1, 6)

    view.text!!.delete(1, 6)

    assertEquals("ad", view.text.toString())
    assertTrue(view.blockStore.allRanges.isEmpty())
    assertEquals("ad", markdown())
  }

  @Test
  fun insertOnAnEmptyLastLineTurnsItIntoARuleAndAddsALine() {
    view.setValueFromJS("a")
    view.setSelection(1)
    type("\n")
    events.clear()

    view.insertHorizontalRule()

    assertEquals("a\n|\n", shown())
    assertEquals(4, view.selectionStart)
    assertEquals(listOf(BlockType.HORIZONTAL_RULE to 2), blocks())
    assertEquals(1, ruleSpans().size)
    assertEquals("a\n\n---\n", markdown())
    assertTrue(
      events.containsAll(
        listOf(
          OnChangeTextEvent.EVENT_NAME,
          OnChangeMarkdownEvent.EVENT_NAME,
          OnChangeSelectionEvent.EVENT_NAME,
        ),
      ),
    )
  }

  @Test
  fun insertOnAnEmptyLineInTheMiddleTurnsItIntoARule() {
    view.setValueFromJS("a")
    view.setSelection(1)
    type("\n\nb")
    view.setSelection(2)

    view.insertHorizontalRule()

    assertEquals("a\n|\nb", shown())
    assertEquals(4, view.selectionStart)
  }

  @Test
  fun insertOnAnEmptyListItemReplacesTheItem() {
    view.setValueFromJS("- a\n- ")
    view.setSelection(view.text!!.length)

    view.insertHorizontalRule()

    assertEquals("a\n|\n", shown())
    assertEquals(listOf(BlockType.UNORDERED_LIST_ITEM to 0, BlockType.HORIZONTAL_RULE to 2), blocks())
    assertEquals(4, view.selectionStart)
  }

  @Test
  fun insertAtTheStartOfALinePutsTheRuleAboveIt() {
    view.setValueFromJS("# ab")
    view.setSelection(0)

    view.insertHorizontalRule()

    assertEquals("|\nab", shown())
    assertEquals(listOf(BlockType.HORIZONTAL_RULE to 0, BlockType.HEADING_1 to 2), blocks())
    assertEquals(2, view.selectionStart)
    assertEquals("---\n# ab", markdown())
  }

  @Test
  fun insertAtTheEndOfALinePutsTheRuleAndAnEmptyLineBelowIt() {
    view.setValueFromJS("- ab\n- c")
    view.setSelection(2)

    view.insertHorizontalRule()

    assertEquals("ab\n|\n\nc", shown())
    assertEquals(5, view.selectionStart)
    assertEquals(
      listOf(BlockType.UNORDERED_LIST_ITEM to 0, BlockType.HORIZONTAL_RULE to 3, BlockType.UNORDERED_LIST_ITEM to 6),
      blocks(),
    )
  }

  @Test
  fun insertInsideALineSplitsItAndTheTextAfterKeepsTheBlock() {
    for ((loaded, saved) in listOf(
      "- abcd" to "- ab\n---\n- cd",
      "# abcd" to "# ab\n---\n# cd",
      "> abcd" to "> ab\n---\n> cd",
      "- [x] abcd" to "- [x] ab\n---\n- [ ] cd",
    )) {
      view.setValueFromJS(loaded)
      caretAt("cd")

      view.insertHorizontalRule()

      assertEquals(loaded, "ab\n|\ncd", shown())
      assertEquals(loaded, 5, view.selectionStart)
      assertEquals(loaded, saved, markdown())
    }
  }

  @Test
  fun insertReplacesTheSelectionFirst() {
    view.setValueFromJS("abXXcd")
    view.setSelection(2, 4)

    view.insertHorizontalRule()

    assertEquals("ab\n|\ncd", shown())
  }

  @Test
  fun insertDoesNothingOnACodeLine() {
    view.setValueFromJS("```\nab\n```")
    view.setSelection(1)

    view.insertHorizontalRule()

    assertEquals("ab", view.text.toString())
    assertEquals(listOf(BlockType.CODE_BLOCK to 0), blocks())
  }

  @Test
  fun copiesARuleAsDashesInBothFlavors() {
    view.setValueFromJS("a\n\n---\n\nb")
    view.setSelection(0, view.text!!.length)

    assertTrue(view.onTextContextMenuItem(android.R.id.copy))

    val clip = clipboard().primaryClip!!
    assertEquals("a\n---\n\nb", clip.getItemAt(0).text.toString())
    assertEquals("a\n\n---\n\nb", MarkdownClipboard.markdownFromClipboard(context))
  }

  @Test
  fun blockTogglesSkipRuleLines() {
    view.setValueFromJS("a\n\n---\nb")
    view.setSelection(0, view.text!!.length)

    view.toggleHeading(2)
    assertEquals("## a\n---\n## b", markdown())

    view.toggleHeading(2)
    assertEquals("a\n\n---\nb", markdown())

    view.toggleUnorderedList()
    view.toggleBlockquote()
    view.toggleCodeBlock()
    view.toggleTaskList()
    assertEquals(BlockType.HORIZONTAL_RULE, view.blockStore.blockStartingAt(2)?.type)

    view.setValueFromJS("---")
    view.setSelection(1)
    view.toggleOrderedList()
    view.toggleHeading(1)
    view.indentList()
    assertEquals(listOf(BlockType.HORIZONTAL_RULE to 0), blocks())
    assertEquals("---", markdown())
  }

  @Test
  fun inlineStylesSkipThePlaceholder() {
    view.setValueFromJS("a\n\n---\nb")
    view.setSelection(0, view.text!!.length)

    view.toggleInlineStyle(StyleType.BOLD)

    val bold = view.formattingStore.allRanges.filter { it.type == StyleType.BOLD }
    assertTrue(bold.none { it.start <= 2 && it.end > 2 })
    assertEquals("**a**\n\n---\n**b**", markdown())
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
      thematicBreakColor = RULE_COLOR,
      thematicBreakHeight = THICKNESS,
      thematicBreakMarginTop = MARGIN_TOP.toFloat(),
      thematicBreakMarginBottom = MARGIN_BOTTOM.toFloat(),
    )

  private class DrawnRect(
    val rect: RectF,
    val color: Int,
  )

  private class RecordingCanvas : Canvas(Bitmap.createBitmap(WIDTH, WIDTH, Bitmap.Config.ARGB_8888)) {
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
    private const val RULE = '￼'
    private const val RULE_COLOR = 0xFF112233.toInt()
    private const val THICKNESS = 3f
    private const val MARGIN_TOP = 6
    private const val MARGIN_BOTTOM = 10
    private const val WIDTH = 300
  }
}
