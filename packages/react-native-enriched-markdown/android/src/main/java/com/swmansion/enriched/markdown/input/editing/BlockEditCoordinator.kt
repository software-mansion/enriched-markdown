package com.swmansion.enriched.markdown.input.editing

import android.text.Editable
import com.swmansion.enriched.markdown.input.formatting.BlockStore
import com.swmansion.enriched.markdown.input.formatting.codeBlocks
import com.swmansion.enriched.markdown.input.formatting.codeLanguageOf
import com.swmansion.enriched.markdown.input.model.BlockRange
import com.swmansion.enriched.markdown.input.model.BlockType
import com.swmansion.enriched.markdown.input.model.MAX_LIST_DEPTH
import com.swmansion.enriched.markdown.input.model.cellRanges

/**
 * Encapsulates block-editing operations: toggling block types, adjusting
 * list depth, and querying the block at a given position. The view delegates
 * here and applies UI-level consequences (formatting, anchor sync, cursor
 * size, typing attributes) based on the returned result.
 *
 * All mutating methods normalize stores to line bounds before returning, so
 * the caller can re-stamp block spans immediately.
 */
class BlockEditCoordinator(
  private val blockStore: BlockStore,
) {
  // ── Queries ──────────────────────────────────────────────────────────

  fun blockAtPosition(
    text: CharSequence,
    pos: Int,
  ): BlockRange? {
    val lineStart = lineStartOf(text, pos)
    return blockStore.blockStartingAt(lineStart)
  }

  fun listBlockAtPosition(
    text: CharSequence,
    pos: Int,
  ): BlockRange? = blockAtPosition(text, pos)?.takeIf { it.type in BlockType.LIST_ITEMS }

  fun listBlockAtLineStart(lineStart: Int): BlockRange? = blockStore.blockStartingAt(lineStart)?.takeIf { it.type in BlockType.LIST_ITEMS }

  fun lineAnchoredBlockAtLineStart(lineStart: Int): BlockRange? =
    blockStore.blockStartingAt(lineStart)?.takeIf { it.type in BlockType.LINE_ANCHORED }

  fun headingLevelAtPosition(
    text: CharSequence,
    pos: Int,
  ): Int {
    val block = blockAtPosition(text, pos) ?: return 0
    return if (block.type in BlockType.HEADINGS) block.level else 0
  }

  fun listStateAtPosition(
    text: CharSequence,
    pos: Int,
    type: BlockType,
  ): Pair<Boolean, Int> {
    val block = listBlockAtPosition(text, pos) ?: return false to 0
    return if (block.type == type) true to block.level else false to 0
  }

  // ── Mutations ────────────────────────────────────────────────────────

  /**
   * Toggles [type] at [level] on the paragraphs the selection touches.
   * Returns true when the block was already active (i.e. it was turned off).
   */
  fun toggleBlock(
    text: Editable,
    type: BlockType,
    level: Int,
    selStart: Int,
    selEnd: Int,
  ): Boolean {
    val existing = blockAtPosition(text, selStart)
    val wasActive = existing != null && existing.type == type && existing.level == level

    forEachLineOutsideTables(text, selStart, selEnd) { ls, le ->
      val lineBlock = blockStore.blockStartingAt(ls)
      when {
        wasActive -> blockStore.removeBlock(ls, le, text)
        else -> blockStore.setBlock(type, level, ls, le, text, lineBlock?.takeIf { it.type == type }?.language.orEmpty())
      }
    }
    blockStore.normalizeToLineBounds(text)
    return wasActive
  }

  fun codeLanguageAtPosition(
    text: CharSequence,
    pos: Int,
  ): String {
    val line = blockAtPosition(text, pos)?.takeIf { it.type == BlockType.CODE_BLOCK } ?: return ""
    return codeLanguageOf(codeBlocks(blockStore.allRanges).first { line in it })
  }

  /** Returns false when no code block the selection touches changed. */
  fun setCodeBlockLanguage(
    text: CharSequence,
    language: String,
    selStart: Int,
    selEnd: Int,
  ): Boolean {
    val selectedLines = mutableSetOf<BlockRange>()
    forEachLine(text, selStart, selEnd) { ls, _ -> blockStore.blockStartingAt(ls)?.let(selectedLines::add) }
    val lines = codeBlocks(blockStore.allRanges).filter { block -> block.any(selectedLines::contains) }.flatten()
    if (lines.all { it.language == language }) return false
    for (line in lines) blockStore.setBlock(BlockType.CODE_BLOCK, 0, line.start, line.end, text, language)
    return true
  }

  fun setCodeLines(
    text: Editable,
    start: Int,
    end: Int,
    language: String,
  ) {
    forEachLine(text, start, end) { ls, le ->
      blockStore.setBlock(BlockType.CODE_BLOCK, 0, ls, le, text, language)
    }
    blockStore.normalizeToLineBounds(text)
  }

  fun inlineStyleRanges(
    text: CharSequence,
    selStart: Int,
    selEnd: Int,
  ): List<Pair<Int, Int>> {
    val ranges = mutableListOf<Pair<Int, Int>>()
    var runStart = -1
    var runEnd = -1
    forEachLine(text, selStart, selEnd) { ls, le ->
      val type = blockStore.blockStartingAt(ls)?.type
      if (type == BlockType.CODE_BLOCK || type == BlockType.TABLE_ROW) {
        if (runStart >= 0) ranges.add(runStart to runEnd)
        runStart = -1
        if (type == BlockType.TABLE_ROW) {
          cellRanges(text, maxOf(ls, selStart), minOf(le, selEnd)).mapTo(ranges) { it.start to it.end }
        }
      } else {
        if (runStart < 0) runStart = maxOf(ls, selStart)
        runEnd = minOf(le, selEnd)
      }
    }
    if (runStart >= 0) ranges.add(runStart to runEnd)
    return if (selStart == selEnd) ranges else ranges.filter { it.first < it.second }
  }

  fun startsCodeRun(
    text: CharSequence,
    block: BlockRange,
  ): Boolean = block.start == 0 || blockAtPosition(text, block.start - 1)?.type != BlockType.CODE_BLOCK

  /**
   * Toggles a list of [type] on the selection: turns lines into depth-0
   * items (switching list type keeps each line's depth) or clears them back
   * to plain paragraphs when the cursor line already carries [type].
   * Returns true when the list was turned off.
   */
  fun toggleList(
    text: Editable,
    type: BlockType,
    cursorPos: Int,
    selStart: Int,
    selEnd: Int,
  ): Boolean {
    val turningOff = listBlockAtPosition(text, cursorPos)?.type == type
    if (turningOff) {
      forEachLineOutsideTables(text, selStart, selEnd) { ls, le ->
        blockStore.removeBlock(ls, le, text)
      }
    } else {
      forEachLineOutsideTables(text, selStart, selEnd) { ls, le ->
        val existing = listBlockAtLineStart(ls)
        if (existing?.type != type) blockStore.setBlock(type, existing?.level ?: 0, ls, le, text)
      }
    }
    blockStore.normalizeToLineBounds(text)
    return turningOff
  }

  enum class DepthChangeResult {
    /** Depth was adjusted on the existing list item(s). */
    CHANGED,

    /** No list existed; a new unordered list was started (delta > 0 only). */
    STARTED_LIST,

    /** Outdented at depth 0 — the list marker was removed. */
    EXITED_LIST,

    /** Nothing happened (e.g. outdent on a heading or plain paragraph). */
    NO_OP,
  }

  /**
   * Adjusts list depth by [delta] on the selected lines. When the cursor
   * is on a plain paragraph and delta > 0, starts a new unordered list.
   * When outdenting at depth 0, removes the list marker.
   *
   * Returns the action taken so the view can apply the appropriate UI effects.
   */
  fun changeDepth(
    text: Editable,
    cursorPos: Int,
    selStart: Int,
    selEnd: Int,
    delta: Int,
  ): DepthChangeResult {
    val cursorBlock = listBlockAtPosition(text, cursorPos)
    if (cursorBlock == null) {
      if (delta > 0 && blockAtPosition(text, cursorPos) == null) {
        toggleList(text, BlockType.UNORDERED_LIST_ITEM, cursorPos, selStart, selEnd)
        return DepthChangeResult.STARTED_LIST
      }
      return DepthChangeResult.NO_OP
    }
    if (delta < 0 && cursorBlock.level == 0) {
      toggleList(text, cursorBlock.type, cursorPos, selStart, selEnd)
      return DepthChangeResult.EXITED_LIST
    }

    forEachLine(text, selStart, selEnd) { ls, _ ->
      val block = listBlockAtLineStart(ls)
      if (block != null) block.level = (block.level + delta).coerceIn(0, MAX_LIST_DEPTH)
    }
    blockStore.normalizeToLineBounds(text)
    return DepthChangeResult.CHANGED
  }

  private fun isTableRowAt(lineStart: Int): Boolean = blockStore.blockStartingAt(lineStart)?.type == BlockType.TABLE_ROW

  fun toggleTaskItemsChecked(
    text: CharSequence,
    selStart: Int,
    selEnd: Int,
  ): List<BlockRange> {
    val start = minOf(selStart, selEnd)
    val end = maxOf(selStart, selEnd)
    val items = mutableListOf<BlockRange>()
    forEachLine(text, start, end) { ls, _ ->
      val selected = ls < end || start == end || (ls until text.length).all { text[it] == ZWSP }
      val item = blockStore.blockStartingAt(ls)
      if (selected && item?.type == BlockType.TASK_LIST_ITEM) items.add(item)
    }
    val checked = items.firstOrNull()?.checked == false
    for (item in items) item.checked = checked
    return items
  }

  // ── Line utilities ───────────────────────────────────────────────────

  fun lineStartOf(
    text: CharSequence,
    pos: Int,
  ): Int {
    var s = pos.coerceIn(0, text.length)
    while (s > 0 && !text[s - 1].isLineBreak()) s--
    return s
  }

  fun lineEndOf(
    text: CharSequence,
    pos: Int,
  ): Int {
    var e = pos.coerceIn(0, text.length)
    while (e < text.length && !text[e].isLineBreak()) e++
    return e
  }

  private inline fun forEachLine(
    text: CharSequence,
    selStart: Int,
    selEnd: Int,
    action: (lineStart: Int, lineEnd: Int) -> Unit,
  ) {
    var cursor = lineStartOf(text, selStart)
    while (cursor <= text.length) {
      val le = lineEndOf(text, cursor)
      action(cursor, le)
      if (le >= selEnd) break
      cursor = le + 1
    }
  }

  private inline fun forEachLineOutsideTables(
    text: CharSequence,
    selStart: Int,
    selEnd: Int,
    action: (lineStart: Int, lineEnd: Int) -> Unit,
  ) = forEachLine(text, selStart, selEnd) { ls, le ->
    if (!isTableRowAt(ls)) action(ls, le)
  }
}
