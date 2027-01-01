package com.swmansion.enriched.markdown.input.editing

import android.text.Editable
import android.text.Selection
import com.swmansion.enriched.markdown.input.formatting.BlockStore
import com.swmansion.enriched.markdown.input.formatting.FormattingStore
import com.swmansion.enriched.markdown.input.model.BlockRange
import com.swmansion.enriched.markdown.input.model.BlockType
import com.swmansion.enriched.markdown.input.model.HORIZONTAL_RULE_PLACEHOLDER

/**
 * Keeps rule lines holding only their placeholder, and finds the rule line a
 * Backspace or forward delete next to the caret removes.
 */
class HorizontalRuleCoordinator(
  private val formattingStore: FormattingStore,
  private val blockStore: BlockStore,
) {
  fun isRuleLine(lineStart: Int): Boolean = blockStore.blockStartingAt(lineStart)?.type == BlockType.HORIZONTAL_RULE

  /**
   * Moves text that an edit left on a rule's line onto lines of its own: text
   * before the placeholder above the rule, text after it below. The line's
   * block goes with the text before the rule, or with the text after it when
   * there is none before. Around [insertedRules] (pasted ones) both sides keep
   * it, the text after as Return would continue it. An empty list item's anchor
   * on the line is dropped, with its block. The caret stays in the moved text.
   * Runs before [BlockStore.normalizeToLineBounds]. Returns true when the text
   * changed.
   */
  fun splitRuleLines(
    text: Editable,
    runAsATransaction: (() -> Unit) -> Unit,
    setSelection: (Int, Int) -> Unit,
    insertedRules: Collection<BlockRange> = emptyList(),
  ): Boolean {
    val rules = blockStore.allRanges.filter { it.type == BlockType.HORIZONTAL_RULE }
    if (rules.isEmpty()) return false

    var selectionStart = Selection.getSelectionStart(text)
    var selectionEnd = Selection.getSelectionEnd(text)
    var changed = false

    fun replace(
      start: Int,
      end: Int,
      replacement: String,
      caretStaysBefore: Boolean = false,
    ) {
      runAsATransaction { text.replace(start, end, replacement) }
      formattingStore.adjustForEdit(start, end - start, replacement.length, text)
      blockStore.adjustForEdit(start, end - start, replacement.length)

      fun shifted(offset: Int) =
        when {
          offset > end || (offset == end && !caretStaysBefore) -> offset - (end - start) + replacement.length
          offset > start -> start
          else -> offset
        }
      selectionStart = shifted(selectionStart)
      selectionEnd = shifted(selectionEnd)
      changed = true
    }

    for (rule in rules.asReversed()) {
      val placeholder = rule.start
      if (!isOnPlaceholder(rule, text)) continue
      val lineStart = lineStartOf(text, placeholder)
      val lineEnd = lineEndOf(text, placeholder)
      if (lineStart == placeholder && lineEnd == placeholder + 1) continue
      val hasTextBefore = (lineStart until placeholder).any { text[it] != ZWSP }
      val hasTextAfter = (placeholder + 1 until lineEnd).any { text[it] != ZWSP }

      val lineBlock =
        blockStore.allRanges
          .firstOrNull { it.type != BlockType.HORIZONTAL_RULE && it.start in lineStart..lineEnd }
          ?.copy()
      blockStore.removeBlock(lineStart, lineEnd, text)

      // A side holding only an empty item's anchor is dropped instead of split off.
      when {
        hasTextAfter -> replace(placeholder + 1, placeholder + 1, "\n")
        placeholder + 1 < lineEnd -> replace(placeholder + 1, lineEnd, "")
      }
      when {
        hasTextBefore -> replace(placeholder, placeholder, "\n", caretStaysBefore = true)
        lineStart < placeholder -> replace(lineStart, placeholder, "", caretStaysBefore = true)
      }
      formattingStore.removeTextStyles(rule.start, rule.end)

      if (lineBlock == null) continue
      if (hasTextBefore) restoreBlock(lineBlock, lineStart, text, lineBlock.checked)
      if (hasTextAfter && (!hasTextBefore || rule in insertedRules)) {
        restoreBlock(lineBlock, rule.end + 1, text, !hasTextBefore && lineBlock.checked)
      }
    }

    if (changed && selectionStart >= 0 && selectionEnd >= 0) {
      setSelection(selectionStart.coerceAtMost(text.length), selectionEnd.coerceAtMost(text.length))
    }
    return changed
  }

  /**
   * The line a Backspace ([forward] false) at the start of the line below a
   * rule, or a forward delete at the end of the line above one, removes:
   * the rule's placeholder and one of its line breaks. Null when the caret is
   * not next to a rule that way.
   */
  fun ruleLineNextTo(
    text: CharSequence,
    caret: Int,
    forward: Boolean,
  ): IntRange? {
    if (caret < 0 || caret > text.length) return null
    if (forward) {
      val lineEnd = lineEndOf(text, caret)
      if ((caret until lineEnd).any { text[it] != ZWSP } || lineEnd >= text.length) return null
      val ruleStart = lineEnd + 1
      if (!isRuleLine(ruleStart) || lineEndOf(text, ruleStart) != ruleStart + 1) return null
      return if (ruleStart + 1 < text.length) ruleStart until ruleStart + 2 else lineEnd until ruleStart + 1
    }
    val lineStart = lineStartOf(text, caret)
    if (lineStart == 0 || (lineStart until caret).any { text[it] != ZWSP }) return null
    val ruleStart = lineStartOf(text, lineStart - 1)
    if (!isRuleLine(ruleStart) || ruleStart + 1 != lineStart - 1) return null
    return ruleStart until lineStart
  }

  /**
   * Whether a Backspace ([forward] false) or forward delete at [caret] would
   * reach into a rule's line from its own start or end, where it changes nothing.
   */
  fun isAtOuterEdgeOfRule(
    text: CharSequence,
    caret: Int,
    forward: Boolean,
  ): Boolean {
    if (caret < 0 || caret > text.length) return false
    val lineStart = lineStartOf(text, caret)
    if (!isRuleLine(lineStart) || lineEndOf(text, lineStart) != lineStart + 1) return false
    return caret == if (forward) lineStart + 1 else lineStart
  }

  private fun restoreBlock(
    block: BlockRange,
    lineStart: Int,
    text: CharSequence,
    checked: Boolean,
  ) {
    if (holdsRule(lineStart, text)) return
    blockStore.setBlock(block.type, block.level, lineStart, lineStart, text, block.language, checked)
  }

  private fun holdsRule(
    lineStart: Int,
    text: CharSequence,
  ): Boolean {
    val lineEnd = lineEndOf(text, lineStart)
    return blockStore.allRanges.any { it.type == BlockType.HORIZONTAL_RULE && it.start in lineStart until lineEnd }
  }

  private fun isOnPlaceholder(
    rule: BlockRange,
    text: CharSequence,
  ): Boolean = rule.length == 1 && rule.end <= text.length && text[rule.start] == HORIZONTAL_RULE_PLACEHOLDER

  private fun lineStartOf(
    text: CharSequence,
    pos: Int,
  ): Int {
    var start = pos.coerceIn(0, text.length)
    while (start > 0 && text[start - 1] != '\n') start--
    return start
  }

  private fun lineEndOf(
    text: CharSequence,
    pos: Int,
  ): Int {
    var end = pos.coerceIn(0, text.length)
    while (end < text.length && text[end] != '\n') end++
    return end
  }
}
