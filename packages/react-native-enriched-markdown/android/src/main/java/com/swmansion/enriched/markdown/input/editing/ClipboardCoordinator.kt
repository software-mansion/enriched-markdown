package com.swmansion.enriched.markdown.input.editing

import android.text.Editable
import com.swmansion.enriched.markdown.input.detection.DetectorPipeline
import com.swmansion.enriched.markdown.input.formatting.BlockStore
import com.swmansion.enriched.markdown.input.formatting.FormattingStore
import com.swmansion.enriched.markdown.input.formatting.MarkdownSerializer
import com.swmansion.enriched.markdown.input.model.BlockRange
import com.swmansion.enriched.markdown.input.model.BlockType
import com.swmansion.enriched.markdown.input.model.FormattingRange
import com.swmansion.enriched.markdown.input.model.StyleType
import com.swmansion.enriched.markdown.input.model.isBlank

class ClipboardCoordinator(
  private val formattingStore: FormattingStore,
  private val blockStore: BlockStore,
  private val detectorPipeline: DetectorPipeline,
) {
  fun allRangesForSerialization(editable: Editable?): List<FormattingRange> {
    if (editable == null) return formattingStore.allRanges
    val transient = detectorPipeline.allTransientFormattingRanges(editable)
    if (transient.isEmpty()) return formattingStore.allRanges
    return formattingStore.allRanges + transient
  }

  fun serializeFullDocument(
    text: String,
    editable: Editable?,
  ): String = MarkdownSerializer.serialize(text, allRangesForSerialization(editable), blockStore.allRanges)

  fun plainTextWithImageAlts(
    text: CharSequence,
    start: Int,
    end: Int,
  ): String {
    val images = formattingStore.allRanges.filter { it.type == StyleType.IMAGE && it.start >= start && it.end <= end }
    if (images.isEmpty()) return MarkdownSerializer.stripZwsp(text.substring(start, end))

    val plainText = StringBuilder(end - start)
    var copied = start
    for (image in images) {
      plainText.append(text, copied, image.start).append(image.alt.orEmpty())
      copied = image.end
    }
    return MarkdownSerializer.stripZwsp(plainText.append(text, copied, end).toString())
  }

  fun serializeSelectedRange(
    fullText: String,
    selectionStart: Int,
    selectionEnd: Int,
    editable: Editable?,
  ): String? {
    if (selectionStart >= selectionEnd) return null
    val selStart = if (fullText.getOrNull(selectionStart - 1) == ZWSP) selectionStart - 1 else selectionStart
    val selEnd = if (selectionEnd == fullText.length - 1 && fullText[selectionEnd] == ZWSP) fullText.length else selectionEnd
    val selectedText = fullText.substring(selStart, selEnd)

    val clippedRanges = mutableListOf<FormattingRange>()
    for (range in allRangesForSerialization(editable)) {
      if (range.end <= selStart || range.start >= selEnd) continue
      val clippedStart = maxOf(range.start, selStart)
      val clippedEnd = minOf(range.end, selEnd)
      clippedRanges.add(range.withBounds(clippedStart - selStart, clippedEnd - selStart))
    }

    val clippedBlockRanges = mutableListOf<BlockRange>()
    for (block in blockStore.allRanges) {
      val isBeforeSelection = block.start < selStart && block.end <= selStart
      if (isBeforeSelection || block.start >= selEnd) continue
      val isPartOfTheLine = selStart >= block.start && selEnd <= block.end && selEnd - selStart < block.length
      if (block.type == BlockType.CODE_BLOCK && isPartOfTheLine) continue
      if (block.type == BlockType.TABLE_ROW && !coversRow(fullText, block, selStart, selEnd)) continue
      val clippedStart = maxOf(block.start, selStart)
      val clippedEnd = minOf(block.end, selEnd)
      // The core writes the ordinal it is given, so a copy of items 3 and 4 keeps "3." and "4.".
      clippedBlockRanges.add(block.withBounds(clippedStart - selStart, clippedEnd - selStart))
    }

    return MarkdownSerializer.serialize(selectedText, clippedRanges, clippedBlockRanges)
  }

  private fun coversRow(
    text: String,
    row: BlockRange,
    start: Int,
    end: Int,
  ): Boolean = start <= row.start && end >= row.end && (end > row.end || end == text.length || !isBlank(text, row.start, row.end))
}
