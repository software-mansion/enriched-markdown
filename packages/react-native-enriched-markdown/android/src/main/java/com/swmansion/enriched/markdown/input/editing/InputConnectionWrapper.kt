package com.swmansion.enriched.markdown.input.editing

import android.view.KeyEvent
import android.view.inputmethod.BaseInputConnection
import android.view.inputmethod.InputConnection
import com.swmansion.enriched.markdown.input.EnrichedMarkdownTextInputView
import android.view.inputmethod.InputConnectionWrapper as AndroidInputConnectionWrapper

/**
 * Intercepts IME traffic for two purposes: atomic link deletion (a backspace
 * right after a link removes the whole link) and the `onKeyPress` event.
 *
 * Key derivation mirrors React Native's ReactEditTextInputConnectionWrapper.
 * Soft keyboards don't report discrete key presses; the pressed key is inferred
 * from InputConnection side effects:
 * - [setComposingText] receives the whole composing region, not a one-character
 *   diff, so the key is derived from cursor movement: a cursor that moved
 *   backwards (or stayed put while collapsing a selection) means "Backspace",
 *   otherwise the key is the character left of the cursor.
 * - [commitText] with an empty string means "Backspace"; short strings (a char,
 *   or a surrogate pair) are the key itself; longer strings are autocomplete
 *   insertions, not key presses.
 * - [deleteSurroundingText] is a backspace with nothing to compose.
 * - [sendKeyEvent] is used by some keyboards (e.g. SwiftKey) for delete/enter
 *   and by number-pad keys.
 * IMEs wrap composed-word commits in a batch edit that ends with the actual
 * user input, so during a batch only the last inferred key is emitted at
 * [endBatchEdit]. Newlines are normalized to "Enter".
 */
