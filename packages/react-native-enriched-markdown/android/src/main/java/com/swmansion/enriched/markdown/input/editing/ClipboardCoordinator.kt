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

private const val HORIZONTAL_RULE_MARKDOWN = "---"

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

  fun plainTextForClipboard(
    text: CharSequence,
    start: Int,
    end: Int,
  ): String {
    val images =
      formattingStore.allRanges
        .filter { it.type == StyleType.IMAGE && it.start >= start && it.end <= end }
        .map { Triple(it.start, it.end, it.alt.orEmpty()) }
    val rules =
      blockStore.allRanges
        .filter { it.type == BlockType.HORIZONTAL_RULE && it.start >= start && it.end <= end }
        .map { Triple(it.start, it.end, HORIZONTAL_RULE_MARKDOWN) }
    if (images.isEmpty() && rules.isEmpty()) return MarkdownSerializer.stripZwsp(text.substring(start, end))

    val plainText = StringBuilder(end - start)
    var copied = start
    for ((replacedStart, replacedEnd, replacement) in (images + rules).sortedBy { it.first }) {
      plainText.append(text, copied, replacedStart).append(replacement)
      copied = replacedEnd
    }
    return MarkdownSerializer.stripZwsp(plainText.append(text, copied, end).toString())
  }

  fun serializeSelectedRange(
    fullText: String,
    selStart: Int,
    selEnd: Int,
    editable: Editable?,
  ): String? {
    if (selStart >= selEnd) return null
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
      val clippedStart = maxOf(block.start, selStart)
      val clippedEnd = minOf(block.end, selEnd)
      // The core writes the ordinal it is given, so a copy of items 3 and 4 keeps "3." and "4.".
      clippedBlockRanges.add(block.withBounds(clippedStart - selStart, clippedEnd - selStart))
    }

    return MarkdownSerializer.serialize(selectedText, clippedRanges, clippedBlockRanges)
  }
}