class InputConnectionWrapper(
  target: InputConnection,
  private val editText: EnrichedMarkdownTextInputView,
) : AndroidInputConnectionWrapper(target, false) {
  var isBatchEdit = false
    private set

  private var pendingKey: String? = null

  // Some keyboards delete a selection by moving the caret to its end and deleting back from there.
  private var collapsedSelection: Pair<Int, Int>? = null

  override fun beginBatchEdit(): Boolean {
    isBatchEdit = true
    return super.beginBatchEdit()
  }

  override fun endBatchEdit(): Boolean {
    isBatchEdit = false
    pendingKey?.let {
      dispatchKeyPress(it)
      pendingKey = null
    }
    return super.endBatchEdit()
  }

  override fun setComposingText(
    text: CharSequence,
    newCursorPosition: Int,
  ): Boolean {
    collapsedSelection = null
    val previousSelectionStart = editText.selectionStart
    val previousSelectionEnd = editText.selectionEnd

    val consumed = deletesSelectedCells(text) || super.setComposingText(text, newCursorPosition)

    val currentSelectionStart = editText.selectionStart
    val noPreviousSelection = previousSelectionStart == previousSelectionEnd
    val cursorDidNotMove = currentSelectionStart == previousSelectionStart
    val cursorMovedBackwardsOrAtBeginningOfInput =
      currentSelectionStart < previousSelectionStart || currentSelectionStart <= 0

    val key =
      if (cursorMovedBackwardsOrAtBeginningOfInput || (!noPreviousSelection && cursorDidNotMove)) {
        BACKSPACE_KEY_VALUE
      } else {
        codePointBeforeCursor(currentSelectionStart)
      }
    if (key.isNotEmpty()) {
      dispatchKeyPressOrEnqueue(key)
    }
    return consumed
  }

  private fun codePointBeforeCursor(cursor: Int): String {
    val content = editText.text ?: return ""
    val end = cursor.coerceAtMost(content.length)
    if (end < 1) return ""
    return String(Character.toChars(Character.codePointBefore(content, end)))
  }

  override fun commitText(
    text: CharSequence,
    newCursorPosition: Int,
  ): Boolean {
    collapsedSelection = null
    val key = text.toString()
    if (key.length <= 2) {
      dispatchKeyPressOrEnqueue(key.ifEmpty { BACKSPACE_KEY_VALUE })
    }
    return deletesSelectedCells(text) || super.commitText(text, newCursorPosition)
  }

  private fun deletesSelectedCells(replacement: CharSequence): Boolean {
    val editable = editText.text ?: return false
    if (replacement.isNotEmpty() || BaseInputConnection.getComposingSpanStart(editable) >= 0) return false
    val (start, end) = selectedRange()
    return editText.deleteKeepingTables(start, end)
  }

  private fun selectedRange(): Pair<Int, Int> =
    minOf(editText.selectionStart, editText.selectionEnd) to maxOf(editText.selectionStart, editText.selectionEnd)

  override fun setSelection(
    start: Int,
    end: Int,
  ): Boolean {
    val selection = selectedRange()
    val consumed = super.setSelection(start, end)
    collapsedSelection = selection.takeIf { start == end && it.first < it.second && (start == it.first || start == it.second) }
    return consumed
  }

  private fun deletesCollapsedSelection(
    beforeLength: Int,
    afterLength: Int,
    inCodePoints: Boolean,
  ): Boolean {
    val (start, end) = collapsedSelection ?: return false
    collapsedSelection = null
    val editable = editText.text ?: return false
    if (end > editable.length) return false
    val length = if (inCodePoints) Character.codePointCount(editable, start, end) else end - start
    val deleted =
      when (editText.selectionStart) {
        end -> length to 0
        start -> 0 to length
        else -> return false
      }
    return deleted == beforeLength to afterLength && editText.deleteKeepingTables(start, end)
  }

  override fun deleteSurroundingText(
    beforeLength: Int,
    afterLength: Int,
  ): Boolean {
    dispatchKeyPress(BACKSPACE_KEY_VALUE)
    if (deletesCollapsedSelection(beforeLength, afterLength, inCodePoints = false)) return true
    val (before, after) = editText.deleteLengthsKeepingTableCells(beforeLength, afterLength, inCodePoints = false) ?: return true
    if (before == 1 && after == 0 && (editText.deleteLinkBeforeCursor() || editText.handleBlockBackspace())) {
      return true
    }
    return super.deleteSurroundingText(before, after)
  }

  override fun deleteSurroundingTextInCodePoints(
    beforeLength: Int,
    afterLength: Int,
  ): Boolean {
    if (deletesCollapsedSelection(beforeLength, afterLength, inCodePoints = true)) return true
    val (before, after) = editText.deleteLengthsKeepingTableCells(beforeLength, afterLength, inCodePoints = true) ?: return true
    return super.deleteSurroundingTextInCodePoints(before, after)
  }

  override fun sendKeyEvent(event: KeyEvent): Boolean {
    if (event.action == KeyEvent.ACTION_DOWN) {
      val isNumberKey = event.unicodeChar in 48..57
      when (event.keyCode) {
        KeyEvent.KEYCODE_DEL -> dispatchKeyPress(BACKSPACE_KEY_VALUE)
        KeyEvent.KEYCODE_ENTER -> dispatchKeyPress(ENTER_KEY_VALUE)
        else -> if (isNumberKey) dispatchKeyPress(event.number.toString())
      }
      if (event.keyCode == KeyEvent.KEYCODE_DEL && editText.deleteLinkBeforeCursor()) {
        return true
      }
    }
    return super.sendKeyEvent(event)
  }

  private fun dispatchKeyPressOrEnqueue(key: String) {
    if (isBatchEdit) {
      pendingKey = key
    } else {
      dispatchKeyPress(key)
    }
  }

  private fun dispatchKeyPress(key: String) {
    val resolved =
      when (key) {
        NEWLINE_RAW_VALUE -> ENTER_KEY_VALUE
        TAB_RAW_VALUE -> TAB_KEY_VALUE
        else -> key
      }
    editText.eventEmitter.emitKeyPress(resolved)
  }

  companion object {
    private const val NEWLINE_RAW_VALUE = "\n"
    private const val TAB_RAW_VALUE = "\t"
    private const val BACKSPACE_KEY_VALUE = "Backspace"
    private const val ENTER_KEY_VALUE = "Enter"
    private const val TAB_KEY_VALUE = "Tab"
  }
}
